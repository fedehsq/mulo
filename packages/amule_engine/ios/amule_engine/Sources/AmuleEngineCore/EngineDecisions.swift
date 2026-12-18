import Foundation

/*
 * The engine's lifecycle on iOS, decided here and applied by the plugin's
 * runner. What differs from Android (docs/plans/ios.md, sections 2 and 13):
 * the engine runs on two threads of the app's process, and re-entering
 * amuled's `main` in one process is unverified, so once started it ends only
 * with the app. «Ferma» and a metered network therefore do not stop it: they
 * disconnect the networks and pause the downloads it was transferring, and
 * «Avvia» or the Wi-Fi undo that.
 */

// --- State for Dart -------------------------------------------------------------------

/// Pigeon's `NativeEnginePhase`, without Flutter.
public enum EnginePhase: Equatable, Sendable {
    case stopped, starting, running, waitingForWifi, failed
}

/// Why the engine is out of reach for the rest of this launch: one of the
/// two entry points returned (the engine cannot be started again in this
/// process), its files could not be prepared, or amuleapi refused the
/// plugin's login (no more attempts, or its limiter would lock Dart out too).
public enum EngineFailure: Equatable, Sendable {
    case gaveUp
}

/// - Parameters:
///   - wanted: the person has not pressed «Ferma» (or pressed «Avvia» since).
///   - started: the engine's threads are running.
///   - answered: amuleapi has answered a healthy `/health` since they
///     started: before, the engine is still starting.
///   - suspended: the network is metered and «Wi-Fi only» is on.
///   - applied: what the last confirmed connection step left the running
///     engine in (true: on the networks; false: off them; nil: none yet).
///     Stopped and waiting are said of a running engine only once it is off
///     the networks: amuled still runs, and claiming it stopped while it
///     transfers would be false. Until then it reads as it was.
///   - failure: an entry point returned, or amuleapi refused the plugin. It
///     wins over everything: unlike Android, nothing can start the engine
///     again before the app is.
public func enginePhaseOf(
    wanted: Bool, started: Bool, answered: Bool = true, suspended: Bool, applied: Bool? = nil,
    failure: EngineFailure?
) -> EnginePhase {
    if failure != nil { return .failed }
    let held: EnginePhase = !wanted ? .stopped : .waitingForWifi
    if !started { return wanted && !suspended ? .starting : held }
    if applied == false { return wanted && !suspended ? .starting : held }
    return answered && applied == true ? .running : .starting
}

/// The engine's threads are started only once something wants them: a
/// relaunch after «Ferma», or on mobile data with «Wi-Fi only», starts
/// nothing, as on Android.
public func shouldStartEngine(wanted: Bool, suspended: Bool, started: Bool, failed: Bool) -> Bool {
    wanted && !suspended && !started && !failed
}

/// Whether the engine should be on the networks and transferring: once it
/// runs, «Ferma» and a metered network take it off them.
public func connectionWanted(wanted: Bool, suspended: Bool) -> Bool {
    wanted && !suspended
}

/// What to do about the connection, given what was last applied to a
/// running engine (nil: nothing yet, i.e. just started, connected by
/// `Autoconnect`).
public enum ConnectionStep: Equatable, Sendable {
    case none
    /// Disconnect the networks and pause what is transferring.
    case suspend
    /// Connect the networks and resume what [suspend] paused.
    case resume
}

public func connectionStep(applied: Bool?, wanted: Bool) -> ConnectionStep {
    switch (applied, wanted) {
    case (nil, true):
        // A fresh start connects by itself (`Autoconnect=1`); what a previous
        // run paused is resumed all the same.
        return .resume
    case (nil, false), (true?, false): return .suspend
    case (false?, true): return .resume
    default: return .none
    }
}

/// The downloads a suspension pauses: those transferring or waiting for a
/// source. A download the person paused stays theirs — it is not recorded,
/// so a resume leaves it paused — and a finished, hashing or failed one has
/// nothing to pause.
public func downloadsToPause(_ downloads: [(hash: String, status: String)]) -> [String] {
    downloads.filter { ["downloading", "waiting"].contains($0.status) }.map(\.hash)
}

/// What a suspension does to amuled's own limits, besides pausing: with the
/// networks disconnected peers can still reach its listening port, and those
/// already queued for our shared files keep their upload slots — on mobile
/// data, data the person said not to spend. amuled cannot close its listener
/// in process (a new `tcp_port` is only stored, not bound), so the strongest
/// restorable setting is used instead: `max_connection_count` 0, with which
/// amuled accepts at most one connection and opens no new upload slot
/// (`CListenSocket::OnAccept` and `TooManySockets`, ListenSocket.cpp:85 and
/// :188: it refuses only once the open sockets exceed the limit), and
/// `max_upload_kibibytes_per_second` 1, the lowest real cap (0 is
/// unlimited), for the slots already open, which `TooManySockets` does not
/// kick (UploadQueue.cpp).
///
/// The download limit is part of it because amuled changes it: with an
/// upload cap under 4, `CheckUlDlRatio` (Preferences.cpp) lowers the
/// download limit to three times the upload one when it is higher or
/// unlimited. Without recording and restoring it, a stop left downloads at
/// 3 KiB/s for good.
public struct EngineLimits: Equatable, Sendable {
    public let maxUploadKibps: Int
    public let maxDownloadKibps: Int
    public let maxConnections: Int

    public init(maxUploadKibps: Int, maxDownloadKibps: Int, maxConnections: Int) {
        self.maxUploadKibps = maxUploadKibps
        self.maxDownloadKibps = maxDownloadKibps
        self.maxConnections = maxConnections
    }
}

/// The upload cap and the connection limit a suspension writes.
public let quietUploadKibps = 1
public let quietConnections = 0

/// The limits amuled holds after a suspension wrote its two from [before]:
/// the download limit as `CheckUlDlRatio` leaves it (3 × the upload cap if
/// it was higher or unlimited, untouched otherwise).
public func quietLimits(after before: EngineLimits) -> EngineLimits {
    let ratioCap = quietUploadKibps * 3
    let download =
        before.maxDownloadKibps == 0 || before.maxDownloadKibps > ratioCap
        ? ratioCap : before.maxDownloadKibps
    return EngineLimits(maxUploadKibps: quietUploadKibps, maxDownloadKibps: download, maxConnections: quietConnections)
}

private func looksQuiet(_ limits: EngineLimits) -> Bool {
    limits.maxUploadKibps == quietUploadKibps && limits.maxConnections == quietConnections
}

/// The limits to remember before going quiet: the current ones — unless
/// they already look like a suspension's, in which case the existing record
/// stays, or nothing is recorded (a suspension repeated after a kill must
/// never take its own values for the person's).
public func limitsToRecord(recorded: EngineLimits?, current: EngineLimits) -> EngineLimits? {
    looksQuiet(current) ? recorded : current
}

/// The limits to put back at a resume: the recorded ones, only if the
/// current ones are still those the suspension left. A profile the person
/// picked meanwhile (amuleapi's web interface) stays — the LAN upload
/// policy's rule (`decideUpload`).
public func limitsToRestore(recorded: EngineLimits?, current: EngineLimits) -> EngineLimits? {
    guard let recorded, current == quietLimits(after: recorded) else { return nil }
    return recorded
}

/// `GET /api/v1/preferences`'s three limits; nil if the body lacks them.
public func engineLimitsOf(preferences: Any?) -> EngineLimits? {
    guard let connection = (preferences as? [String: Any])?["connection"] as? [String: Any],
        let upload = connection["max_upload_kibibytes_per_second"] as? Int,
        let download = connection["max_download_kibibytes_per_second"] as? Int,
        let connections = connection["max_connection_count"] as? Int
    else { return nil }
    return EngineLimits(maxUploadKibps: upload, maxDownloadKibps: download, maxConnections: connections)
}

/// The body of `PATCH /api/v1/preferences` that goes quiet: the upload cap
/// and the connections only, amuled lowers the download limit itself.
public func quietLimitsPatch() -> [String: Any] {
    [
        "connection": [
            "max_upload_kibibytes_per_second": quietUploadKibps,
            "max_connection_count": quietConnections,
        ]
    ]
}

/// The body that puts [limits] back, in one request: amuled applies the
/// upload limit before the download one (`EC_TAG_CONN_MAX_UL`, then
/// `_MAX_DL`, ECSpecialMuleTags.cpp), so the download limit is not clamped
/// again by the quiet upload cap.
public func engineLimitsPatch(_ limits: EngineLimits) -> [String: Any] {
    [
        "connection": [
            "max_upload_kibibytes_per_second": limits.maxUploadKibps,
            "max_download_kibibytes_per_second": limits.maxDownloadKibps,
            "max_connection_count": limits.maxConnections,
        ]
    ]
}

// --- Wi-Fi only -----------------------------------------------------------------------

/// What is known about the current path (`NWPath`): Android's `NetworkFacts`.
public struct NetworkFacts: Equatable, Sendable {
    public let unmetered: Bool
    public let wifi: Bool

    public init(unmetered: Bool, wifi: Bool) {
        self.unmetered = unmetered
        self.wifi = wifi
    }

    /// A Wi-Fi that costs: a phone's hotspot, which iOS marks expensive.
    public var onMeteredWifi: Bool { wifi && !unmetered }
}

/// Nil without a path that can carry traffic: then nothing is decided (see
/// [decideNetworkAction]). Unmetered is a Wi-Fi or a cable that iOS does not
/// call expensive; cellular is always expensive. Low Data Mode
/// (`isConstrained`) is not read: it asks apps to save data, and «Wi-Fi only»
/// is the switch that does that here.
public func networkFactsOf(satisfied: Bool, wifi: Bool, wired: Bool, expensive: Bool) -> NetworkFacts? {
    guard satisfied else { return nil }
    return NetworkFacts(unmetered: (wifi || wired) && !expensive, wifi: wifi)
}

public enum NetworkAction: Equatable, Sendable {
    case none, suspendNow, suspendLater, cancelPending, resume
}

/// How long a metered network may last before a running engine is taken off
/// the networks: a Wi-Fi that drops for a few seconds must not cost a
/// disconnection, which loses the engine's place in the queues. Android's
/// value.
public let suspendGraceSeconds: TimeInterval = 15

/// Android's `decideNetworkAction`, unchanged: the suspension is a fact of the
/// network, whatever the person wants.
///
/// - Parameters:
///   - unmetered: nil without a network: with «Wi-Fi only» on nothing changes
///     (nothing is spent); with it off a suspension ends anyway.
///   - engineAlive: the engine runs, so a short wait is worth it.
///   - userToggled: the call comes from the switch, not from the network.
public func decideNetworkAction(
    wifiOnly: Bool,
    unmetered: Bool?,
    suspended: Bool,
    engineAlive: Bool = false,
    suspendPending: Bool = false,
    userToggled: Bool = false
) -> NetworkAction {
    if wifiOnly && unmetered == nil { return .none }
    if wifiOnly && unmetered == false {
        if suspended { return .none }
        // Whoever turns «Wi-Fi only» on while on mobile data does not want 15
        // more seconds of it.
        if userToggled { return .suspendNow }
        if suspendPending { return .none }
        return engineAlive ? .suspendLater : .suspendNow
    }
    if suspended { return .resume }
    if suspendPending { return .cancelPending }
    return .none
}

// --- The plugin's own state -----------------------------------------------------------

/// What the plugin keeps between launches, in the engine's folder (so it is
/// excluded from backups with the rest): the person's «Ferma», «Wi-Fi only»
/// once they touched it, the background keep-alive's switch, and the
/// downloads a suspension paused, which a resume — in this launch or a later
/// one — resumes.
public struct EngineStateFile: Equatable, Sendable {
    public var stoppedByUser: Bool
    /// Nil until the person touches the switch: the app's default applies.
    public var wifiOnly: Bool?
    public var pausedBySuspension: [String]
    /// The person's limits a suspension replaced ([quietEngineLimits]).
    public var limitsBeforeSuspension: EngineLimits?
    /// The background keep-alive (`keepAliveWanted`): off until the person
    /// turns it on, since it costs battery.
    public var backgroundKeepAlive: Bool

    public init(
        stoppedByUser: Bool = false, wifiOnly: Bool? = nil, pausedBySuspension: [String] = [],
        limitsBeforeSuspension: EngineLimits? = nil, backgroundKeepAlive: Bool = false
    ) {
        self.stoppedByUser = stoppedByUser
        self.wifiOnly = wifiOnly
        self.pausedBySuspension = pausedBySuspension
        self.limitsBeforeSuspension = limitsBeforeSuspension
        self.backgroundKeepAlive = backgroundKeepAlive
    }
}

public func serializeEngineState(_ state: EngineStateFile) -> String {
    var text = "stopped=\(state.stoppedByUser)\n"
    if let wifiOnly = state.wifiOnly { text += "wifi_only=\(wifiOnly)\n" }
    if state.backgroundKeepAlive { text += "keep_alive=true\n" }
    if let limits = state.limitsBeforeSuspension {
        text += "limits=\(limits.maxUploadKibps),\(limits.maxDownloadKibps),\(limits.maxConnections)\n"
    }
    return text + "paused=\(state.pausedBySuspension.joined(separator: ","))\n"
}

/// A missing or unreadable file is the first launch's state: engine wanted,
/// the app's default for «Wi-Fi only», nothing paused. Only well-formed hashes
/// are kept: they end up in a URL.
public func parseEngineState(_ text: String?) -> EngineStateFile {
    guard let text else { return EngineStateFile() }
    var state = EngineStateFile()
    for line in text.split(separator: "\n") {
        guard let equals = line.firstIndex(of: "=") else { continue }
        let key = line[..<equals]
        let value = String(line[line.index(after: equals)...])
        switch key {
        case "stopped": state.stoppedByUser = value == "true"
        case "wifi_only": state.wifiOnly = value == "true" ? true : value == "false" ? false : nil
        case "keep_alive": state.backgroundKeepAlive = value == "true"
        case "paused":
            state.pausedBySuspension = value.split(separator: ",").map(String.init).filter(isFileHash)
        case "limits":
            let numbers = value.split(separator: ",").compactMap { Int($0) }
            if numbers.count == 3, numbers.allSatisfy({ $0 >= 0 }) {
                state.limitsBeforeSuspension = EngineLimits(
                    maxUploadKibps: numbers[0], maxDownloadKibps: numbers[1], maxConnections: numbers[2])
            }
        default: break
        }
    }
    return state
}

/// An eD2k file hash as amuleapi writes it in a path: 32 hex digits.
public func isFileHash(_ text: String) -> Bool {
    text.count == 32 && text.allSatisfy(\.isHexDigit)
}

// --- Bootstrap files ------------------------------------------------------------------

public let serverMetMinBytes = 32
public let nodesDatMinBytes = 64
public let bootstrapMaxBytes = 16 * 1024 * 1024

/// Downloaded only when missing or too small to be valid: amuled rewrites
/// them with the servers and contacts it learned, and overwriting them threw
/// that away (Android's rule). iOS ships no copy in the plugin, as the desktop
/// does not: the app's `serverMetUrls`/`nodesDatUrls` are the source.
public func needsBootstrapDownload(exists: Bool, length: Int, minBytes: Int) -> Bool {
    !exists || length <= minBytes
}

public func isValidServerMet(_ bytes: [UInt8]) -> Bool {
    guard bytes.count >= serverMetMinBytes, bytes[0] == 0x0E || bytes[0] == 0xE0 else { return false }
    return (1...1000).contains(littleEndianInt32(bytes, at: 1))
}

public func isValidNodesDat(_ bytes: [UInt8]) -> Bool {
    guard bytes.count >= nodesDatMinBytes else { return false }
    let legacyCount = littleEndianInt32(bytes, at: 0)
    let version = littleEndianInt32(bytes, at: 4)
    let contactCount = littleEndianInt32(bytes, at: 8)
    return (legacyCount == 0 && (1...3).contains(version) && (1...10000).contains(contactCount))
        || (1...10000).contains(legacyCount)
}

private func littleEndianInt32(_ bytes: [UInt8], at offset: Int) -> Int32 {
    var value: UInt32 = 0
    for index in 0..<4 { value |= UInt32(bytes[offset + index]) << (8 * UInt32(index)) }
    return Int32(bitPattern: value)
}
