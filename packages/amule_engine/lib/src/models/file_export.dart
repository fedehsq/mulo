/// How far the copy of a finished file into the public folder has got.
///
/// `notTracked` is where nobody copies anything (the desktop, or copies off):
/// it is not `pending`, which would promise a copy that will never come.
enum FileExportPhase { notTracked, pending, exported, failedNoSpace, failed }

/// How an attempt to open a file went.
enum OpenFileResult { opened, noApp, notAllowed, missing, recopying }

class FileExport {
  const FileExport({
    required this.fileName,
    required this.sizeBytes,
    required this.phase,
    required this.canOpen,
  });

  final String fileName;
  final int sizeBytes;
  final FileExportPhase phase;
  final bool canOpen;
}

/// Everything known about the copies.
///
/// A file is recognised by name and size: the exporter works on the folder
/// and does not know the engine's hashes.
class FileExports {
  FileExports({required this.tracked, List<FileExport> files = const []})
    : inPlace = false,
      _canOpenInPlace = null,
      _byIdentity = {
        for (final file in files) _key(file.fileName, file.sizeBytes): file,
      };

  /// No copies to follow: copies off.
  FileExports.notTracked() : this(tracked: false);

  /// The desktop: the copies have no phases to show, and the finished file is
  /// opened (or shown) from its copy, or where the engine put it if there is
  /// no copy. [canOpen] says, from the name, whether opening it with the
  /// system's default app is allowed: the rule is the gateway's, not the
  /// model's.
  FileExports.inPlace({required bool Function(String fileName) canOpen})
    : tracked = false,
      inPlace = true,
      _canOpenInPlace = canOpen,
      _byIdentity = const {};

  final bool tracked;

  /// True on the desktop: a finished file is opened and shown from where it
  /// is, the copy or the engine's original.
  final bool inPlace;
  final bool Function(String fileName)? _canOpenInPlace;
  final Map<String, FileExport> _byIdentity;

  static String _key(String name, int size) => '$size:$name';

  FileExport? of(String fileName, int sizeBytes) =>
      _byIdentity[_key(fileName, sizeBytes)];

  /// A finished file the exporter has not seen yet is waiting for its turn: it
  /// is not a failure.
  FileExportPhase phaseOf(String fileName, int sizeBytes) => !tracked
      ? FileExportPhase.notTracked
      : of(fileName, sizeBytes)?.phase ?? FileExportPhase.pending;

  bool canOpen(String fileName, int sizeBytes) =>
      _canOpenInPlace?.call(fileName) ??
      of(fileName, sizeBytes)?.canOpen ??
      false;
}
