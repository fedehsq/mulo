import Testing

@testable import AmuleEngineCore

@Suite struct ExportDecisionsTests {
    private let film = ExportEntry(name: "film.mkv", sizeBytes: 7, modifiedMs: 100, copyName: "film.mkv")

    @Test func theLedgerReadsBackWhatItWrote() {
        let entries = [
            film,
            ExportEntry(name: "a\nb.mp3", sizeBytes: 9, modifiedMs: 5, copyName: "a\nb (1).mp3", pending: true),
        ]
        #expect(parseExportLedger(formatExportLedger(entries)) == entries)
        #expect(parseExportLedger("[]") == [])
    }

    @Test func anEntryThatLeavesItsFolderIsDropped() {
        let text = formatExportLedger([
            film, ExportEntry(name: "x", sizeBytes: 1, modifiedMs: 1, copyName: "../amule.conf"),
            ExportEntry(name: "../y", sizeBytes: 1, modifiedMs: 1, copyName: "y"),
        ])
        #expect(parseExportLedger(text) == [film])
    }

    // A ledger that cannot be read halts the copies: read as empty, every
    // file would be copied again as `name (1)`.
    @Test func anUnreadableLedgerIsNotAnEmptyOne() {
        #expect(parseExportLedger("") == nil)
        #expect(parseExportLedger("{\"name\":1}") == nil)
        #expect(parseExportLedger("[{\"name\":") == nil)
    }

    @Test func aFreeNameNeverOverAFileOfThePersons() {
        #expect(exportName("film.mkv", taken: []) == "film.mkv")
        #expect(exportName("film.mkv", taken: ["Film.MKV"]) == "film (1).mkv")
        #expect(exportName("film.mkv", taken: ["film.mkv", "film (1).mkv"]) == "film (2).mkv")
        #expect(exportName("README", taken: ["readme"]) == "README (1)")
        // Hidden in Files otherwise.
        #expect(exportName(".profile", taken: []) == "profile")
        #expect(exportName("..", taken: []) == "file")
    }

    @Test func aPendingEntryIsKeptOnlyWithItsCopy() {
        var pending = film
        pending.pending = true
        #expect(settleExportEntry(pending, copySizeBytes: 7) == film)
        #expect(settleExportEntry(pending, copySizeBytes: nil) == nil)
        #expect(settleExportEntry(pending, copySizeBytes: 0) == nil)
        #expect(settleExportEntry(film, copySizeBytes: nil) == film)
        // The reserved, empty name goes with the entry; an empty file that is
        // the whole copy does not exist (empty files are not copied).
        #expect(isReservedPlaceholder(pending, copySizeBytes: 0))
        #expect(!isReservedPlaceholder(pending, copySizeBytes: 7))
        #expect(!isReservedPlaceholder(film, copySizeBytes: 0))
    }

    @Test func onlyOurLeftoversAreOurs() {
        #expect(isCopyLeftover(".amule-copy-0af3"))
        #expect(!isCopyLeftover(".amule-copy-"))
        #expect(!isCopyLeftover(".amule-copy-0AF3"))
        #expect(!isCopyLeftover(".amule-copy-x"))
        #expect(!isCopyLeftover("film.mkv"))
    }

    @Test func aNameStaysInItsFolder() {
        #expect(isPlainFileName("film.mkv"))
        #expect(!isPlainFileName("../amule.conf"))
        #expect(!isPlainFileName(".."))
        #expect(!isPlainFileName(""))
    }

    // Once per file: a copy the person deleted in Files is not made again,
    // and a failed one waits for the next start.
    @Test func eachFileIsCopiedOnce() {
        let incoming = [
            IncomingFile(name: "film.mkv", sizeBytes: 7, modifiedMs: 100),
            IncomingFile(name: "new.iso", sizeBytes: 9, modifiedMs: 1),
            IncomingFile(name: "broken.mp3", sizeBytes: 3, modifiedMs: 1),
            IncomingFile(name: "empty.txt", sizeBytes: 0, modifiedMs: 1),
        ]
        let todo = filesToExport(incoming, ledger: [film], failed: [incoming[2].signature])
        #expect(todo.map(\.name) == ["new.iso"])
        // The same name downloaded again is a new file.
        let again = [IncomingFile(name: "film.mkv", sizeBytes: 7, modifiedMs: 200)]
        #expect(filesToExport(again, ledger: [film], failed: []) == again)
    }

    @Test func theCopyOfThisOriginalConfirmsAndNoOther() {
        let older = ExportEntry(name: "film.mkv", sizeBytes: 7, modifiedMs: 50, copyName: "film (1).mkv")
        let ledger = [older, film]
        #expect(exportedCopy(ledger, name: "film.mkv", sizeBytes: 7) == film)
        #expect(exportedCopy(ledger, name: "film.mkv", sizeBytes: 7, modifiedMs: 50) == older)
        #expect(exportedCopy(ledger, name: "film.mkv", sizeBytes: 7, modifiedMs: 99) == nil)
        #expect(exportedCopy(ledger, name: "film.mkv", sizeBytes: 8) == nil)
        var pending = film
        pending.pending = true
        #expect(exportedCopy([pending], name: "film.mkv", sizeBytes: 7) == nil)

        #expect(copyConfirmed(film, copySizeBytes: 7))
        #expect(!copyConfirmed(film, copySizeBytes: nil))
        #expect(!copyConfirmed(film, copySizeBytes: 6))
        #expect(!copyConfirmed(nil, copySizeBytes: 7))
    }
}
