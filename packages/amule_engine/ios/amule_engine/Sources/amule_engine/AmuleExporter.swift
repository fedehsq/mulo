import AmuleEngineCore
import Foundation
import UIKit

/// The copies of the finished files, from the engine's private `Incoming` into
/// the app's `Documents/`, which Files shows as «On My iPhone › <the app>»
/// (`UIFileSharingEnabled`, `LSSupportsOpeningDocumentsInPlace`). The file
/// work is AmuleEngineCore's `FileExporter` (tested on the Mac); here only
/// when it runs, and the answers to pigeon.
///
/// `Incoming` is never `Documents/`: aMule shares its `IncomingDir`, and what
/// the person drops into Files would be published. `Documents/` is not
/// excluded from backups: the copies are the person's files
/// (docs/plans/ios.md, section 13, decision 6).
///
/// A pass runs at start, at every change of `Incoming` (amuled moves a
/// finished file there) and when the app comes back to the foreground, on
/// [copies]. The questions run on [questions]: a copy of gigabytes that is a
/// full copy, not a clone, takes a while, and Dart waits 3 s for its first
/// reads.
final class AmuleExporter {
    private let copies = DispatchQueue(label: "amule.engine.exports")
    private let questions = DispatchQueue(label: "amule.engine.exports.questions")
    private let exporter: FileExporter
    private var passRunning = false
    private var passAgain = false
    private var watcher: DispatchSourceFileSystemObject?

    init(engineDir: URL) {
        exporter = FileExporter(
            engineDir: engineDir,
            documents: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0],
            prepareLedgerFolder: { _ = try AmuleEngineRunner.ensureEngineDir() },
            log: { engineLog.notice("Copies: \($0, privacy: .public)") })
    }

    // --- Passes -------------------------------------------------------------------------

    func start() {
        copies.async {
            self.prepareDocuments()
            self.watchIncoming()
            self.passNow()
        }
        NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification, object: nil, queue: nil
        ) { [weak self] _ in self?.copies.async { self?.passNow() } }
    }

    // The same data protection as the engine's folder, set rather than
    // assumed: a copy written while the phone is locked must not fail because
    // a later capability made the default stricter (see `ensureEngineDir`).
    private func prepareDocuments() {
        let documents = exporter.documents
        do {
            try FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
            try FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                ofItemAtPath: documents.path)
        } catch {
            engineLog.error("Copies: Documents not ready: \(error.localizedDescription)")
        }
    }

    // `Incoming` is the engine's: created here only through the runner's
    // folder rule, so it never exists without the backup exclusion.
    private func watchIncoming() {
        guard watcher == nil else { return }
        do {
            _ = try AmuleEngineRunner.ensureEngineDir()
            try FileManager.default.createDirectory(at: exporter.incoming, withIntermediateDirectories: true)
        } catch {
            engineLog.error("Copies: Incoming not ready: \(error.localizedDescription)")
            return
        }
        let fd = open(exporter.incoming.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: copies)
        source.setEventHandler { [weak self] in self?.passNow() }
        source.setCancelHandler { close(fd) }
        source.resume()
        watcher = source
    }

    // On [copies]. One at a time: a change during a pass runs one more after it.
    private func passNow() {
        if passRunning {
            passAgain = true
            return
        }
        passRunning = true
        repeat {
            passAgain = false
            exporter.pass()
        } while passAgain
        passRunning = false
    }

    // --- Pigeon's questions: none waits for a copy --------------------------------------

    /// The ledger is there but unreadable: the copies are halted.
    func copiesHalted(_ completion: @escaping (Bool) -> Void) {
        questions.async {
            let halted = self.exporter.ledger() == nil
            DispatchQueue.main.async { completion(halted) }
        }
    }

    /// The file to open: the copy the ledger recorded, if it is there with its
    /// size; without one (deleted in Files, not made yet, copies halted) the
    /// engine's own, as on the desktop.
    func fileToOpen(name: String, sizeBytes: Int64, _ completion: @escaping (URL?) -> Void) {
        questions.async {
            let url =
                self.exporter.copyURL(name: name, sizeBytes: sizeBytes)
                ?? self.exporter.originalURL(name: name, sizeBytes: sizeBytes)
            DispatchQueue.main.async { completion(url) }
        }
    }

    /// The copy in `Documents/`, if the ledger has one and it is there.
    func copyPresent(name: String, sizeBytes: Int64, _ completion: @escaping (Bool) -> Void) {
        questions.async {
            let present = self.exporter.copyURL(name: name, sizeBytes: sizeBytes) != nil
            DispatchQueue.main.async { completion(present) }
        }
    }

    /// Before the original is deleted: confirmed only with this original's
    /// copy there with its size; `noCopy` otherwise, and the app says that
    /// removing deletes the file. The folder is `Incoming`'s path as written
    /// into `amule.conf` (`/var/mobile/…` on a device, not resolved to
    /// `/private/var/…`), which is the string amuled reports back for its
    /// files (its log, 2026-12-06): the engine's description of the file must
    /// match it.
    func confirm(name: String, sizeBytes: Int64, _ completion: @escaping (NativeExportCheck) -> Void) {
        questions.async {
            let confirmed = self.exporter.confirmed(name: name, sizeBytes: sizeBytes)
            let check = NativeExportCheck(
                status: confirmed ? .confirmed : .noCopy, directory: self.exporter.incoming.path)
            DispatchQueue.main.async { completion(check) }
        }
    }

    /// Files, opened on the app's folder: `shareddocuments://` and the
    /// folder's path, the scheme the Files app answers to.
    var documentsInFiles: URL? { URL(string: "shareddocuments://" + exporter.documents.path) }
}
