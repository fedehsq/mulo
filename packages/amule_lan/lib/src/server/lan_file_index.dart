import 'dart:io';

import 'lan_relay_server.dart';
import 'lan_server_protocol.dart';

/// The files the server lists and serves: only the finished originals in
/// `Incoming`, the non-empty regular files, under opaque ids — never a copy,
/// never a name or a path from the request (protocol §9.1).
class LanFileIndex {
  LanFileIndex(this._incomingDir);

  final String _incomingDir;
  Map<String, LanServedFile> _byId = const {};

  /// The last list, by id: what the playbacks are named from.
  Map<String, LanServedFile> get byId => _byId;

  /// The whole list, read again: it is also the index of the ids.
  List<LanServedFile> rebuild() {
    final files = <IncomingFile>[];
    final paths = <String, String>{};
    try {
      for (final entity in Directory(_incomingDir).listSync()) {
        if (entity is! File) continue;
        final stat = entity.statSync();
        if (stat.type != FileSystemEntityType.file || stat.size <= 0) continue;
        final name = entity.uri.pathSegments.last;
        files.add(
          IncomingFile(
            name: name,
            sizeBytes: stat.size,
            lastModifiedMs: stat.modified.millisecondsSinceEpoch,
          ),
        );
        paths[name] = entity.path;
      }
    } on FileSystemException {
      _byId = const {};
      return const [];
    }
    final served = [
      for (final entry in lanFileEntries(files))
        LanServedFile(entry: entry, path: paths[entry.source.name]!),
    ];
    _byId = {for (final file in served) file.entry.id: file};
    return served;
  }

  /// An id from the index, which is read again if the file is not there as
  /// it was listed.
  LanServedFile? fileOf(String id) {
    final cached = _byId[id];
    if (cached != null) {
      final stat = File(cached.path).statSync();
      if (stat.type == FileSystemEntityType.file &&
          stat.size == cached.entry.source.sizeBytes &&
          stat.modified.millisecondsSinceEpoch ==
              cached.entry.source.lastModifiedMs) {
        return cached;
      }
    }
    for (final file in rebuild()) {
      if (file.entry.id == id) return file;
    }
    return null;
  }
}
