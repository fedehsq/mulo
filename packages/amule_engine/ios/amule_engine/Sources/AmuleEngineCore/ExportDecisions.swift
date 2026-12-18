import Foundation

/*
 * The copies of the finished files on iOS (docs/plans/ios.md, sections 5 and
 * 18): from the engine's private `Incoming` into the app's `Documents/`,
 * which the Files app shows under the app's name. The desktop exporter's
 * rules (CLAUDE.md, *Platforms*; `desktop_exports.dart`), ported: a ledger in
 * the engine's folder, once per file, a free name and never a file of the
 * person's, the ledger written before the name is reserved and settled at the
 * next start, our leftovers only deleted. What differs: `Documents/` is the
 * one folder (nothing to choose, so the ledger keeps the copy's name, not its
 * folder — the container's absolute path changes at every install), and the
 * files to copy are the ones in `Incoming`, as on Android, since the native
 * side does not read the engine's list for this.
 */

/// The ledger of the copies made, in the engine's folder: the desktop's name
/// and format (JSON, because a name from the network can hold a newline).
public let exportLedgerName = ".exported_to_downloads.json"

/// The prefix of the hidden name a copy is written under before it gets its
/// own: `.amule-copy-<hex>`. Files does not show it.
public let copyPartialPrefix = ".amule-copy-"

/// A copy made: the engine's file it came from (name, size, modification
/// time) and the copy's name in `Documents/`.
public struct ExportEntry: Equatable, Sendable {
    public var name: String
    public var sizeBytes: Int64
    public var modifiedMs: Int64
    public var copyName: String
    /// From before the copy's name is reserved until the copy has it: the
    /// next start settles it (`settleExportEntry`).
    public var pending: Bool

    public init(name: String, sizeBytes: Int64, modifiedMs: Int64, copyName: String, pending: Bool = false) {
        self.name = name
        self.sizeBytes = sizeBytes
        self.modifiedMs = modifiedMs
        self.copyName = copyName
        self.pending = pending
    }

    /// Name, size and modification time, like Android's and the desktop's:
    /// the same file removed and downloaded again is a new file.
    public var signature: String { exportSignature(name: name, sizeBytes: sizeBytes, modifiedMs: modifiedMs) }
}

public func exportSignature(name: String, sizeBytes: Int64, modifiedMs: Int64) -> String {
    "\(name):\(sizeBytes):\(modifiedMs)"
}

/// The copies written in [text]; nil if the text is not a ledger. Whoever
/// gets nil copies nothing: a lost ledger would copy every file again as
/// `name (1)`. An entry whose names are not plain names is dropped: joined
/// to a folder, it would reach outside it (the file is in the engine's
/// folder, but a name in it must not be trusted more than one from Dart).
public func parseExportLedger(_ text: String) -> [ExportEntry]? {
    guard let data = text.data(using: .utf8),
        let items = (try? JSONSerialization.jsonObject(with: data)) as? [Any]
    else { return nil }
    return items.compactMap { item in
        guard let fields = item as? [String: Any],
            let name = fields["name"] as? String,
            let size = (fields["size"] as? NSNumber)?.int64Value,
            let modified = (fields["modified"] as? NSNumber)?.int64Value,
            let copy = fields["copy"] as? String,
            isPlainFileName(name), isPlainFileName(copy)
        else { return nil }
        return ExportEntry(
            name: name, sizeBytes: size, modifiedMs: modified, copyName: copy,
            pending: (fields["pending"] as? Bool) == true)
    }
}

public func formatExportLedger(_ entries: [ExportEntry]) -> String {
    let items: [[String: Any]] = entries.map { entry in
        var fields: [String: Any] = [
            "name": entry.name, "size": entry.sizeBytes, "modified": entry.modifiedMs, "copy": entry.copyName,
        ]
        if entry.pending { fields["pending"] = true }
        return fields
    }
    let data = (try? JSONSerialization.data(withJSONObject: items, options: [.sortedKeys])) ?? Data("[]".utf8)
    return String(decoding: data, as: UTF8.self)
}

/// The name a copy of [name] gets among the names already in the folder
/// ([taken]): `film (1).mp4`, then `film (2).mp4` — never over a file of the
/// person's. Case does not count, and leading dots are dropped: Files would
/// hide the copy.
public func exportName(_ name: String, taken: [String]) -> String {
    let shown = String(name.drop(while: { $0 == "." }))
    let visible = shown.isEmpty ? "file" : shown
    let lowerTaken = Set(taken.map { $0.lowercased() })
    if !lowerTaken.contains(visible.lowercased()) { return visible }
    let dot = visible.lastIndex(of: ".").flatMap { $0 > visible.startIndex ? $0 : nil }
    let base = dot.map { String(visible[..<$0]) } ?? visible
    let ext = dot.map { String(visible[$0...]) } ?? ""
    var counter = 1
    while true {
        let candidate = "\(base) (\(counter))\(ext)"
        if !lowerTaken.contains(candidate.lowercased()) { return candidate }
        counter += 1
    }
}

/// A pending entry found at start: done if the copy is there under its name
/// with the file's size ([copySizeBytes], nil if absent), dropped otherwise
/// (the file is copied again). A settled entry is kept as it is.
public func settleExportEntry(_ entry: ExportEntry, copySizeBytes: Int64?) -> ExportEntry? {
    guard entry.pending else { return entry }
    guard copySizeBytes == entry.sizeBytes else { return nil }
    var settled = entry
    settled.pending = false
    return settled
}

/// The file under a pending entry's name is only the reserved, empty name:
/// whoever drops the entry deletes it too, or an empty file with the film's
/// name would stay in Files for good.
public func isReservedPlaceholder(_ entry: ExportEntry, copySizeBytes: Int64?) -> Bool {
    entry.pending && copySizeBytes == 0 && entry.sizeBytes != 0
}

/// A leftover of ours in `Documents/`: a copy an exit left half-done. Only
/// our exact names: every other file there is the person's.
public func isCopyLeftover(_ fileName: String) -> Bool {
    guard fileName.hasPrefix(copyPartialPrefix) else { return false }
    let rest = fileName.dropFirst(copyPartialPrefix.count)
    return !rest.isEmpty && rest.allSatisfy { ("0"..."9").contains($0) || ("a"..."f").contains($0) }
}

/// A name that is only a name: joined to a folder, it stays in that folder.
/// The names come from Dart, which has them from the network.
public func isPlainFileName(_ name: String) -> Bool {
    !name.isEmpty && name != "." && name != ".." && !name.contains("/") && !name.contains("\0")
}

/// A file in `Incoming`, as the exporter finds it.
public struct IncomingFile: Equatable, Sendable {
    public var name: String
    public var sizeBytes: Int64
    public var modifiedMs: Int64

    public init(name: String, sizeBytes: Int64, modifiedMs: Int64) {
        self.name = name
        self.sizeBytes = sizeBytes
        self.modifiedMs = modifiedMs
    }

    public var signature: String { exportSignature(name: name, sizeBytes: sizeBytes, modifiedMs: modifiedMs) }
}

/// The finished files still to copy: those whose signature is not in the
/// ledger — settled or pending, since a pending one is settled first — and
/// not tried yet in this launch ([failed]: a failed copy waits for the next
/// start, rather than being redone at every change of the folder). Empty
/// files are left alone, as on Android: nothing to open.
public func filesToExport(_ incoming: [IncomingFile], ledger: [ExportEntry], failed: Set<String>) -> [IncomingFile] {
    let copied = Set(ledger.map(\.signature))
    return incoming.filter {
        $0.sizeBytes > 0 && isPlainFileName($0.name) && !copied.contains($0.signature) && !failed.contains($0.signature)
    }
}

/// The copy of a finished file according to [ledger], nil if it was not
/// copied. With [modifiedMs] (the original's, in `Incoming`) only the copy of
/// that file: another file with the same name and size, copied earlier, must
/// not make this one look copied when its original is about to be deleted.
/// With several copies, the last.
public func exportedCopy(_ ledger: [ExportEntry], name: String, sizeBytes: Int64, modifiedMs: Int64? = nil)
    -> ExportEntry?
{
    ledger.last {
        !$0.pending && $0.name == name && $0.sizeBytes == sizeBytes
            && (modifiedMs == nil || $0.modifiedMs == modifiedMs)
    }
}

/// Before the original is deleted: confirmed only with the ledger's copy of
/// it ([copy]) there with its size. Otherwise the person is told that removing
/// the file deletes it (the desktop's `noCopy`).
public func copyConfirmed(_ copy: ExportEntry?, copySizeBytes: Int64?) -> Bool {
    guard let copy else { return false }
    return copySizeBytes == copy.sizeBytes
}
