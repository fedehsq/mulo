import Darwin
import Foundation

/// The file system calls the copy depends on, injectable so that `swift test`
/// can make each one fail on a temporary folder.
public struct ExportFileOps: Sendable {
    /// An APFS clone of the first path at the second: no extra space.
    public var clone: @Sendable (String, String) -> Bool
    /// Creates the file only if no file has the name: 0, or the `errno`.
    public var createExclusive: @Sendable (String) -> Int32
    /// Moves the first path over the second, replacing it.
    public var rename: @Sendable (String, String) -> Bool

    public init(
        clone: @escaping @Sendable (String, String) -> Bool,
        createExclusive: @escaping @Sendable (String) -> Int32,
        rename: @escaping @Sendable (String, String) -> Bool
    ) {
        self.clone = clone
        self.createExclusive = createExclusive
        self.rename = rename
    }

    public static let system = ExportFileOps(
        clone: { clonefile($0, $1, 0) == 0 },
        createExclusive: { path in
            let fd = open(path, O_CREAT | O_EXCL | O_WRONLY, 0o644)
            if fd < 0 { return errno }
            close(fd)
            return 0
        },
        rename: { Darwin.rename($0, $1) == 0 })
}

/// The copies of the finished files, from the engine's `Incoming` into the
/// folder the person sees (on iOS the app's `Documents/`): the file work of
/// `ExportDecisions.swift`'s rules, with no UIKit, so that it runs in
/// `swift test` on a temporary folder.
///
/// [pass] runs on one queue at a time (the caller's). The questions —
/// [ledger], [copyURL], [confirmed] — come from any thread, read a snapshot
/// of the ledger behind a lock, and never wait for a copy: the snapshot is
/// replaced only after each save.
public final class FileExporter: @unchecked Sendable {
    public let incoming: URL
    public let documents: URL
    public let ledgerFile: URL
    private let ops: ExportFileOps
    private let prepareLedgerFolder: () throws -> Void
    private let log: (String) -> Void

    private let lock = NSLock()
    // Behind [lock]. Outer nil: not read yet; inner nil: unreadable.
    private var snapshot: [ExportEntry]??

    // Touched by [pass] only.
    private var pendingSettled = false
    private var leftoversCleaned = false
    private var failed: Set<String> = []

    /// - Parameters:
    ///   - prepareLedgerFolder: called before every save, so the ledger never
    ///     lands in a folder without its attributes (the engine's backup
    ///     exclusion).
    ///   - log: one line per copy, and per failure; no file names.
    public init(
        engineDir: URL, documents: URL, ops: ExportFileOps = .system,
        prepareLedgerFolder: @escaping () throws -> Void = {}, log: @escaping (String) -> Void = { _ in }
    ) {
        incoming = engineDir.appendingPathComponent("Incoming", isDirectory: true)
        ledgerFile = engineDir.appendingPathComponent(exportLedgerName)
        self.documents = documents
        self.ops = ops
        self.prepareLedgerFolder = prepareLedgerFolder
        self.log = log
    }

    // --- Questions --------------------------------------------------------------------

    /// The copies made; nil if the ledger is there but unreadable, and then
    /// no copy is made (`parseExportLedger`). Read from disk once.
    public func ledger() -> [ExportEntry]? {
        lock.lock()
        defer { lock.unlock() }
        if let snapshot { return snapshot }
        let read: [ExportEntry]?
        if let data = FileManager.default.contents(atPath: ledgerFile.path) {
            read = parseExportLedger(String(decoding: data, as: UTF8.self))
            if read == nil { log("Copies ledger unreadable: no copies for now") }
        } else {
            read = []
        }
        snapshot = .some(read)
        return read
    }

    /// The copy the ledger recorded for the file, if it is there with its size.
    public func copyURL(name: String, sizeBytes: Int64) -> URL? {
        guard isPlainFileName(name), let ledger = ledger(),
            let copy = exportedCopy(ledger, name: name, sizeBytes: sizeBytes)
        else { return nil }
        let url = documents.appendingPathComponent(copy.copyName)
        return Self.sizeOf(url) == sizeBytes ? url : nil
    }

    /// The engine's own file, if it is there with its size.
    public func originalURL(name: String, sizeBytes: Int64) -> URL? {
        guard isPlainFileName(name) else { return nil }
        let url = incoming.appendingPathComponent(name)
        return Self.sizeOf(url) == sizeBytes ? url : nil
    }

    /// Before the original is deleted: true only with this original's copy
    /// (by its signature, modification time included) there with its size.
    public func confirmed(name: String, sizeBytes: Int64) -> Bool {
        guard let original = originalURL(name: name, sizeBytes: sizeBytes),
            let modifiedMs = Self.modifiedMsOf(original), let ledger = ledger()
        else { return false }
        let copy = exportedCopy(ledger, name: name, sizeBytes: sizeBytes, modifiedMs: modifiedMs)
        return copyConfirmed(
            copy, copySizeBytes: copy.flatMap { Self.sizeOf(documents.appendingPathComponent($0.copyName)) })
    }

    // --- The pass ---------------------------------------------------------------------

    /// Copies the finished files not copied yet. One caller at a time.
    public func pass() {
        guard var ledger = ledger() else { return }
        cleanLeftovers()
        if !pendingSettled {
            pendingSettled = true
            ledger = settlePending(ledger)
        }
        for file in filesToExport(incomingFiles(), ledger: ledger, failed: failed)
        where !copy(file, into: &ledger) {
            // Retried at the next start, not at every change of the folder.
            failed.insert(file.signature)
        }
    }

    private func incomingFiles() -> [IncomingFile] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: incoming.path)) ?? []
        return names.compactMap { name in
            let url = incoming.appendingPathComponent(name)
            guard let size = Self.sizeOf(url), let modified = Self.modifiedMsOf(url) else { return nil }
            return IncomingFile(name: name, sizeBytes: size, modifiedMs: modified)
        }
    }

    // Once per launch, before the first copy: the hidden copies an exit left
    // half-done. Only our names.
    private func cleanLeftovers() {
        guard !leftoversCleaned else { return }
        leftoversCleaned = true
        for name in (try? FileManager.default.contentsOfDirectory(atPath: documents.path)) ?? []
        where isCopyLeftover(name) {
            try? FileManager.default.removeItem(at: documents.appendingPathComponent(name))
        }
    }

    // The pending entries of an exit halfway: kept with their copy, dropped
    // without (and the empty reserved name with them).
    private func settlePending(_ ledger: [ExportEntry]) -> [ExportEntry] {
        guard ledger.contains(where: \.pending) else { return ledger }
        var settled: [ExportEntry] = []
        for entry in ledger {
            let copyURL = documents.appendingPathComponent(entry.copyName)
            let size = entry.pending ? Self.sizeOf(copyURL) : nil
            if let kept = settleExportEntry(entry, copySizeBytes: size) {
                settled.append(kept)
            } else if isReservedPlaceholder(entry, copySizeBytes: size) {
                try? FileManager.default.removeItem(at: copyURL)
            }
        }
        if !save(settled) { log("Copies ledger not saved") }
        return settled
    }

    // The copy goes to a hidden name and gets its own only at the end: an exit
    // halfway through a full copy leaves no truncated file with the film's
    // name. Then the ledger is saved with the entry pending, the name is
    // reserved (created only if free), and the copy takes it. A ledger that
    // cannot be saved leaves no copy and no name behind.
    private func copy(_ file: IncomingFile, into ledger: inout [ExportEntry]) -> Bool {
        let files = FileManager.default
        let source = incoming.appendingPathComponent(file.name)
        let partial = documents.appendingPathComponent(
            copyPartialPrefix + String(UInt64.random(in: 1...UInt64.max), radix: 16))
        try? files.createDirectory(at: documents, withIntermediateDirectories: true)
        let kind: String
        if ops.clone(source.path, partial.path) {
            kind = "a clone"
        } else {
            do {
                try files.copyItem(at: source, to: partial)
                kind = "a full copy"
            } catch {
                // Not the error's text: it names the file.
                log("Copy of a finished file failed")
                try? files.removeItem(at: partial)
                return false
            }
        }
        guard Self.sizeOf(partial) == file.sizeBytes else {
            log("Copy of a finished file failed: wrong size")
            try? files.removeItem(at: partial)
            return false
        }
        var taken = (try? files.contentsOfDirectory(atPath: documents.path)) ?? []
        while true {
            let copyName = exportName(file.name, taken: taken)
            ledger.append(
                ExportEntry(
                    name: file.name, sizeBytes: file.sizeBytes, modifiedMs: file.modifiedMs, copyName: copyName,
                    pending: true))
            guard save(ledger) else {
                ledger.removeLast()
                try? files.removeItem(at: partial)
                log("Copies ledger not saved: no copy")
                return false
            }
            let target = documents.appendingPathComponent(copyName)
            let reserved = ops.createExclusive(target.path)
            if reserved != 0 {
                ledger.removeLast()
                // Without the entry, before anything else: the pending one
                // names a file that is the person's (EEXIST) or none.
                _ = save(ledger)
                if reserved == EEXIST {
                    taken.append(copyName)
                    continue
                }
                try? files.removeItem(at: partial)
                log("Copy name not reserved: errno \(reserved)")
                return false
            }
            guard ops.rename(partial.path, target.path) else {
                // First the reserved name, then the ledger: an exit in between
                // leaves a pending entry with no file, dropped at next start.
                try? files.removeItem(at: target)
                ledger.removeLast()
                _ = save(ledger)
                try? files.removeItem(at: partial)
                log("Copy not renamed to its name")
                return false
            }
            ledger[ledger.count - 1].pending = false
            // Not saved: the copy is there under its name, and the next start
            // settles the entry.
            _ = save(ledger)
            log("Finished file copied as \(kind) (\(file.sizeBytes) bytes)")
            return true
        }
    }

    // All or nothing: a half-written ledger would copy every file again. The
    // questions see the new ledger only once it is on disk.
    private func save(_ ledger: [ExportEntry]) -> Bool {
        do {
            try prepareLedgerFolder()
            try formatExportLedger(ledger).write(to: ledgerFile, atomically: true, encoding: .utf8)
        } catch {
            return false
        }
        lock.lock()
        snapshot = .some(ledger)
        lock.unlock()
        return true
    }

    static func sizeOf(_ url: URL) -> Int64? {
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
            values.isRegularFile == true, let size = values.fileSize
        else { return nil }
        return Int64(size)
    }

    static func modifiedMsOf(_ url: URL) -> Int64? {
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey]),
            values.isRegularFile == true, let date = values.contentModificationDate
        else { return nil }
        return Int64((date.timeIntervalSince1970 * 1000).rounded(.down))
    }
}
