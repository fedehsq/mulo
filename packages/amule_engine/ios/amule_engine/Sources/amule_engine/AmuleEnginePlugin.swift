import Flutter
import UIKit

/// The plugin's iOS side: pigeon's `EngineHostApi` over [AmuleEngineRunner].
///
/// The copies of the finished files go to the app's `Documents/`
/// ([AmuleExporter]), opened where they are, as on the desktop: no phases to
/// list (`getExports` is empty), a folder with nothing to choose, «Apri»
/// through the share sheet, and the folder shown in Files. Home sharing
/// (phase 6, docs/plans/ios.md) is a Dart server behind the TLS front
/// ([AmuleLanFront]): the LAN methods of Android's native server answer as
/// unavailable, and the front's methods serve it.
public final class AmuleEnginePlugin: NSObject, FlutterPlugin, EngineHostApi {
    private let runner = AmuleEngineRunner.shared
    private var front: AmuleLanFront?

    public static func register(with registrar: FlutterPluginRegistrar) {
        let plugin = AmuleEnginePlugin()
        let events = EngineEvents(binaryMessenger: registrar.messenger())
        plugin.runner.addListener { state in events.onEngineStateChanged(state: state) { _ in } }
        let runner = plugin.runner
        let front = AmuleLanFront(keepAlivePlaying: { runner.keepAlivePlaying }) { facts in
            events.onLanFrontFactsChanged(facts: facts) { _ in }
        }
        runner.onKeepAlivePlayingChanged = { [weak front] in front?.refreshFacts() }
        plugin.front = front
        EngineHostApiSetup.setUp(binaryMessenger: registrar.messenger(), api: plugin)
    }

    func configure(config: NativeEngineConfig) throws {
        runner.configure(config)
    }

    func getApiPassword(completion: @escaping (Result<String, Error>) -> Void) {
        runner.apiPassword { password in DispatchQueue.main.async { completion(.success(password)) } }
    }

    func getEngineState() throws -> NativeEngineState { runner.state }

    func getExports(completion: @escaping (Result<[NativeFileExport], Error>) -> Void) {
        completion(.success([]))
    }

    func startEngine() throws { runner.startEngine() }

    func stopEngine() throws { runner.stopEngine() }

    func setWifiOnly(wifiOnly: Bool) throws { runner.setWifiOnly(wifiOnly) }

    func setBackgroundKeepAlive(enabled: Bool) throws { runner.setBackgroundKeepAlive(enabled) }

    /// The share sheet on the file: iOS has no default app to open it with,
    /// and the sheet offers the apps that take it, Files' «Save» included.
    /// System UI, like Android's chooser: the plugin draws nothing of its own.
    /// The ban on opening what the system would run is Dart's gateway's, the
    /// desktop's list.
    func openExport(
        fileName: String, sizeBytes: Int64, completion: @escaping (Result<NativeOpenResult, Error>) -> Void
    ) {
        guard let exporter = runner.exporter else { return completion(.success(.notAllowed)) }
        exporter.fileToOpen(name: fileName, sizeBytes: sizeBytes) { url in
            guard let url else { return completion(.success(.missing)) }
            completion(.success(Self.share(url) ? .opened : .noApp))
        }
    }

    /// Files, on the app's folder, when the copy is there to be seen: the
    /// engine's own file is not in Files.
    func showExportInFolder(
        fileName: String, sizeBytes: Int64, completion: @escaping (Result<NativeOpenResult, Error>) -> Void
    ) {
        guard let exporter = runner.exporter, let folder = exporter.documentsInFiles else {
            return completion(.success(.notAllowed))
        }
        exporter.copyPresent(name: fileName, sizeBytes: sizeBytes) { present in
            guard present else { return completion(.success(.missing)) }
            UIApplication.shared.open(folder) { opened in completion(.success(opened ? .opened : .noApp)) }
        }
    }

    func confirmExported(
        fileName: String, sizeBytes: Int64, completion: @escaping (Result<NativeExportCheck, Error>) -> Void
    ) {
        guard let exporter = runner.exporter else {
            return completion(.success(NativeExportCheck(status: .unverifiable)))
        }
        exporter.confirm(name: fileName, sizeBytes: sizeBytes) { completion(.success($0)) }
    }

    func getSaveFolder(completion: @escaping (Result<NativeSaveFolder, Error>) -> Void) {
        guard let exporter = runner.exporter else { return completion(.success(NativeSaveFolder(kind: .downloads))) }
        // Read here, on the main thread, as UIKit wants it.
        let onIpad = UIDevice.current.userInterfaceIdiom == .pad
        exporter.copiesHalted { halted in
            completion(.success(NativeSaveFolder(kind: .appDocuments, copiesHalted: halted, onIpad: onIpad)))
        }
    }

    // Nothing to choose: the copies go to the app's folder (Dart offers no
    // «Cambia» for it). A document picker could come later.
    func chooseSaveFolder(completion: @escaping (Result<NativeSaveFolder, Error>) -> Void) {
        getSaveFolder(completion: completion)
    }

    func resetSaveFolder(completion: @escaping (Result<NativeSaveFolder, Error>) -> Void) {
        getSaveFolder(completion: completion)
    }

    /// From the window in front: on an iPad the sheet is a popover, anchored
    /// at the middle of the screen. False without a window to present from.
    private static func share(_ url: URL) -> Bool {
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
        guard var presenter = window?.rootViewController else { return false }
        while let next = presenter.presentedViewController { presenter = next }
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(
                x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 0, height: 0)
            popover.permittedArrowDirections = []
        }
        presenter.present(sheet, animated: true)
        return true
    }

    func requestNotificationPermission() throws {}

    func declineNotificationPermission() throws {}

    func openNotificationSettings() throws {}

    func getLanSharing() throws -> NativeLanSharing {
        NativeLanSharing(
            available: false, enabled: false, listening: false, reason: .off, onKnownNetwork: false,
            uploadLowered: false)
    }

    func getLanClients(completion: @escaping (Result<[NativeLanClient], Error>) -> Void) {
        completion(.success([]))
    }

    func setLanSharing(enabled: Bool) throws {}

    func revokeLanClient(id: String, completion: @escaping (Result<Void, Error>) -> Void) {
        completion(.success(()))
    }

    func cancelPairing() throws {}

    func beginPairing(
        host: String, port: Int64, secret: String, name: String,
        completion: @escaping (Result<NativePairingOutcome, Error>) -> Void
    ) {
        completion(.success(.unavailable))
    }

    /// iOS has no public way to open the Camera app: the person opens it, or
    /// the Control Center's code scanner (docs/plans/ios.md, section 1).
    func openCamera() throws -> NativeCameraResult { .noApp }

    func getLanPlaybacks() throws -> [NativeLanPlayback] { [] }

    func stopLanPlayback(clientId: String) throws {}

    // --- Home sharing's TLS front -------------------------------------------------------

    func hasLanFront() throws -> Bool { true }

    /// The identity (the Secure Enclave key, made the first time) and the
    /// folders; off the main thread.
    func prepareLanFront(completion: @escaping (Result<NativeLanFrontInfo?, Error>) -> Void) {
        guard let front else { return completion(.success(nil)) }
        DispatchQueue.global(qos: .userInitiated).async {
            let identity = front.prepareIdentity()
            let dataDir = try? AmuleEngineRunner.ensureLanDir()
            DispatchQueue.main.async {
                guard let identity, let dataDir else { return completion(.success(nil)) }
                completion(
                    .success(
                        NativeLanFrontInfo(
                            fingerprint: identity.fingerprint, dataDir: dataDir.path,
                            incomingDir: AmuleEngineRunner.incomingDir.path, deviceName: UIDevice.current.name)))
            }
        }
    }

    func getLanFrontFacts() throws -> NativeLanFrontFacts {
        front?.facts ?? NativeLanFrontFacts(held: false, wifiUp: false, dnsServers: [])
    }

    func openLanFront(
        address: String, port: Int64, serviceType: String, relayPort: Int64, relaySecret: String,
        advertise: Bool, completion: @escaping (Result<NativeLanFrontOpen, Error>) -> Void
    ) {
        guard let front else { return completion(.success(.bindFailed)) }
        front.open(
            address: address, port: Int(port), serviceType: serviceType, relayPort: Int(relayPort),
            relaySecret: relaySecret, advertise: advertise
        ) { result in DispatchQueue.main.async { completion(.success(result)) } }
    }

    func closeLanFront() throws { front?.close() }

    func setLanStreaming(streaming: Bool) throws { runner.setLanStreaming(streaming) }
}
