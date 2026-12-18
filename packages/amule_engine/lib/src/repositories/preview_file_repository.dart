import 'dart:io';
import 'dart:typed_data';

import 'package:amule_api/models.dart';

/// A download's file cannot be opened: removed, moved, or a name that is not
/// a file name.
class PreviewFileUnavailable implements Exception {
  const PreviewFileUnavailable(this.message);

  final String message;

  @override
  String toString() => 'PreviewFileUnavailable: $message';
}

/// Reads a download's bytes from disk, while it arrives or once it is finished.
///
/// amuleapi does not serve a partfile (`/shared/{hash}/content` answers `409
/// partfile_unsupported`), and the `.part` already has the data at its final
/// offset: it is read from here. The path is worked out every time from the
/// detail the engine just gave — it names the folder and the file — and never
/// from what the player asks: a file that finishes moves from Temp to the
/// destination folder, and a request must not be able to name a file.
class PreviewFileRepository {
  const PreviewFileRepository();

  /// The data file of [detail]: the `.part` while it arrives, the file under
  /// its own name once finished.
  File fileOf(DownloadDetail detail) {
    final name = detail.partFileName ?? detail.name;
    // A name, not a path: a slash or a `..` would lead out of the folder the
    // engine named.
    if (name.isEmpty ||
        name == '.' ||
        name == '..' ||
        name.contains('/') ||
        name.contains(r'\')) {
      throw PreviewFileUnavailable('invalid file name: $name');
    }
    return File('${detail.directory}${Platform.pathSeparator}$name');
  }

  /// Opens the file of [detail] for one request. Whoever opens it closes it.
  Future<PreviewFileReader> open(DownloadDetail detail) async {
    try {
      return PreviewFileReader._(await fileOf(detail).open());
    } on FileSystemException catch (error) {
      throw PreviewFileUnavailable(error.toString());
    }
  }
}

/// An open file, read in ranges.
class PreviewFileReader {
  PreviewFileReader._(this._file);

  final RandomAccessFile _file;

  /// [length] bytes from [start]. Fewer if the file ends first.
  Future<Uint8List> read(int start, int length) async {
    try {
      await _file.setPosition(start);
      return await _file.read(length);
    } on FileSystemException catch (error) {
      throw PreviewFileUnavailable(error.toString());
    }
  }

  Future<void> close() => _file.close();
}
