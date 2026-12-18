import AmuleEngineCore
import AmuleEngineEntryPoints
import Foundation
import Network
import UIKit
import os

let engineLog = Logger(subsystem: "amule.engine", category: "engine")

/// The engine inside the app's process: `amuled` and `amuleapi` on two
/// threads of their own (iOS lets no app start a process), their files, and
/// what governs them — the person's «Ferma»/«Avvia», «Wi-Fi only», the save
/// when the app is hidden, the router's ports, the background keep-alive.
/// The decisions are in AmuleEngineCore; here only their effects.
///
/// One per process, on purpose (`shared`): the engine's threads can be
/// started once in a process (re-entering amuled's `main` is unverified,
/// docs/plans/ios.md, C3), whatever number of Flutter engines registers the
/// plugin. Its state is touched on the main thread only; the file work and
/// the calls to amuleapi run on [work], in order.
final class AmuleEngineRunner {
    static let shared = AmuleEngineRunner()

    private var listeners: [(NativeEngineState) -> Void] = []
    private var config: NativeEngineConfig?
    private var persisted = EngineStateFile()
    private var started = false
    private var preparing = false
    private var failure: EngineFailure?
    private var facts: NetworkFacts?
    private var suspended = false
    private var pendingSuspension: DispatchWorkItem?
    // What the last confirmed connection step left the running engine in;
    // nil before the first (see `connectionStep`). Set only once amuleapi
    // has done it: the phase Dart sees follows it.
    private var appliedConnection: Bool?
    // A connection step is running on [work], or a retry is scheduled.
    private var connectionBusy = false
    // amuleapi answered a healthy `/health` since the threads started.
    private var answered = false
    // Read by the amuleapi thread and the save on hide, written by the
    // threads that end: behind a lock, not the main thread.
    private let threads = EngineThreadFlags()
    private var portMapper: AmulePortMapper?
    private var pathMonitor: NWPathMonitor?
    private let keepAlive = AmuleKeepAlive()
    /// The copies of the finished files into `Documents/`; nil when the app
    /// wants no copies (`exportFolderName` null).
    private(set) var exporter: AmuleExporter?
    // The last downloads read found work worth the battery
    // (`downloadsWorthKeepingAlive`); read only while the switch is on.
    private var downloading = false
    // A downloads read is running on [work], or the next one is scheduled.
    private var keepAlivePolling = false
    // A paired device is streaming one of the phone's files (home sharing):
    // the keep-alive holds the app for it too, told by the Dart server.
    private var lanStreaming = false

    /// The keep-alive's silence is playing: the home sharing front serves in
    /// the background only then.
    var keepAlivePlaying: Bool { keepAlive.playing }

    /// On the main thread, when [keepAlivePlaying] changes.
    var onKeepAlivePlayingChanged: (() -> Void)? {
        get { keepAlive.onPlayingChanged }
        set { keepAlive.onPlayingChanged = newValue }
    }

    private let work = DispatchQueue(label: "amule.engine.work")
    // Apart from [work]: Dart's login must not wait behind a resume that
    // waits for amuleapi.
    private let secretsQueue = DispatchQueue(label: "amule.engine.secrets")
    private var cachedSecrets: AmuleSecrets?
    // Read and written on [work] only, once the engine's folder exists.
    private var apiSession: AmuleApiSession?

    private init() {
        NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.saveNow() }
    }

    func addListener(_ listener: @escaping (NativeEngineState) -> Void) {
        listeners.append(listener)
    }

    // --- Folders ---------------------------------------------------------------------

    /// `Library/Application Support/amule/`: invisible in Files, like
    /// Android's internal storage. Never `Documents/`, which Files shows: aMule
    /// shares its `IncomingDir`, and whatever the person dropped there would
    /// be published (the desktop's reason, CLAUDE.md *Platforms*).
    private static var engineDir: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("amule", isDirectory: true)
    }

    private static var stateFile: URL { engineDir.appendingPathComponent(".engine_state") }

    /// The engine's folder, created if missing and excluded from iCloud and
    /// computer backups, and from a new phone: the eD2k identity, the
    /// passwords file, gigabytes of Temp, the plugin's own state. Wherever the
    /// folder may be created first, so no file lands in it before the
    /// attribute; and at every start, because a restored copy does not carry
    /// it (decided, docs/plans/ios.md, section 5).
    ///
    /// Its data protection is set too, not left to the default: readable from
    /// the first unlock until the phone is turned off, so the engine goes on
    /// writing with the screen locked. A Data Protection capability added to
    /// the app later would make `complete` the default for new files, and the
    /// engine would fail on its first write behind the lock.
    static func ensureEngineDir() throws -> URL {
        var dir = engineDir
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try dir.setResourceValues(values)
        try FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: dir.path)
        return dir
    }

    /// Home sharing's folder, `Library/Application Support/amule-lan/`: the
    /// Dart server's paired clients, known networks and upload record. Out of
    /// backups and with the engine's data protection, for the engine's
    /// reasons: a token's hash restored on another phone, or a write behind
    /// the lock that fails. Here, beside the engine's folder, so that one file
    /// sets both attributes (guarded).
    static func ensureLanDir() throws -> URL {
        var dir = engineDir.deletingLastPathComponent().appendingPathComponent("amule-lan", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try dir.setResourceValues(values)
        try FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: dir.path)
        return dir
    }

    /// The engine's finished files, the `IncomingDir` the conf is written with:
    /// what home sharing lists.
    static var incomingDir: URL { engineDir.appendingPathComponent("Incoming", isDirectory: true) }

    // --- Pigeon's calls ---------------------------------------------------------------

    func configure(_ config: NativeEngineConfig) {
        let first = self.config == nil
        self.config = config
        guard first else { return }
        // Independent of the engine's threads: what finished before «Ferma»,
        // or in an earlier launch, is copied all the same.
        if config.exportFolderName != nil {
            let exporter = AmuleExporter(engineDir: Self.engineDir)
            exporter.start()
            self.exporter = exporter
        }
        persisted = parseEngineState(try? String(contentsOf: Self.stateFile, encoding: .utf8))
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in self?.pathChanged(path) }
        monitor.start(queue: .main)
        pathMonitor = monitor
        update()
    }

    func apiPassword(_ completion: @escaping (String) -> Void) {
        secretsQueue.async { completion(self.secrets().apiPassword) }
    }

    private var phase: EnginePhase {
        enginePhaseOf(
            wanted: !persisted.stoppedByUser, started: started, answered: answered, suspended: suspended,
            applied: appliedConnection, failure: failure)
    }

    var state: NativeEngineState {
        let nativePhase: NativeEnginePhase =
            switch phase {
            case .stopped: .stopped
            case .starting: .starting
            case .running: .running
            case .waitingForWifi: .waitingForWifi
            case .failed: .failed
            }
        return NativeEngineState(
            phase: nativePhase,
            failure: failure == nil ? .none : .gaveUp,
            wifiOnly: wifiOnly,
            onMeteredWifi: facts?.onMeteredWifi ?? false,
            // The plugin posts no notification on iOS: nothing to ask for.
            notifications: .granted,
            // A failed engine cannot start again in this process: the app
            // says to close and reopen it, not «Riavvia».
            restartable: false,
            backgroundKeepAliveAvailable: true,
            backgroundKeepAlive: persisted.backgroundKeepAlive)
    }

    /// «Avvia»: clears the person's stop. The engine's threads start if they
    /// never did; otherwise it goes back on the networks.
    func startEngine() {
        persisted.stoppedByUser = false
        savePersisted()
        update()
    }

    /// «Ferma»: the engine does not end — it ends with the app — but it leaves
    /// the networks and pauses what it was transferring, and stays so at the
    /// next launch (decided, docs/plans/ios.md, section 13).
    func stopEngine() {
        persisted.stoppedByUser = true
        savePersisted()
        update()
    }

    func setWifiOnly(_ wifiOnly: Bool) {
        persisted.wifiOnly = wifiOnly
        savePersisted()
        decideNetwork(userToggled: true)
        publish()
    }

    /// The background keep-alive's switch: off by default, kept with the
    /// person's other choices. Turned off, the audio stops at once.
    func setBackgroundKeepAlive(_ enabled: Bool) {
        persisted.backgroundKeepAlive = enabled
        savePersisted()
        publish()
    }

    /// From the Dart server: a paired device is streaming, or no longer.
    func setLanStreaming(_ streaming: Bool) {
        guard streaming != lanStreaming else { return }
        lanStreaming = streaming
        applyKeepAlive()
    }

    // --- State ------------------------------------------------------------------------

    private var wifiOnly: Bool { persisted.wifiOnly ?? config?.wifiOnlyDefault ?? true }

    private func update() {
        guard let config else { return }
        if shouldStartEngine(
            wanted: !persisted.stoppedByUser, suspended: suspended, started: started || preparing,
            failed: failure != nil)
        {
            prepareAndStart(config)
        } else if started {
            applyConnection()
        }
        publish()
    }

    private func publish() {
        let current = state
        for listener in listeners { listener(current) }
        pollDownloadsForKeepAlive()
        applyKeepAlive()
    }

    private func applyKeepAlive() {
        keepAlive.set(
            wanted: keepAliveWanted(
                enabled: persisted.backgroundKeepAlive, phase: phase, downloading: downloading,
                streaming: lanStreaming))
    }

    // --- Background keep-alive ----------------------------------------------------------

    /// Every [keepAlivePollSeconds] while the switch is on and the engine is
    /// on the networks: whether anything is worth keeping the app alive for.
    /// Read here, not told by Dart: the decision stays native, and does not
    /// depend on which of Dart's reads happen to run in the background.
    private func pollDownloadsForKeepAlive() {
        guard persisted.backgroundKeepAlive, appliedConnection == true, failure == nil else {
            // Forgotten, not kept: after «Ferma» or the switch, the audio
            // waits for a fresh read instead of starting on an old one.
            downloading = false
            return
        }
        guard !keepAlivePolling else { return }
        keepAlivePolling = true
        work.async {
            // Set before the threads, so there by now; but a nil must not
            // leave the poll marked running for good.
            guard let session = self.apiSession else {
                DispatchQueue.main.async { self.keepAlivePolling = false }
                return
            }
            let activities = downloadActivitiesOf(json: session.call("GET", "/api/v1/downloads")?.json)
            let refused = session.loginRefused
            DispatchQueue.main.async {
                // No answer: the last one stands until the next read.
                if let activities { self.downloading = downloadsWorthKeepingAlive(activities) }
                DispatchQueue.main.asyncAfter(deadline: .now() + keepAlivePollSeconds) {
                    self.keepAlivePolling = false
                    self.pollDownloadsForKeepAlive()
                }
                if refused {
                    // As a refused connection step: the engine is out of
                    // reach for this launch, and so are its ports.
                    self.failure = .gaveUp
                    self.portMapper?.forgetNetwork()
                    self.publish()
                } else {
                    // Dart's state did not change: only the audio may.
                    self.applyKeepAlive()
                }
            }
        }
    }

    /// From the main thread: queued on [work], behind the step running there,
    /// and serialized when it is written, not when it is asked for — a
    /// snapshot taken here would land after the step's own record and
    /// overwrite it with an older state. Safe because the main thread never
    /// waits on [work] (no `work.sync` anywhere in the runner).
    private func savePersisted() {
        work.async { Self.writeState(DispatchQueue.main.sync { serializeEngineState(self.persisted) }) }
    }

    /// From a step on [work]: [change] applied on main, the file written
    /// before the step goes on. `savePersisted` would queue the write behind
    /// the step itself, after the changes the record is there to undo — a
    /// kill in between lost the person's limits.
    ///
    /// - Returns: false if the file could not be written: the step must not
    ///   make the change the record was there to undo.
    private func persistNow(_ change: () -> Void) -> Bool {
        let text = DispatchQueue.main.sync {
            change()
            return serializeEngineState(persisted)
        }
        return Self.writeState(text)
    }

    @discardableResult
    private static func writeState(_ text: String) -> Bool {
        do {
            _ = try ensureEngineDir()
            try text.write(to: stateFile, atomically: true, encoding: .utf8)
            return true
        } catch {
            engineLog.error("Saving the engine's state failed: \(error.localizedDescription)")
            return false
        }
    }

    // --- Network ----------------------------------------------------------------------

    private func pathChanged(_ path: NWPath) {
        facts = networkFactsOf(
            satisfied: path.status == .satisfied, wifi: path.usesInterfaceType(.wifi),
            wired: path.usesInterfaceType(.wiredEthernet), expensive: path.isExpensive)
        decideNetwork(userToggled: false)
        mapPortsIfOnTheNetworks()
        publish()
    }

    private func decideNetwork(userToggled: Bool) {
        let action = decideNetworkAction(
            wifiOnly: wifiOnly, unmetered: facts?.unmetered, suspended: suspended,
            engineAlive: started, suspendPending: pendingSuspension != nil, userToggled: userToggled)
        switch action {
        case .none: return
        case .suspendNow:
            pendingSuspension?.cancel()
            pendingSuspension = nil
            suspended = true
        case .suspendLater:
            let item = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.pendingSuspension = nil
                // Still metered after the grace: called again as a dead engine
                // would be, which suspends now (Android's rule).
                if decideNetworkAction(
                    wifiOnly: self.wifiOnly, unmetered: self.facts?.unmetered, suspended: self.suspended)
                    == .suspendNow
                {
                    self.suspended = true
                    self.update()
                }
            }
            pendingSuspension = item
            DispatchQueue.main.asyncAfter(deadline: .now() + suspendGraceSeconds, execute: item)
            return
        case .cancelPending:
            pendingSuspension?.cancel()
            pendingSuspension = nil
            return
        case .resume:
            suspended = false
        }
        update()
    }

    // --- Start ------------------------------------------------------------------------

    private func prepareAndStart(_ config: NativeEngineConfig) {
        preparing = true
        let ports = EnginePorts(
            apiPort: Int(config.apiPort), ecPort: Int(config.ecPort), tcpPort: Int(config.tcpPort),
            udpPort: Int(config.udpPort))
        work.async {
            let dir: URL
            do {
                dir = try self.prepareFiles(ports: ports, config: config)
            } catch {
                // Without its files the engine would start on stale or
                // missing paths (an old container's, a missing password):
                // better a failure that says so.
                engineLog.error("Preparing the engine's files failed: \(error.localizedDescription)")
                DispatchQueue.main.async {
                    self.preparing = false
                    self.failure = .gaveUp
                    self.publish()
                }
                return
            }
            let secrets = self.secretsQueue.sync { self.secrets() }
            self.apiSession = AmuleApiSession(
                host: engineLoopbackHost, apiPort: ports.apiPort, password: secrets.apiPassword)
            DispatchQueue.main.async {
                self.portMapper = AmulePortMapper(
                    tcpPort: ports.tcpPort, udpPort: ports.udpPort, nonceSeed: secrets.pcpNonceSeed)
                self.launchThreads(dir: dir, ecPort: ports.ecPort)
            }
        }
    }

    /// On [work]: everything the engine reads, as it must be at every start.
    private func prepareFiles(ports: EnginePorts, config: NativeEngineConfig) throws -> URL {
        let files = FileManager.default
        let dir = try Self.ensureEngineDir()
        let temp = dir.appendingPathComponent("Temp", isDirectory: true)
        let incoming = Self.incomingDir
        for folder in [temp, incoming] {
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
        }

        let secrets = secretsQueue.sync { self.secrets() }
        let conf = dir.appendingPathComponent("amule.conf")
        try write(
            amuleConfAtStart(
                existing: try? String(contentsOf: conf, encoding: .utf8), tempDir: temp.path,
                incomingDir: incoming.path, ports: ports, ecPasswordDigest: secrets.ecPasswordDigest),
            to: conf)
        let apiConf = dir.appendingPathComponent("amuleapi.conf")
        try write(
            amuleApiConfAtStart(
                existing: try? String(contentsOf: apiConf, encoding: .utf8), ports: ports,
                ecPasswordDigest: secrets.ecPasswordDigest),
            to: apiConf)
        let passwords = dir.appendingPathComponent("amuleapi-passwords")
        let size = (try? files.attributesOfItem(atPath: passwords.path)[.size] as? Int) ?? 0
        if adminPasswordNeedsApplying(passwordsFileHasContent: size > 0, apiApplied: secrets.apiApplied) {
            try write(amuleApiPasswordsFile(apiPassword: secrets.apiPassword), to: passwords)
            secretsQueue.sync {
                let applied = secrets.applied()
                AmuleSecretStore.save(applied)
                cachedSecrets = applied
            }
        }
        // Left by every kill, which on iOS is every exit (docs/plans/ios.md,
        // C10). The container is private and one app runs one engine, so here
        // the lock proves nothing.
        try? files.removeItem(at: dir.appendingPathComponent("muleLock"))

        prepareBootstrap(
            dir.appendingPathComponent("server.met"), minBytes: serverMetMinBytes, urls: config.serverMetUrls,
            isValid: isValidServerMet)
        prepareBootstrap(
            dir.appendingPathComponent("nodes.dat"), minBytes: nodesDatMinBytes, urls: config.nodesDatUrls,
            isValid: isValidNodesDat)
        return dir
    }

    /// Owner-only, as amuleapi demands of its files (it refuses to start
    /// otherwise), and written whole.
    private func write(_ text: String, to url: URL) throws {
        try Data(text.utf8).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private func prepareBootstrap(_ file: URL, minBytes: Int, urls: [String], isValid: ([UInt8]) -> Bool) {
        let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int) ?? nil
        guard needsBootstrapDownload(exists: size != nil, length: size ?? 0, minBytes: minBytes) else { return }
        for address in urls {
            guard let url = URL(string: address), url.scheme == "https" else { continue }
            let bytes = CappedDownload.fetch(url, maxBytes: bootstrapMaxBytes, deadline: 30)
            if let bytes, isValid(bytes) {
                do {
                    try Data(bytes).write(to: file, options: .atomic)
                    engineLog.info("Downloaded \(file.lastPathComponent, privacy: .public)")
                    return
                } catch {
                    engineLog.error("Writing \(file.lastPathComponent, privacy: .public) failed: \(error.localizedDescription)")
                }
            }
        }
        engineLog.error("No valid \(file.lastPathComponent, privacy: .public) from the configured addresses")
    }

    /// The two threads, with 8 MB stacks (aMule's recursion wants more than a
    /// secondary thread's default). amuleapi starts once amuled's EC port
    /// answers: before, its first connection would fail and it would exit.
    private func launchThreads(dir: URL, ecPort: Int) {
        preparing = false
        started = true
        let configDir = "--config-dir=\(dir.path)/"
        let threads = self.threads
        let daemon = Thread {
            let rc = Self.run(amuled_main, ["amuled", configDir])
            threads.amuledEnded = true
            DispatchQueue.main.async { self.engineEnded("amuled", rc) }
        }
        let api = Thread {
            while !Self.portAnswers(ecPort) {
                if threads.amuledEnded { return }
                Thread.sleep(forTimeInterval: 0.25)
            }
            let rc = Self.run(amuleapi_main, ["amuleapi", configDir])
            DispatchQueue.main.async { self.engineEnded("amuleapi", rc) }
        }
        for (thread, name) in [(daemon, "amuled"), (api, "amuleapi")] {
            thread.name = name
            thread.stackSize = 8 << 20
            thread.start()
        }
        engineLog.info("Engine threads started")
        update()
    }

    /// The argument strings stay allocated: the engine keeps argv for its whole
    /// life, which is the process's.
    private static func run(
        _ entry: (Int32, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?) -> Int32, _ arguments: [String]
    ) -> Int32 {
        let argv = UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>.allocate(capacity: arguments.count + 1)
        for (index, argument) in arguments.enumerated() { argv[index] = strdup(argument) }
        argv[arguments.count] = nil
        return entry(Int32(arguments.count), argv)
    }

    private static func portAnswers(_ port: Int) -> Bool {
        let fd = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = UInt16(port).bigEndian
        address.sin_addr.s_addr = inet_addr(engineLoopbackHost)
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0
            }
        }
    }

    /// An entry point returned: the engine cannot start again in this
    /// process, and the app's next launch is what restarts it.
    private func engineEnded(_ name: String, _ rc: Int32) {
        engineLog.error("\(name, privacy: .public) ended with \(rc): the engine is down until the app restarts")
        failure = .gaveUp
        portMapper?.forgetNetwork()
        publish()
    }

    // --- Connection -------------------------------------------------------------------

    /// Takes the running engine off the networks, or puts it back, as the
    /// person and the network want it — one step at a time on [work], and the
    /// phase follows only what amuleapi confirmed. A step that fails is tried
    /// again later; a refused login ends it (`failure`), since every further
    /// attempt would count against amuleapi's limiter, shared with Dart.
    private func applyConnection() {
        guard started, failure == nil, !connectionBusy else { return }
        let wanted = connectionWanted(wanted: !persisted.stoppedByUser, suspended: suspended)
        let step = connectionStep(applied: appliedConnection, wanted: wanted)
        guard step != .none, let session = apiSession else { return }
        connectionBusy = true
        if step == .suspend { portMapper?.forgetNetwork() }
        work.async {
            let outcome = self.run(step, session)
            DispatchQueue.main.async { self.finished(step, outcome) }
        }
    }

    private enum StepOutcome { case done, retry, refused }

    private func finished(_ step: ConnectionStep, _ outcome: StepOutcome) {
        switch outcome {
        case .done:
            connectionBusy = false
            appliedConnection = step == .resume
            mapPortsIfOnTheNetworks()
            publish()
            // The wanted state may have changed while the step ran.
            applyConnection()
        case .retry:
            engineLog.error("amuleapi did not complete the connection step: trying again in 15 s")
            DispatchQueue.main.asyncAfter(deadline: .now() + 15) {
                self.connectionBusy = false
                self.applyConnection()
            }
        case .refused:
            connectionBusy = false
            failure = .gaveUp
            portMapper?.forgetNetwork()
            publish()
        }
    }

    /// On [work].
    private func run(_ step: ConnectionStep, _ session: AmuleApiSession) -> StepOutcome {
        guard session.waitUntilReady(timeout: 120) else { return .retry }
        DispatchQueue.main.async {
            if !self.answered {
                self.answered = true
                self.publish()
            }
        }
        let outcome: StepOutcome =
            switch step {
            case .suspend: suspendTransfers(session)
            case .resume: resumeTransfers(session)
            case .none: .done
            }
        return session.loginRefused ? .refused : outcome
    }

    /// On [work]. Every record is written before what it records: a kill in
    /// between still finds what to undo.
    private func suspendTransfers(_ session: AmuleApiSession) -> StepOutcome {
        guard let current = engineLimitsOf(preferences: session.call("GET", "/api/v1/preferences")?.json),
            let list = (session.call("GET", "/api/v1/downloads")?.json as? [String: Any])?["downloads"]
                as? [[String: Any]]
        else { return .retry }
        let toPause = downloadsToPause(
            list.compactMap { item in
                guard let hash = item["hash"] as? String, isFileHash(hash), let status = item["status"] as? String
                else { return nil }
                return (hash: hash, status: status)
            })
        guard
            persistNow({
                persisted.limitsBeforeSuspension = limitsToRecord(
                    recorded: persisted.limitsBeforeSuspension, current: current)
                persisted.pausedBySuspension = Array(Set(persisted.pausedBySuspension + toPause)).sorted()
            })
        else { return .retry }
        guard session.call("PATCH", "/api/v1/preferences", body: quietLimitsPatch())?
            .succeeded == true
        else { return .retry }
        for hash in toPause {
            guard session.call("PATCH", "/api/v1/downloads/\(hash)", body: ["action": "pause"])?.succeeded == true
            else { return .retry }
        }
        // Stopped is claimed here, before the disconnection, and not after:
        // nothing transfers any more, and Dart, told after, would see the
        // networks drop first and reconnect them (its automatic healing).
        let previous = DispatchQueue.main.sync { () -> Bool? in
            let previous = appliedConnection
            appliedConnection = false
            publish()
            return previous
        }
        guard session.call("POST", "/api/v1/networks/disconnect", body: ["network": "both"])?.succeeded == true
        else {
            DispatchQueue.main.sync {
                appliedConnection = previous
                publish()
            }
            return .retry
        }
        engineLog.info("Engine off the networks, \(toPause.count) downloads paused, limits quiet")
        return .done
    }

    private func resumeTransfers(_ session: AmuleApiSession) -> StepOutcome {
        let (recorded, paused) = DispatchQueue.main.sync {
            (persisted.limitsBeforeSuspension, persisted.pausedBySuspension)
        }
        if recorded != nil {
            guard let current = engineLimitsOf(preferences: session.call("GET", "/api/v1/preferences")?.json)
            else { return .retry }
            if let restore = limitsToRestore(recorded: recorded, current: current) {
                guard session.call("PATCH", "/api/v1/preferences", body: engineLimitsPatch(restore))?
                    .succeeded == true
                else { return .retry }
            }
            guard persistNow({ persisted.limitsBeforeSuspension = nil }) else { return .retry }
        }
        guard session.call("POST", "/api/v1/networks/connect", body: ["network": "both"])?.succeeded == true
        else { return .retry }
        for hash in paused {
            // A download removed meanwhile answers 404: nothing to resume.
            guard let reply = session.call("PATCH", "/api/v1/downloads/\(hash)", body: ["action": "resume"]),
                reply.succeeded || reply.status == 404
            else { return .retry }
        }
        guard persistNow({ persisted.pausedBySuspension.removeAll { paused.contains($0) } }) else {
            return .retry
        }
        engineLog.info("Engine back on the networks, \(paused.count) downloads resumed")
        return .done
    }

    /// Ports are asked of the router only for an engine that is on the
    /// networks, on an unmetered path; otherwise the mapper forgets the
    /// network and stops renewing.
    private func mapPortsIfOnTheNetworks() {
        if appliedConnection == true, failure == nil, facts?.unmetered == true,
            connectionWanted(wanted: !persisted.stoppedByUser, suspended: suspended)
        {
            portMapper?.networkChanged()
        } else {
            portMapper?.forgetNetwork()
        }
    }

    // --- Hidden -----------------------------------------------------------------------

    /// iOS ends a suspended app with SIGKILL, so every exit is a hard kill
    /// (docs/plans/ios.md, C10): what amuled has not saved by then is
    /// downloaded again. The save when the app is hidden is the one
    /// mitigation, inside a background task (9–21 ms on the iPhone).
    private func saveNow() {
        // amuled alone matters: a dead amuleapi does not stop it saving.
        guard started, !threads.amuledEnded else { return }
        var task = UIBackgroundTaskIdentifier.invalid
        // Once, from whichever comes first: the save or the expiry. On main.
        let end = {
            guard task != .invalid else { return }
            UIApplication.shared.endBackgroundTask(task)
            task = .invalid
        }
        task = UIApplication.shared.beginBackgroundTask(withName: "amule.engine.save") { end() }
        DispatchQueue.global(qos: .userInitiated).async {
            let rc = amuled_save_now(5000)
            engineLog.info("Engine saved on hide: \(rc)")
            DispatchQueue.main.async { end() }
        }
    }

    // --- Secrets ----------------------------------------------------------------------

    /// On [secretsQueue].
    private func secrets() -> AmuleSecrets {
        if let cachedSecrets { return cachedSecrets }
        let loaded = AmuleSecretStore.loadOrCreate()
        cachedSecrets = loaded
        return loaded
    }
}

/// What the engine's threads tell the rest: written by a thread that ends,
/// read by the other and by the save on hide, so behind a lock.
final class EngineThreadFlags: @unchecked Sendable {
    private let lock = NSLock()
    private var ended = false

    var amuledEnded: Bool {
        get { lock.withLock { ended } }
        set { lock.withLock { ended = newValue } }
    }
}

/// A bootstrap file's download: refused when it announces more than
/// [maxBytes], stopped when it streams more, and abandoned at [deadline]
/// seconds in total — the request timeout alone fires only on silence, and a
/// server sending a byte now and then would hold the start forever.
final class CappedDownload: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let maxBytes: Int
    private var data = Data()
    private var ok = false
    private let done = DispatchSemaphore(value: 0)

    private init(maxBytes: Int) {
        self.maxBytes = maxBytes
    }

    static func fetch(_ url: URL, maxBytes: Int, deadline: TimeInterval) -> [UInt8]? {
        let download = CappedDownload(maxBytes: maxBytes)
        let session = URLSession(configuration: .ephemeral, delegate: download, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        let task = session.dataTask(with: request)
        task.resume()
        if download.done.wait(timeout: .now() + deadline) == .timedOut {
            task.cancel()
            return nil
        }
        return download.ok ? Array(download.data) : nil
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        let status = (response as? HTTPURLResponse)?.statusCode
        completionHandler(status == 200 && response.expectedContentLength <= Int64(maxBytes) ? .allow : .cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
        data.append(chunk)
        if data.count > maxBytes { dataTask.cancel() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        ok = error == nil && data.count <= maxBytes
        done.signal()
    }
}
