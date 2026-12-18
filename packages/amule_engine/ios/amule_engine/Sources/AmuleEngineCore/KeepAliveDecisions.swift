import Foundation

/*
 * The opt-in background keep-alive (docs/plans/ios.md, sections 3 and 17):
 * iOS suspends an app within about 30 s of leaving it, and does not suspend
 * one with an active audio session. So, when the person turns the switch on,
 * the plugin plays a silent, mixable loop — only while there is something to
 * keep alive, the desktop's `keepSystemAwake` rule — and never otherwise.
 * Decided here, applied by `AmuleKeepAlive.swift`.
 */

// --- When -----------------------------------------------------------------------------

/// What one download of `GET /api/v1/downloads` says about the engine's work.
public struct DownloadActivity: Equatable, Sendable {
    public let status: String
    public let speedBytesPerSecond: Int
    public let transferringSources: Int
    public let totalSources: Int
    public let unavailableSources: Int

    public init(
        status: String, speedBytesPerSecond: Int = 0, transferringSources: Int = 0, totalSources: Int = 0,
        unavailableSources: Int = 0
    ) {
        self.status = status
        self.speedBytesPerSecond = speedBytesPerSecond
        self.transferringSources = transferringSources
        self.totalSources = totalSources
        self.unavailableSources = unavailableSources
    }
}

/// The downloads of a `GET /api/v1/downloads` body; nil if it is not one.
/// A download without a status is skipped: it cannot say it is working.
public func downloadActivitiesOf(json: Any?) -> [DownloadActivity]? {
    guard let list = (json as? [String: Any])?["downloads"] as? [[String: Any]] else { return nil }
    return list.compactMap { item in
        guard let status = item["status"] as? String else { return nil }
        let sources = item["sources"] as? [String: Any]
        return DownloadActivity(
            status: status,
            speedBytesPerSecond: item["speed_bytes_per_second"] as? Int ?? 0,
            transferringSources: sources?["transferring"] as? Int ?? 0,
            totalSources: sources?["total"] as? Int ?? 0,
            unavailableSources: sources?["unavailable"] as? Int ?? 0)
    }
}

/// `amule_api`'s `downloadsInProgress`, in Swift: the engine is really
/// downloading, or has someone to download from, or is working on a file on
/// disk. The status alone is not enough: amuled says `downloading` of a file
/// nobody has, and a phone whose battery a file that cannot be found drains
/// all night is worse than one that lets the app sleep. Hashing, allocating
/// and completing are kept alive so that a file finishing in the background
/// finishes.
public func downloadsWorthKeepingAlive(_ downloads: [DownloadActivity]) -> Bool {
    downloads.contains { item in
        switch item.status {
        case "downloading", "waiting":
            item.speedBytesPerSecond > 0 || item.transferringSources > 0
                || item.totalSources - item.unavailableSources > 0
        case "hashing", "allocating", "completing": true
        default: false
        }
    }
}

/// Whether the silent audio should be playing.
///
/// - Parameters:
///   - enabled: the person's switch (off by default: it costs battery).
///   - phase: what Dart is told. Only a running engine: «Ferma», «Wi-Fi only»
///     on mobile data and a failure all leave nothing worth the battery.
///   - downloading: [downloadsWorthKeepingAlive] of the last read.
///   - streaming: a paired device is playing one of the phone's files (home
///     sharing, phase 6). It needs no engine on the networks: sharing serves
///     after «Ferma» too, and a TV's film must not stop 30 s after the lock.
public func keepAliveWanted(enabled: Bool, phase: EnginePhase, downloading: Bool, streaming: Bool) -> Bool {
    enabled && ((phase == .running && downloading) || streaming)
}

/// How often the plugin reads the downloads while the switch is on: a
/// download added just before the screen locks is seen within this, and the
/// ~30 s iOS leaves a hidden app cover it.
public let keepAlivePollSeconds: TimeInterval = 10

// --- How: the audio session -----------------------------------------------------------

/// What happens to the audio session, as `AVAudioSession` reports it, plus the
/// plugin's own reasons to look again.
public enum KeepAliveAudioEvent: Equatable, Sendable {
    /// A call, Siri, an alarm: the system stopped the audio.
    case interruptionBegan
    case interruptionEnded
    /// Headphones in or out, a Bluetooth speaker: the player may have stopped.
    case routeChanged
    /// The media server restarted: the player and the session's settings are gone.
    case mediaServicesReset
    /// The app came to the foreground.
    case becameActive
    /// The poll, the switch, the engine's phase: whatever changes [wanted].
    case check
}

public enum KeepAliveAudioEffect: Equatable, Sendable {
    case none
    /// Set the mixable category, activate the session, play.
    case start
    /// Stop playing; the session stays active (see `AmuleKeepAlive.stop`).
    case stop
    /// Throw the player away, build a new one, then start.
    case rebuild
    /// Throw the player away: it died with the media server, and the next
    /// start must build a new one.
    case discard
}

/// - Parameters:
///   - interrupted: an interruption began and has not ended.
///   - playing: the player says it is playing.
/// - Returns: whether the session is still interrupted, and what to do.
public func keepAliveAudioStep(
    event: KeepAliveAudioEvent, wanted: Bool, interrupted: Bool, playing: Bool
) -> (interrupted: Bool, effect: KeepAliveAudioEffect) {
    switch event {
    case .interruptionBegan:
        // Activating during a call fails, or takes the call's audio: wait for
        // the end. The process may be suspended meanwhile, and that is iOS's
        // call to make.
        return (true, .none)
    case .interruptionEnded:
        // Resumed whatever `shouldResume` says: the hint is about audio a
        // person listens to, silence disturbs nobody, and without it the app
        // is suspended in the middle of a download.
        return (false, reconcile(wanted: wanted, interrupted: false, playing: playing))
    case .becameActive:
        // An app suspended during the call may never hear the interruption
        // end: without this the keep-alive would wait for it forever.
        return (false, reconcile(wanted: wanted, interrupted: false, playing: playing))
    case .mediaServicesReset:
        return (false, wanted ? .rebuild : .discard)
    case .routeChanged, .check:
        return (interrupted, reconcile(wanted: wanted, interrupted: interrupted, playing: playing))
    }
}

private func reconcile(wanted: Bool, interrupted: Bool, playing: Bool) -> KeepAliveAudioEffect {
    if !wanted { return playing ? .stop : .none }
    if interrupted || playing { return .none }
    return .start
}

// --- What: the silence ----------------------------------------------------------------

/// A WAV of [seconds] of silence, 16-bit mono at [sampleRate]: built in
/// memory, so the plugin ships no audio file. The player loops it.
public func silentWav(seconds: Int = 1, sampleRate: Int = 8000) -> [UInt8] {
    let dataBytes = seconds * sampleRate * 2
    var bytes: [UInt8] = []
    func ascii(_ text: String) { bytes += Array(text.utf8) }
    func le32(_ value: Int) { bytes += (0..<4).map { UInt8((value >> (8 * $0)) & 0xFF) } }
    func le16(_ value: Int) { bytes += (0..<2).map { UInt8((value >> (8 * $0)) & 0xFF) } }
    ascii("RIFF")
    le32(36 + dataBytes)
    ascii("WAVE")
    ascii("fmt ")
    le32(16)
    le16(1)  // PCM
    le16(1)  // mono
    le32(sampleRate)
    le32(sampleRate * 2)  // bytes per second
    le16(2)  // block align
    le16(16)  // bits per sample
    ascii("data")
    le32(dataBytes)
    return bytes + [UInt8](repeating: 0, count: dataBytes)
}
