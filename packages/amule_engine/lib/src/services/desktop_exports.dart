import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:amule_api/amule_api.dart';
import 'package:logger/logger.dart';

import 'desktop_daemon_service.dart';

/// The ledger of the copies made, in the engine's data folder: the same name
/// as Android's ledger, `.exported_to_downloads`, in JSON because a name that
/// comes from the network can contain a newline.
const String desktopExportLedgerName = '.exported_to_downloads.json';

/// A copy made: the engine's file it came from (name, size, modification
/// time, like Android's signature), the copy's name and the folder it is
/// in.
class DesktopExportEntry {
  const DesktopExportEntry({
    required this.name,
    required this.sizeBytes,
    required this.modifiedMs,
    required this.copyName,
    required this.folderPath,
    this.pending = false,
  });

  final String name;
  final int sizeBytes;
  final int modifiedMs;
  final String copyName;

  /// The copy's folder. The person can change it, and the copies made before
  /// stay where they are: opening one looks for it there, not in today's
  /// folder.
  final String folderPath;

  /// True from before the copy's name is reserved until the copy has that
  /// name. The ledger is written **before** reserving the name and publishing
  /// the copy: written after, a ledger that fails to save would make the next
  /// start redo a copy already made, as `name (1)`. An entry left pending (an
  /// exit in between, the second save failed) is checked by the first pass
  /// after the start: see [settleDesktopExportEntry].
  final bool pending;

  String get signature => desktopExportSignature(name, sizeBytes, modifiedMs);

  /// The same copy, no longer pending.
  DesktopExportEntry settled() => DesktopExportEntry(
    name: name,
    sizeBytes: sizeBytes,
    modifiedMs: modifiedMs,
    copyName: copyName,
    folderPath: folderPath,
  );

  Map<String, Object> toJson() => {
    'name': name,
    'size': sizeBytes,
    'modified': modifiedMs,
    'copy': copyName,
    'folder': folderPath,
    if (pending) 'pending': true,
  };
}

/// What makes an engine file «already copied»: name, size and modification
/// time, like `exportSignature` on Android. With the time, the same file
/// removed and downloaded again is copied again: it is a new file.
String desktopExportSignature(String name, int sizeBytes, int modifiedMs) =>
    '$name:$sizeBytes:$modifiedMs';

/// The copies written in [text]; null if the text is not a ledger. Whoever
/// gets null copies nothing: a lost ledger would copy every file again as
/// `name (1)`.
List<DesktopExportEntry>? parseDesktopExportLedger(String text) {
  try {
    final decoded = jsonDecode(text);
    if (decoded is! List) return null;
    return [
      for (final item in decoded)
        if (item case {
          'name': final String name,
          'size': final int size,
          'modified': final int modified,
          'copy': final String copy,
          'folder': final String folder,
        })
          DesktopExportEntry(
            name: name,
            sizeBytes: size,
            modifiedMs: modified,
            copyName: copy,
            folderPath: folder,
            pending: item['pending'] == true,
          ),
    ];
  } on FormatException {
    return null;
  }
}

String formatDesktopExportLedger(Iterable<DesktopExportEntry> entries) =>
    jsonEncode([for (final entry in entries) entry.toJson()]);

/// What remains of a pending entry ([DesktopExportEntry.pending]) found at
/// start: if the copy is there under its name, with the file's size
/// ([copySizeBytes], null if absent), it is done and not redone; if not, the
/// entry is dropped and the file is copied again. A copy that could not be
/// looked at ([copySizeBytes] never read: a folder that does not answer)
/// stays pending, and is looked at again at the next start: dropping it
/// would risk a duplicate.
DesktopExportEntry? settleDesktopExportEntry(
  DesktopExportEntry entry, {
  required bool looked,
  required int? copySizeBytes,
}) {
  if (!entry.pending || !looked) return entry;
  return copySizeBytes == entry.sizeBytes ? entry.settled() : null;
}

/// True if the file found under a pending entry's name is only the reserved,
/// empty name: the app closed between the reservation and the moment the
/// copy takes it. Whoever drops the entry deletes it too, or an empty file
/// with the film's name would stay in the person's folder for good. A file
/// empty in `Incoming` too ([DesktopExportEntry.sizeBytes] zero) is instead
/// the finished copy: [settleDesktopExportEntry] keeps it.
bool isDesktopReservedPlaceholder(
  DesktopExportEntry entry, {
  required int? copySizeBytes,
}) => entry.pending && copySizeBytes == 0 && entry.sizeBytes != 0;

/// The prefix of the hidden files copies are written to, before the copy
/// gets its name: `.amule-copy-<hash>`.
const String desktopCopyPartialPrefix = '.amule-copy-';

/// The file that proves a folder takes writes: written and deleted.
const String desktopWriteCheckName = '.amule-write-check';

/// True if [fileName] is a leftover of ours in the copies folder: a copy left
/// half-done (the app closed or crashed during the copy), or the write
/// probe. Only our exact names: every other file in the folder is the
/// person's.
bool isDesktopCopyLeftover(String fileName) =>
    fileName == desktopWriteCheckName ||
    RegExp(
      '^${RegExp.escape(desktopCopyPartialPrefix)}[0-9a-f]+\$',
    ).hasMatch(fileName);

/// How long a copies folder is waited for before it counts as unreachable: a
/// dead network share may never answer.
const Duration desktopFolderCheckTimeout = Duration(seconds: 5);

/// The name of the copy of [name] among the names already in the folder
/// ([taken]): `film (1).mp4`, then `film (2).mp4`, like `uniqueChildName` on
/// Android — never over a file of the person's. Case does not matter: it
/// does not on macOS and Windows disks, and `Film.mp4` next to `film.mp4`
/// would be the same file. Leading dots are dropped, like
/// `exportDisplayName` on Android: the person would not find a hidden
/// copy.
String desktopExportName(String name, Iterable<String> taken) {
  final shown = name.replaceFirst(RegExp(r'^\.+'), '');
  final visible = shown.isEmpty ? 'file' : shown;
  final lowerTaken = {for (final other in taken) other.toLowerCase()};
  if (!lowerTaken.contains(visible.toLowerCase())) return visible;
  final dot = visible.lastIndexOf('.');
  final base = dot > 0 ? visible.substring(0, dot) : visible;
  final extension = dot > 0 ? visible.substring(dot) : '';
  for (var counter = 1; ; counter++) {
    final candidate = '$base ($counter)$extension';
    if (!lowerTaken.contains(candidate.toLowerCase())) return candidate;
  }
}

/// The copy of a finished file ([name], [sizeBytes]) according to [ledger],
/// or null if it was not copied. With several copies (the same file removed
/// and downloaded again) the last one.
///
/// With [modifiedMs] (the modification time of the file in `Incoming`) only
/// the copy of that file, by signature: it is what whoever is about to delete
/// the original asks. Name and size alone are not enough: another file with
/// the same name and size, copied earlier, would make this one look copied,
/// and the X would delete the only copy without warning.
DesktopExportEntry? desktopExportedCopy(
  List<DesktopExportEntry> ledger,
  String name,
  int sizeBytes, {
  int? modifiedMs,
}) => ledger
    .where(
      (entry) =>
          entry.name == name &&
          entry.sizeBytes == sizeBytes &&
          (modifiedMs == null || entry.modifiedMs == modifiedMs),
    )
    .lastOrNull;

/// The copy of a finished file, before its original is deleted: confirmed if
/// the ledger has one ([copyPath]), it is there ([copyPresent]), and it is
/// not the original itself ([originalPath]) — an earlier amuled, adopted,
/// may already write into the copies folder. Otherwise `noCopy`: deleting the
/// original deletes the file.
ExportCheckStatus desktopCopyStatus({
  required String? copyPath,
  required String? originalPath,
  required bool copyPresent,
}) => copyPath != null && copyPresent && copyPath != originalPath
    ? ExportCheckStatus.confirmed
    : ExportCheckStatus.noCopy;

/// The file, in the engine's data folder, that remembers the copies folder
/// the person chose: its path, and nothing else. Without the file, the
/// default folder under Downloads.
const String desktopChosenExportDirFileName = '.export_folder';

/// True if [path], as written, can receive the copies: absolute, and outside
/// the engine's data folder [dataDirPath]. In there amuled shares `Incoming`
/// and downloads into `Temp`: a copy in `Incoming` would be published on eD2k
/// and Kad, the very risk the copies exist to avoid. Case does not matter, as
/// on macOS and Windows disks: on Linux it refuses a little more, never a
/// little less.
///
/// `/System/Volumes/Data/Users/...` and `/Users/...` are the same folder on
/// macOS (a firmlink, which resolving links does not remove): the prefix is
/// stripped before comparing, or the data folder written the other way would
/// pass.
bool desktopExportDirAllowed({
  required String path,
  required String dataDirPath,
  required String separator,
}) {
  final absolute = separator == '/'
      ? path.startsWith('/')
      : RegExp(r'^([A-Za-z]:\\|\\\\)').hasMatch(path);
  if (!absolute) return false;
  String normalized(String value) {
    var trimmed = value;
    while (trimmed.length > 1 && trimmed.endsWith(separator)) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    trimmed = trimmed.toLowerCase();
    const firmlinked = '/system/volumes/data';
    if (separator == '/' &&
        trimmed.startsWith(firmlinked) &&
        (trimmed.length == firmlinked.length ||
            trimmed[firmlinked.length] == '/')) {
      trimmed = trimmed.substring(firmlinked.length);
      if (trimmed.isEmpty) trimmed = '/';
    }
    return trimmed;
  }

  final folder = normalized(path);
  final data = normalized(dataDirPath);
  return folder != data && !folder.startsWith('$data$separator');
}

/// True if the chosen folder [path] can receive the copies: allowed
/// ([desktopExportDirAllowed]) after resolving links too, already existing
/// and, with [probe], writable ([desktopExportDirWritable]).
///
/// Never created: a folder on an unplugged external disk, recreated, would
/// end up on the Mac's own disk under `/Volumes`, and the copies where nobody
/// looks for them. Whoever gets false uses the default folder, and says so.
///
/// Asynchronous and with a time limit ([timeout]): a dead network share does
/// not answer, and a folder that does not answer counts as unreachable. At
/// start without [probe]: writing into Documents or the Desktop can make
/// macOS ask for permission, and this is not the moment; the copier probes,
/// before its first copy (see [DesktopExporter]).
Future<bool> desktopChosenExportDirUsable(
  String path, {
  required String dataDirPath,
  required bool probe,
  String? separator,
  Duration timeout = desktopFolderCheckTimeout,
}) async {
  final sep = separator ?? Platform.pathSeparator;
  if (!desktopExportDirAllowed(
    path: path,
    dataDirPath: dataDirPath,
    separator: sep,
  )) {
    return false;
  }
  Future<bool> check() async {
    final dir = Directory(path);
    if (!await dir.exists()) return false;
    if (!desktopExportDirAllowed(
      path: await dir.resolveSymbolicLinks(),
      dataDirPath: await Directory(dataDirPath).resolveSymbolicLinks(),
      separator: sep,
    )) {
      return false;
    }
    return !probe || await desktopExportDirWritable(path, separator: sep);
  }

  try {
    return await check().timeout(timeout);
  } on TimeoutException {
    return false;
  } on FileSystemException {
    return false;
  }
}

/// True if [path] takes writes: only writing tells, because the permissions
/// read say nothing of a read-only disk, nor of an access macOS has not
/// granted. An empty file, deleted at once.
Future<bool> desktopExportDirWritable(
  String path, {
  String? separator,
  Duration timeout = desktopFolderCheckTimeout,
}) async {
  final sep = separator ?? Platform.pathSeparator;
  final check = File('$path$sep$desktopWriteCheckName');
  try {
    await () async {
      await check.writeAsString('', mode: FileMode.writeOnly, flush: true);
      await check.delete();
    }().timeout(timeout);
    return true;
  } on TimeoutException {
    return false;
  } on FileSystemException {
    return false;
  }
}

/// The folder the person chose, as [writeDesktopChosenExportDir] remembered
/// it; null without a choice. An unreadable file counts as no choice: the
/// copies go back to the default folder, which the settings row shows.
String? readDesktopChosenExportDir(String dataDirPath, {String? separator}) {
  final sep = separator ?? Platform.pathSeparator;
  try {
    final file = File('$dataDirPath$sep$desktopChosenExportDirFileName');
    if (!file.existsSync()) return null;
    final path = file.readAsStringSync();
    return path.isEmpty ? null : path;
  } on FileSystemException {
    return null;
  }
}

/// Remembers [path] as the copies folder, or with null forgets it. All or
/// nothing, like the ledger: a half-written file would be a folder that does
/// not exist.
void writeDesktopChosenExportDir(
  String dataDirPath,
  String? path, {
  String? separator,
}) {
  final sep = separator ?? Platform.pathSeparator;
  final file = File('$dataDirPath$sep$desktopChosenExportDirFileName');
  if (path == null) {
    if (file.existsSync()) file.deleteSync();
    return;
  }
  final partial = File('${file.path}.part')
    ..writeAsStringSync(path, flush: true);
  partial.renameSync(file.path);
}

/// Where the copies go: the chosen folder [chosenDirPath], if it can be used
/// ([desktopChosenExportDirUsable], with [probe]); otherwise the default one
/// [defaultDirPath], created if missing. Null if neither: the files stay in
/// `Incoming`, and the settings row says so. The folders in [unwritable] are
/// those the copier failed to write into in this session: they are not
/// offered again.
///
/// Never on the UI thread nor without a time limit: see
/// [desktopChosenExportDirUsable].
Future<String?> resolveDesktopExportDir({
  required String? chosenDirPath,
  required String? defaultDirPath,
  required String dataDirPath,
  required bool probe,
  Set<String> unwritable = const {},
  Logger? logger,
}) async {
  if (chosenDirPath != null) {
    if (!unwritable.contains(chosenDirPath) &&
        await desktopChosenExportDirUsable(
          chosenDirPath,
          dataDirPath: dataDirPath,
          probe: probe,
        )) {
      return chosenDirPath;
    }
    logger?.w(
      'Chosen folder $chosenDirPath not usable: the copies go to the '
      'default folder',
    );
  }
  if (defaultDirPath == null || unwritable.contains(defaultDirPath)) {
    return null;
  }
  try {
    await Directory(
      defaultDirPath,
    ).create(recursive: true).timeout(desktopFolderCheckTimeout);
    return defaultDirPath;
  } on Exception catch (error) {
    // On macOS the person can deny the app access to the Downloads folder
    // (FileSystemException), or the folder does not answer
    // (TimeoutException). An engine that does not start would be worse; the
    // next start tries again.
    logger?.w(
      'Copies folder $defaultDirPath not created: the files stay in '
      'Incoming',
      error: error,
    );
    return null;
  }
}

/// Creates, empty and only if it does not exist yet, the file with the first
/// free name for the copy of [name] in the folder [folderPath], among the
/// names [taken] read just before: the copy takes it by being renamed over
/// it. If meanwhile the person put a file with that name there, it moves on
/// to the next name: the exclusive creation is what guarantees never writing
/// over a file of theirs, the list read before is not.
///
/// [reserve] is awaited before each creation, with the name about to be
/// created: the copier saves the ledger with the pending entry there. Before
/// and not after: an exit between the creation and the ledger would leave an
/// empty file with the film's name that no ledger remembers, and that nobody
/// could delete any more knowing it is ours. If [reserve] fails nothing is
/// created.
Future<File> createDesktopExportFile({
  required String folderPath,
  required String name,
  required Iterable<String> taken,
  required String separator,
  Future<void> Function(String fileName)? reserve,
}) async {
  final names = [...taken];
  while (true) {
    final candidate = desktopExportName(name, names);
    final file = File('$folderPath$separator$candidate');
    await reserve?.call(candidate);
    try {
      await file.create(exclusive: true);
      return file;
    } on FileSystemException {
      // Another error (permissions, disk full) is not a name taken.
      if (await FileSystemEntity.type(file.path, followLinks: false) ==
          FileSystemEntityType.notFound) {
        rethrow;
      }
      names.add(candidate);
    }
  }
}

/// How a finished file is copied: see `copyDesktopFile`. True if the copy is
/// there. When [abandon] completes (the app quits) the copy in progress is
/// interrupted, and it returns false.
typedef DesktopCopyFile =
    Future<bool> Function(
      String sourcePath,
      String targetPath, {
      Future<void>? abandon,
    });

/// Copies the desktop engine's finished files from its private `Incoming` to
/// the person's folder: Android's model, where amuled writes into a folder of
/// its own and the copies go to `Download`.
///
/// Once per file, like Android's ledger: a file already in the ledger is not
/// copied again, even if the copy is gone. On Android a deleted copy is made
/// again (at most once an hour), because there the X is the way to free
/// space; on the desktop whoever deletes their copy in the Finder does it on
/// purpose, and seeing it come back would be worse — the original stays in
/// `Incoming` anyway, and opening the file opens that.
///
/// The files to copy are those the engine says are finished (name and size
/// from its list), looked up in its `Incoming`: at every read of the list,
/// so also at the first after the start, which copies what finished while
/// the app was closed. A file not (yet) in `Incoming` is looked at again at
/// the next read. A failed copy is retried at the next start: at every read
/// it would redo a copy of GBs on a full disk. But first the folder is looked
/// at again: if it no longer takes writes (a disk unplugged mid-session)
/// [onExportDirUnwritable] is told, and the file is copied into the folder
/// that replaces it.
///
/// The person can change the copies folder ([exportDirPath]): it applies to
/// the copies to come, the ones already made stay where they are and the
/// ledger remembers where (see [DesktopExportEntry.folderPath]). A file
/// already copied is not copied again into the new folder. Before the first
/// copy into a folder our leftovers are deleted ([isDesktopCopyLeftover]) and
/// a write is tried: if it fails, [onExportDirUnwritable] is told and nothing
/// is copied.
class DesktopExporter {
  DesktopExporter({
    required this.dataDirPath,
    required this.incomingDirPath,
    required this.exportDirPath,
    required this.copyFile,
    required this.markDownloaded,
    this.onExportDirUnwritable,
    String? separator,
    Logger? logger,
  }) : separator = separator ?? Platform.pathSeparator,
       _logger = logger ?? silentLogger();

  final String dataDirPath;

  /// Where amuled writes the finished files. Changes if an amuled adopted at
  /// start writes elsewhere: see `DesktopFolders.withIncomingDirPath`.
  String incomingDirPath;

  /// Where the copies go from now on; null: no copies (the folder is missing
  /// or not verified yet, or amuled already writes there).
  String? exportDirPath;
  final String separator;

  final DesktopCopyFile copyFile;

  /// Marks a file as downloaded from the Internet, so that the system checks
  /// it before running it: see `quarantineDesktopFile`. False if it
  /// failed.
  final Future<bool> Function(String filePath) markDownloaded;

  /// This copies folder takes no writes: whoever chose it picks another.
  /// Awaited: the new folder arrives before the pass ends, and the next pass
  /// copies there.
  final Future<void> Function(String dirPath)? onExportDirUnwritable;
  final Logger _logger;

  // Read once, the first time it is needed; null if the file is there but
  // unreadable: then nothing is copied, see [parseDesktopExportLedger].
  List<DesktopExportEntry>? _ledger;
  bool _ledgerLoaded = false;
  bool _pendingSettled = false;

  // The files already looked at in this session: copied, already in the
  // ledger, or failed. Without it, every read of the list would redo a `stat`
  // for every finished file. A file that is not there is not marked: see
  // [_pass].
  final Set<String> _seen = {};

  // The copies folders already cleaned of leftovers and probed for writing,
  // in this session.
  final Set<String> _readyDirs = {};

  final Completer<void> _abandon = Completer();

  Future<void>? _running;
  List<DownloadItem>? _next;

  File get _ledgerFile =>
      File('$dataDirPath$separator$desktopExportLedgerName');

  /// True if the ledger is there but unreadable: the copies are halted, and
  /// whoever shows the folder must say so.
  bool get ledgerUnreadable => _loadLedger() == null;

  /// Copies the finished files of [downloads] not yet copied. One pass at a
  /// time: one arriving while another copies runs after it, with the most
  /// recent list.
  Future<void> exportFinished(List<DownloadItem> downloads) {
    _next = downloads;
    return _running ??= _drain();
  }

  /// The app is quitting: the copy in progress is interrupted (a `cp` left
  /// running would carry on by itself, with the app gone) and no others
  /// start. The next start deletes the hidden file left behind.
  void stop() {
    if (!_abandon.isCompleted) _abandon.complete();
  }

  /// Try writing into the copies folders again: when the app comes back, when
  /// a lost folder is checked again.
  void forgetFolderChecks() => _readyDirs.clear();

  /// The path of a finished file's copy, if the ledger has one; it does not
  /// say whether it is still there: whoever opens it checks. With [modifiedMs]
  /// only the copy of that file: see [desktopExportedCopy].
  String? copyPathOf(String fileName, int sizeBytes, {int? modifiedMs}) {
    final ledger = _loadLedger();
    if (ledger == null) return null;
    final copy = desktopExportedCopy(
      ledger,
      fileName,
      sizeBytes,
      modifiedMs: modifiedMs,
    );
    return copy == null
        ? null
        : desktopFinishedFilePath(
            folderPath: copy.folderPath,
            fileName: copy.copyName,
            separator: separator,
          );
  }

  Future<void> _drain() async {
    try {
      while (_next != null) {
        final batch = _next!;
        _next = null;
        await _pass(batch);
      }
    } finally {
      _running = null;
    }
  }

  List<DesktopExportEntry>? _loadLedger() {
    if (_ledgerLoaded) return _ledger;
    _ledgerLoaded = true;
    try {
      final file = _ledgerFile;
      _ledger = file.existsSync()
          ? parseDesktopExportLedger(file.readAsStringSync())
          : [];
    } on FileSystemException {
      _ledger = null;
    }
    if (_ledger == null) {
      _logger.w('Copies ledger unreadable: no copies for now');
    }
    return _ledger;
  }

  Future<void> _pass(List<DownloadItem> downloads) async {
    final ledger = _loadLedger();
    // Without a folder no file is marked as looked at: once one arrives,
    // they are copied.
    final exportDirPath = this.exportDirPath;
    if (ledger == null || exportDirPath == null || _abandon.isCompleted) {
      return;
    }
    await _settlePending(ledger);
    for (final item in downloads) {
      if (_abandon.isCompleted) return;
      if (!item.isCompleted) continue;
      final key = '${item.hash.toLowerCase()}:${item.sizeBytes}:${item.name}';
      if (_seen.contains(key)) continue;
      final sourcePath = desktopFinishedFilePath(
        folderPath: incomingDirPath,
        fileName: item.name,
        separator: separator,
      );
      if (sourcePath == null) {
        _seen.add(key);
        continue;
      }
      try {
        final stat = FileStat.statSync(sourcePath);
        // Not there (yet): an adopted amuled writing elsewhere, until its
        // folder is known. Marking it would skip it for the whole session.
        if (stat.type != FileSystemEntityType.file ||
            stat.size != item.sizeBytes) {
          continue;
        }
        final modifiedMs = stat.modified.millisecondsSinceEpoch;
        final signature = desktopExportSignature(
          item.name,
          item.sizeBytes,
          modifiedMs,
        );
        if (ledger.any((entry) => entry.signature == signature)) {
          _seen.add(key);
          continue;
        }
        if (!await _prepareFolder(exportDirPath)) {
          _logger.w('Copies folder $exportDirPath takes no writes');
          await onExportDirUnwritable?.call(exportDirPath);
          return;
        }
        // Before the copy: a failed one is retried at the next start.
        _seen.add(key);
        if (await _copy(sourcePath, item, modifiedMs, exportDirPath, ledger) ||
            _abandon.isCompleted) {
          continue;
        }
        // A failed copy in a folder already probed: the external disk
        // unplugged mid-session, the share gone. The folder is probed again;
        // if it works, the copy is retried at the next start (a full disk
        // would redo a copy of GBs at every read). If not, it says so: whoever
        // chose it picks another, the settings row shows it, and the file is
        // copied there. Without this, the copies stopped silently until the
        // restart, with the row still showing the chosen folder.
        _readyDirs.remove(exportDirPath);
        if (await _prepareFolder(exportDirPath)) continue;
        _seen.remove(key);
        _logger.w('Copies folder $exportDirPath takes no writes');
        await onExportDirUnwritable?.call(exportDirPath);
        return;
      } on FileSystemException catch (error) {
        _logger.w('Copy of a finished file failed', error: error);
      }
    }
  }

  // The pending entries of an exit halfway (see
  // [DesktopExportEntry.pending]), once per session, before copying.
  Future<void> _settlePending(List<DesktopExportEntry> ledger) async {
    if (_pendingSettled) return;
    _pendingSettled = true;
    var changed = false;
    for (final entry in [...ledger]) {
      if (!entry.pending) continue;
      var looked = false;
      int? copySizeBytes;
      try {
        final stat = await FileStat.stat(
          '${entry.folderPath}$separator${entry.copyName}',
        ).timeout(desktopFolderCheckTimeout);
        looked = true;
        if (stat.type == FileSystemEntityType.file) copySizeBytes = stat.size;
      } on TimeoutException {
        // Looked at again at the next start.
      }
      final settled = settleDesktopExportEntry(
        entry,
        looked: looked,
        copySizeBytes: copySizeBytes,
      );
      if (identical(settled, entry)) continue;
      if (isDesktopReservedPlaceholder(entry, copySizeBytes: copySizeBytes)) {
        try {
          await File(
            '${entry.folderPath}$separator${entry.copyName}',
          ).delete().timeout(desktopFolderCheckTimeout);
        } on Exception catch (error) {
          // The entry is dropped anyway: the file is copied again, under a
          // free name. The empty file stays, and the log says so.
          _logger.w('Reserved name not deleted', error: error);
        }
      }
      changed = true;
      final index = ledger.indexOf(entry);
      if (settled == null) {
        ledger.removeAt(index);
      } else {
        ledger[index] = settled;
      }
    }
    if (!changed) return;
    try {
      _saveLedger(ledger);
    } on FileSystemException catch (error) {
      _logger.w('Copies ledger not saved', error: error);
    }
  }

  // Once per folder and per session: delete the hidden copies left by an
  // exit halfway (only our names), and a write probe. Here and not at start:
  // writing into Documents or the Desktop can make macOS ask for permission,
  // and before the window the person would not understand why.
  Future<bool> _prepareFolder(String exportDirPath) async {
    if (_readyDirs.contains(exportDirPath)) return true;
    try {
      await () async {
        await for (final entity in Directory(
          exportDirPath,
        ).list(followLinks: false)) {
          final name = entity.path.substring(
            entity.path.lastIndexOf(separator) + 1,
          );
          if (entity is File && isDesktopCopyLeftover(name)) {
            await entity.delete();
          }
        }
      }().timeout(desktopFolderCheckTimeout);
    } on Exception catch (error) {
      _logger.w('Copies folder not read', error: error);
      return false;
    }
    if (!await desktopExportDirWritable(exportDirPath, separator: separator)) {
      return false;
    }
    _readyDirs.add(exportDirPath);
    return true;
  }

  // The copy goes to a hidden name and is renamed at the end: an exit halfway
  // through a real copy (not a clone) leaves no truncated file with the right
  // name in the person's folder. The hidden name comes from the engine's
  // hash: the same file finds it again and rewrites it at the next attempt.
  // [exportDirPath] is the one at the start of the pass: a folder changed
  // mid-copy applies from the next one.
  //
  // The order after the copy is the point: the ledger is saved with the
  // pending entry, the name is reserved (created empty, only if free), and
  // only then does the copy take the name. A ledger that fails to save leaves
  // the folder as it was, and the file is copied at the next start with its
  // own name; an exit after the ledger leaves a pending entry, which the next
  // start closes, deleting the reserved name too if it is there (see
  // [isDesktopReservedPlaceholder]). A name found taken at creation rewrites
  // the entry with the next name, before creating it.
  //
  // False if an attempted copy failed: the caller looks at the folder again.
  // A hash that is not a hash is not attempted.
  Future<bool> _copy(
    String sourcePath,
    DownloadItem item,
    int modifiedMs,
    String exportDirPath,
    List<DesktopExportEntry> ledger,
  ) async {
    final hash = item.hash.toLowerCase();
    if (!RegExp(r'^[0-9a-f]+$').hasMatch(hash)) return true;
    final partial = File(
      '$exportDirPath$separator$desktopCopyPartialPrefix$hash',
    );
    // Filled in along the way: whoever cleans up after an error removes only
    // what was done.
    DesktopExportEntry? entry;
    File? target;
    try {
      await _deleteQuietly(partial);
      if (!await copyFile(sourcePath, partial.path, abandon: _abandon.future) ||
          !await partial.exists() ||
          await partial.length() != item.sizeBytes) {
        _logger.w('Copy of a finished file failed');
        await _deleteQuietly(partial);
        return false;
      }
      // On the hidden copy, before it has a name: the copy never exists
      // without it. A failure does not stop the copy: the log says so.
      if (!await markDownloaded(partial.path)) {
        _logger.w('Copy not marked as downloaded: ${partial.path}');
      }
      // The free name is chosen now, with the copy finished: during a long
      // copy the person may have put a file with the same name in the folder.
      // With a time limit: a dead network share does not answer, and the copy
      // queue would stay stuck for good.
      final taken = await Directory(exportDirPath)
          .list()
          .map(
            (entity) =>
                entity.path.substring(entity.path.lastIndexOf(separator) + 1),
          )
          .toList()
          .timeout(desktopFolderCheckTimeout);
      target = await createDesktopExportFile(
        folderPath: exportDirPath,
        name: item.name,
        taken: taken,
        separator: separator,
        reserve: (copyName) async {
          final previous = entry;
          if (previous != null) ledger.remove(previous);
          final reserved = DesktopExportEntry(
            name: item.name,
            sizeBytes: item.sizeBytes,
            modifiedMs: modifiedMs,
            copyName: copyName,
            folderPath: exportDirPath,
            pending: true,
          );
          entry = reserved;
          ledger.add(reserved);
          _saveLedger(ledger);
        },
      );
      await partial.rename(target.path);
    } on Exception catch (error) {
      // FileSystemException, or TimeoutException from a folder that does not
      // answer.
      _logger.w('Copy of a finished file failed', error: error);
      final reserved = entry;
      if (reserved != null) ledger.remove(reserved);
      // First the reserved name, then the ledger: an exit in between leaves a
      // pending entry with no file, which the next start drops.
      if (target != null) await _deleteQuietly(target);
      await _deleteQuietly(partial);
      if (reserved != null) {
        // The ledger saved with the pending entry withdraws it; if even this
        // fails, the next start finds it without a copy and drops it.
        try {
          _saveLedger(ledger);
        } on FileSystemException {
          // See above.
        }
      }
      return false;
    }
    final copied = entry!;
    ledger[ledger.indexOf(copied)] = copied.settled();
    try {
      _saveLedger(ledger);
    } on FileSystemException catch (error) {
      // The copy is there under its name: the next start finds it and closes
      // the entry (see [_settlePending]).
      _logger.w('Copies ledger not saved', error: error);
    }
    return true;
  }

  // With a time limit, like every step in the copies folder: see
  // [desktopFolderCheckTimeout].
  Future<void> _deleteQuietly(File file) async {
    try {
      await () async {
        if (await file.exists()) await file.delete();
      }().timeout(desktopFolderCheckTimeout);
    } on Exception {
      // A leftover: the next start deletes it, if it is ours.
    }
  }

  // All or nothing: a half-written ledger would copy every file again.
  void _saveLedger(List<DesktopExportEntry> ledger) {
    final partial = File('${_ledgerFile.path}.part')
      ..writeAsStringSync(formatDesktopExportLedger(ledger), flush: true);
    partial.renameSync(_ledgerFile.path);
  }
}
