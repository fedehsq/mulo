import Darwin
import Foundation
import Testing

@testable import AmuleEngineCore

/// `FileExporter` on a temporary folder: the engine's `Incoming`, the
/// person's folder, and file system calls that fail where a test says so.
@Suite struct FileExporterTests {
    private let root: URL
    private let engineDir: URL
    private let documents: URL

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(
            "file-exporter-\(UUID().uuidString)", isDirectory: true)
        engineDir = root.appendingPathComponent("amule", isDirectory: true)
        documents = root.appendingPathComponent("Documents", isDirectory: true)
        for folder in [engineDir.appendingPathComponent("Incoming"), documents] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
    }

    private func finished(_ name: String, _ text: String = "film") throws {
        try Data(text.utf8).write(to: engineDir.appendingPathComponent("Incoming").appendingPathComponent(name))
    }

    private func documentNames() -> Set<String> {
        Set((try? FileManager.default.contentsOfDirectory(atPath: documents.path)) ?? [])
    }

    private func savedLedger() -> [ExportEntry]? {
        (try? String(contentsOf: engineDir.appendingPathComponent(exportLedgerName), encoding: .utf8))
            .flatMap(parseExportLedger)
    }

    private func exporter(_ ops: ExportFileOps = .system, log: @escaping (String) -> Void = { _ in }) -> FileExporter {
        FileExporter(engineDir: engineDir, documents: documents, ops: ops, log: log)
    }

    @Test func aFinishedFileIsCopiedOnceBesideThePersonsOwn() throws {
        try finished("film.mkv")
        try Data("mine".utf8).write(to: documents.appendingPathComponent("FILM.mkv"))
        var lines: [String] = []
        let subject = exporter(log: { lines.append($0) })

        subject.pass()

        #expect(documentNames() == ["FILM.mkv", "film (1).mkv"])
        #expect(try String(contentsOf: documents.appendingPathComponent("FILM.mkv"), encoding: .utf8) == "mine")
        #expect(savedLedger()?.map(\.copyName) == ["film (1).mkv"])
        #expect(savedLedger()?.contains(where: \.pending) == false)
        #expect(subject.confirmed(name: "film.mkv", sizeBytes: 4))
        // Which path the copy took is said, once per file.
        #expect(lines.filter { $0.hasPrefix("Finished file copied as") }.count == 1)

        // Deleted by the person: not made again, and no longer confirmed.
        try FileManager.default.removeItem(at: documents.appendingPathComponent("film (1).mkv"))
        subject.pass()
        exporter().pass()
        #expect(documentNames() == ["FILM.mkv"])
        #expect(!subject.confirmed(name: "film.mkv", sizeBytes: 4))
    }

    // Without a clone the copy is a full one, and the log says so.
    @Test func aCloneThatFailsIsAFullCopy() throws {
        try finished("a.mp3")
        var ops = ExportFileOps.system
        ops.clone = { _, _ in false }
        var lines: [String] = []
        exporter(ops, log: { lines.append($0) }).pass()

        #expect(documentNames() == ["a.mp3"])
        #expect(lines.contains { $0.hasPrefix("Finished file copied as a full copy") })
    }

    // The person drops a file with the copy's name between the listing and
    // the reservation: the copy moves on to the next name, and the ledger
    // keeps no entry for the name that was taken.
    @Test func aNameTakenAtTheReservationMovesOn() throws {
        try finished("film.mkv")
        let documents = documents
        var ops = ExportFileOps.system
        ops.createExclusive = { path in
            if path.hasSuffix("/film.mkv") {
                FileManager.default.createFile(
                    atPath: documents.appendingPathComponent("film.mkv").path, contents: Data("person".utf8))
            }
            return ExportFileOps.system.createExclusive(path)
        }
        exporter(ops).pass()

        #expect(documentNames() == ["film.mkv", "film (1).mkv"])
        #expect(try String(contentsOf: documents.appendingPathComponent("film.mkv"), encoding: .utf8) == "person")
        #expect(savedLedger()?.map(\.copyName) == ["film (1).mkv"])
    }

    // The copy cannot take its name: no reserved name, no hidden copy and no
    // entry stay behind, and the file waits for the next start.
    @Test func aRenameThatFailsLeavesNothing() throws {
        try finished("film.mkv")
        let renames = Counter()
        var ops = ExportFileOps.system
        ops.rename = { _, _ in
            renames.add()
            return false
        }
        let subject = exporter(ops)
        subject.pass()

        #expect(renames.value == 1)
        #expect(documentNames().isEmpty)
        #expect(savedLedger() == [])
        // Not retried at every change of the folder.
        subject.pass()
        #expect(renames.value == 1)
        // The next start tries again.
        exporter().pass()
        #expect(documentNames() == ["film.mkv"])
    }

    @Test func onlyOurLeftoversAreDeleted() throws {
        for name in [".amule-copy-0af3", ".amule-copy-XYZ", "notes.txt"] {
            FileManager.default.createFile(atPath: documents.appendingPathComponent(name).path, contents: Data())
        }
        exporter().pass()

        #expect(documentNames() == [".amule-copy-XYZ", "notes.txt"])
    }

    // An exit between the reservation and the rename: the empty name goes,
    // the entry with it, and the file is copied again under its name.
    @Test func aPendingEntryWithoutItsCopyIsDroppedAtStart() throws {
        try finished("film.mkv")
        let modified = try #require(FileExporter.modifiedMsOf(engineDir.appendingPathComponent("Incoming/film.mkv")))
        try formatExportLedger([
            ExportEntry(name: "film.mkv", sizeBytes: 4, modifiedMs: modified, copyName: "film.mkv", pending: true)
        ]).write(to: engineDir.appendingPathComponent(exportLedgerName), atomically: true, encoding: .utf8)
        FileManager.default.createFile(atPath: documents.appendingPathComponent("film.mkv").path, contents: Data())

        exporter().pass()

        #expect(documentNames() == ["film.mkv"])
        #expect(FileExporter.sizeOf(documents.appendingPathComponent("film.mkv")) == 4)
        #expect(savedLedger()?.count == 1)
        #expect(savedLedger()?.contains(where: \.pending) == false)
    }

    @Test func anUnreadableLedgerHaltsTheCopies() throws {
        try finished("film.mkv")
        try "not json".write(to: engineDir.appendingPathComponent(exportLedgerName), atomically: true, encoding: .utf8)
        let subject = exporter()
        subject.pass()

        #expect(subject.ledger() == nil)
        #expect(documentNames().isEmpty)
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    func add() { lock.withLock { count += 1 } }
}
