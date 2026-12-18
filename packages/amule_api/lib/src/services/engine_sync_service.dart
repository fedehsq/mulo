import 'dart:async';
import 'dart:math' as math;

import 'package:logger/logger.dart';

import '../observable_value.dart';
import '../exceptions/amule_exception.dart';
import '../models/download_item.dart';
import '../models/engine_event.dart';
import '../models/engine_status.dart';
import '../models/export_check.dart';
import '../models/reconnect_outcome.dart';
import '../models/search_downloads_outcome.dart';
import '../models/search_result.dart';
import '../models/synced_value.dart';
import '../repositories/amule_repository.dart';
import 'silent_logger.dart';

/// The polling interval while the stream is open: only a safety net against
/// a lost event.
const Duration safetyPollInterval = Duration(seconds: 30);

/// The polling interval while the stream is down or the engine has not
/// answered yet: then polling is what keeps the screen alive.
const Duration fastPollInterval = Duration(seconds: 3);

/// Until the engine has answered once, an error means "still starting":
/// `amuled` takes seconds to start, and telling someone who just opened the
/// app that it "does not respond" would be false. After this wait an error is
/// a real one.
const Duration startupGrace = Duration(seconds: 30);

/// While the native side says it is still starting, silence from `amuleapi`
/// is not a failure: downloading the bootstrap files and opening the ports on
/// a slow network takes far longer than the 30 seconds above. Still capped:
/// an engine that dies and restarts forever goes through here too, and that
/// must be reported.
const Duration nativeStartingGrace = Duration(minutes: 10);

/// The minimum time between two automatic attempts to reconnect the networks.
const Duration autoHealInterval = Duration(seconds: 15);

/// How often `/shared` is re-read even with no reason to. When a finished
/// file is deleted from the disk by hand, amuled stops sharing it on its own,
/// with a check once a minute (tried: docs/vendor/amule.md), but it announces
/// nothing on the events the app listens to, and the downloads list does not
/// change: without this re-read the file stayed in the app forever.
const Duration sharedRecheckInterval = Duration(minutes: 1);

/// Whether `/shared` should be re-read now: the downloads list changed
/// ([listChanged]), someone marked it stale ([stale]), it was never read, or
/// the last successful read ([lastReadAt]) is at least
/// [sharedRecheckInterval] old. Not otherwise: on a full phone it is the
/// heaviest read.
bool sharedReadDue({
  required bool listChanged,
  required bool stale,
  required DateTime? lastReadAt,
  required DateTime now,
}) =>
    listChanged ||
    stale ||
    lastReadAt == null ||
    now.difference(lastReadAt) >= sharedRecheckInterval;

/// Why the original of a finished file must not be deleted, given the result
/// of the copy check ([status], null when nobody checks); null if it may be.
/// Without a copy ([ExportCheckStatus.noCopy]) it may only with
/// [deletesOnlyCopy]: the person was told it deletes the only file. Any doubt
/// keeps the file.
ExportRefusal? exportRefusalOf(
  ExportCheckStatus? status, {
  required bool deletesOnlyCopy,
}) => switch (status) {
  ExportCheckStatus.confirmed => null,
  ExportCheckStatus.noCopy => deletesOnlyCopy ? null : ExportRefusal.noCopy,
  ExportCheckStatus.copyMissing => ExportRefusal.copyMissing,
  ExportCheckStatus.contentDiffers => ExportRefusal.differentFile,
  ExportCheckStatus.unverifiable || null => ExportRefusal.unverifiable,
};

/// Whether two folder paths name the same folder: a trailing separator does
/// not count, and a Windows path (one with a `\`) is compared without case,
/// as Windows names files. Decided by the paths themselves, not by asking
/// which platform this is: the engine's folder and the host's copy check
/// describe the same machine.
bool sameDirectory(String a, String b) {
  final left = _withoutTrailingSeparator(a);
  final right = _withoutTrailingSeparator(b);
  if (left.contains(r'\') || right.contains(r'\')) {
    return left.toLowerCase() == right.toLowerCase();
  }
  return left == right;
}

String _withoutTrailingSeparator(String path) =>
    path.endsWith('/') || path.endsWith(r'\')
    ? path.substring(0, path.length - 1)
    : path;

// `download_updated` events arrive once a second for every file: without
// coalescing them, each one would cost a read of the whole list.
const Duration _downloadsCoalesceWindow = Duration(milliseconds: 300);

// An added file shows up in the list after 1-2 daemon ticks
// (docs/vendor/amule.md, "Lists and downloads"): the list is re-read until it
// shows, but not forever.
const Duration _addedDownloadCheckInterval = Duration(seconds: 1);
const int _addedDownloadMaxChecks = 8;

// Between pausing and cancelling an unfinished download. amuled 3.2.0 closes
// the `.part` and frees the file without waiting for the writes its writer
// thread has already taken (`CPartFile::Delete`, `CPartFileWriteThread::Entry`):
// cancelled while receiving, it failed those writes ("Cannot seek on closed
// file") and then died on a destroyed mutex ("mutex lock failed: Invalid
// argument", 2026-11-18). The pause stops incoming data; writes in flight end
// within a few milliseconds, plus one daemon tick (100-300 ms) for the last
// wave. No API field says when the queue is empty, hence a fixed wait: it
// narrows the window, it does not close it on a very slow disk.
// See docs/vendor/amule.md.
const Duration cancelWriteDrainWait = Duration(seconds: 2);

// A connection that drops at once is not a successful one: the backoff resets
// only after it has stayed up for a while, or a daemon that accepts and closes
// again would be hammered every second.
const Duration _streamStableAfter = Duration(seconds: 10);

// The engine accepted but the file is not listed: "requested" lasts this long,
// then the download button shows again. Not forever: nothing says the file
// arrived, and a lost request would block it.
const Duration _requestedExpiry = Duration(minutes: 2);

// The window of the speed average. Long: a P2P download goes in bursts, and an
// estimate that changes at every read is worse than none.
const Duration _speedAverageWindow = Duration(minutes: 2);

// Before observing this long, a time remaining would be a made-up figure.
const Duration _speedAverageMinObservation = Duration(seconds: 30);

/// The space a file of [sizeBytes] needs, if [freeBytes] is not enough;
/// `null` if it fits or the free space is unknown: without a measure nothing
/// is blocked.
///
/// It counts what the engine counts: below [minFreeBytes] downloads stop, and
/// [queueBytes] (what the downloads actually progressing still need) takes the
/// same space.
/// [diskCopies] is how many times the finished file sits on the disk: 1 if
/// only the engine's file stays, 2 if the package's user makes a copy (an
/// export to a public folder, which for a while takes the space twice).
int? missingSpaceFor({
  required int sizeBytes,
  required int? freeBytes,
  int minFreeBytes = 0,
  int queueBytes = 0,
  int diskCopies = 1,
}) {
  assert(diskCopies >= 1, 'the finished file is on the disk at least once');
  if (freeBytes == null) return null;
  final required = sizeBytes * diskCopies + queueBytes;
  final usable = freeBytes - minFreeBytes;
  return required > usable ? required + minFreeBytes : null;
}

/// What is still missing from the downloads that are actually progressing. A
/// file that is paused, stopped, failed or that nobody has consumes no disk
/// now: counting it made a 5 MB mp3 refused because of a paused 10 GB film. If
/// it starts again later, the engine stops at its threshold.
int activeQueueBytes(List<DownloadItem> downloads) {
  var total = 0;
  for (final download in downloads) {
    final active = switch (download.status) {
      DownloadStatus.downloading ||
      DownloadStatus.hashing ||
      DownloadStatus.allocating ||
      DownloadStatus.completing => true,
      DownloadStatus.waiting =>
        download.totalSources - download.unavailableSources > 0,
      DownloadStatus.paused ||
      DownloadStatus.stopped ||
      DownloadStatus.completed ||
      DownloadStatus.erroneous ||
      DownloadStatus.insufficientDisk ||
      DownloadStatus.unknown => false,
    };
    if (active) {
      total += math.max(0, download.sizeBytes - download.completedBytes);
    }
  }
  return total;
}

/// A moving average with a window in time rather than in samples: reads
/// arrive at irregular intervals, and each sample must weigh as much as the
/// time it covers.
double smoothedSpeed({
  required double previous,
  required int sample,
  required Duration elapsed,
}) {
  final weight =
      1 -
      math.exp(-elapsed.inMilliseconds / _speedAverageWindow.inMilliseconds);
  return previous + (sample - previous) * weight;
}

/// The list to show: the downloads, plus the finished files the engine no
/// longer lists among the downloads because it restarted.
///
/// On the same hash the download wins, as its state is fresher. A completed
/// file can be cleared from the list only if [shared] is known and does not
/// contain it: a finished file stays shared, so for every other one a `clear`
/// would change nothing — the row would come back from `/shared` at the next
/// read.
List<DownloadItem> mergeDownloadsWithShared(
  List<DownloadItem> downloads,
  List<DownloadItem>? shared,
) {
  final sharedHashes = {
    for (final file in shared ?? const <DownloadItem>[])
      file.hash.toLowerCase(),
  };
  final seen = <String>{};
  final merged = <DownloadItem>[];
  for (final item in downloads) {
    final hash = item.hash.toLowerCase();
    if (!seen.add(hash)) continue;
    final clearable =
        item.isCompleted && shared != null && !sharedHashes.contains(hash);
    merged.add(
      clearable
          ? item.withLocalKnowledge(
              averageSpeedBytesPerSecond: item.averageSpeedBytesPerSecond,
              canClearFromList: true,
            )
          : item,
    );
  }
  for (final file in shared ?? const <DownloadItem>[]) {
    if (seen.add(file.hash.toLowerCase())) merged.add(file);
  }
  return List.unmodifiable(merged);
}

const int _bytesPerMib = 1024 * 1024;

final RegExp _ed2kHashInLink = RegExp(
  r'(?:\|file\|[^|]*\|\d+\||urn:ed2k:)([0-9a-fA-F]{32})',
);

// An `ed2k://|file|name|size|hash|/` link carries the size; a magnet usually
// does not, and then there is nothing to check.
final RegExp _ed2kSizeInLink = RegExp(r'\|file\|[^|]*\|(\d+)\|[0-9a-fA-F]{32}');

/// The wait before attempt [attempt] to reopen the stream: 1, 2, 4, 8, 16,
/// then 30 seconds.
Duration streamBackoff(int attempt) => attempt >= 5
    ? const Duration(seconds: 30)
    : Duration(seconds: 1 << attempt);

/// How long to wait before the next safety read: [safety] with the stream
/// open and the status known, [fast] otherwise.
Duration pollDelay({
  required bool streamOpen,
  required bool statusKnown,
  Duration safety = safetyPollInterval,
  Duration fast = fastPollInterval,
}) => streamOpen && statusKnown ? safety : fast;

/// Which networks to reconnect: `null` if none.
///
/// Only those really down, and never both out of habit: a network already
/// connected or connecting is left alone. With Kad off the value is `disabled`,
/// not `disconnected`: when the string was compared, Kad never reconnected.
NetworkSelection? networksToConnect(EngineStatus status) {
  final ed2kDown = !status.ed2k.isConnected && !status.ed2k.isConnecting;
  final kadDown = !status.kad.isConnected && !status.kad.isConnecting;
  if (ed2kDown && kadDown) return NetworkSelection.both;
  if (ed2kDown) return NetworkSelection.ed2k;
  if (kadDown) return NetworkSelection.kad;
  return null;
}

class _SpeedTrack {
  _SpeedTrack(this.average, this.firstAt, this.lastAt);

  double average;
  final DateTime firstAt;
  DateTime lastAt;
}

/// Owns everything the engine sends on its own: the SSE stream, the safety
/// poll and the automatic reconnection of the networks.
///
/// It is pure Dart, started by whoever composes the package (in this
/// repository `AmuleEngine.start`): a Riverpod `build()` is lazy, so the
/// stream would have started only with the first widget watching it, and
/// nobody reopened it when it dropped. State-management layers mirror its
/// [ObservableValue]s.
///
/// See the constructor for what it takes and what each callback is for.
class EngineSyncService {
  /// Builds the service over [repository]; nothing is read until [start].
  ///
  /// The callbacks wire it to the other services (see the README's
  /// *Wiring*); each is optional:
  ///
  /// - [onSearchEvent] gets what concerns the search: its events, and an
  ///   [EngineResyncEvent] whenever some may have been lost. A callback, not
  ///   a value: these are facts, not a state, and two equal ones in a row
  ///   both count. Pass `SearchService.onEngineEvent`.
  /// - [refreshSearch] re-reads the active search at once, and completes when
  ///   the read is done: unlike [onSearchEvent], here the caller waits for
  ///   the outcome. Pass `SearchService.refresh`.
  /// - [confirmExported] checks the public copy of a file before its original
  ///   is deleted, for a host that copies finished files elsewhere. Without
  ///   it nobody copies files: a shared finished file is deleted only with
  ///   `deletesOnlyCopy` (see [removeDownload]).
  /// - [onStatus] gets every status read successfully, from a read or from
  ///   the stream: the heartbeat on which background work on the engine
  ///   decides whether it is time to act. Pass
  ///   `ServerPriorityService.onEngineStatus`.
  ///
  /// [diskCopiesPerDownload] is how many times a finished file sits on the
  /// disk, for the free-space check ([missingSpaceFor]): 1 if it stays only
  /// in the engine's folder, 2 if the host copies it elsewhere. With
  /// [autoHeal] `false` a network found down is not reconnected on its own:
  /// [reconnectNetworks] remains, for whoever asks.
  ///
  /// [safetyPollInterval] (30 s), [fastPollInterval] (3 s) and
  /// [startupGrace] (30 s) are the polling and startup times: change them
  /// when talking to an engine that needs other values — a daemon slow to
  /// start, a host that wants to read less often.
  EngineSyncService({
    required this._repository,
    DateTime Function()? now,
    this._onSearchEvent,
    this._refreshSearch,
    this._confirmExported,
    this._onStatus,
    this._diskCopiesPerDownload = 1,
    this._autoHeal = true,
    // Same names as the constants: the default is resolved in the file's
    // scope, not in the parameters'.
    Duration safetyPollInterval = safetyPollInterval,
    Duration fastPollInterval = fastPollInterval,
    Duration startupGrace = startupGrace,
    Logger? logger,
  }) : assert(
         _diskCopiesPerDownload >= 1,
         'the finished file is on the disk at least once',
       ),
       assert(
         safetyPollInterval > Duration.zero && fastPollInterval > Duration.zero,
         'a poll with no wait would hammer the engine',
       ),
       _safetyPoll = safetyPollInterval,
       _fastPoll = fastPollInterval,
       _startupWait = startupGrace,
       _now = now ?? DateTime.now,
       _logger = logger ?? silentLogger();

  final P2pEngineRepository _repository;
  final DateTime Function() _now;
  final Logger _logger;
  final int _diskCopiesPerDownload;
  final bool _autoHeal;
  final Duration _safetyPoll;
  final Duration _fastPoll;
  final Duration _startupWait;

  // The callbacks: see the constructor.
  final void Function(EngineEvent event)? _onSearchEvent;
  final Future<void> Function()? _refreshSearch;
  final Future<ExportCheck> Function(String fileName, int sizeBytes)?
  _confirmExported;
  final void Function(EngineStatus status)? _onStatus;

  final MutableObservableValue<SyncedValue<EngineStatus>> _status =
      MutableObservableValue(const SyncedLoading());
  final MutableObservableValue<SyncedValue<List<DownloadItem>>> _downloads =
      MutableObservableValue(const SyncedLoading());
  final MutableObservableValue<Set<String>> _requestedDownloads =
      MutableObservableValue(const <String>{});
  final MutableObservableValue<int> _resumes = MutableObservableValue(0);

  ObservableValue<SyncedValue<EngineStatus>> get status => _status;
  ObservableValue<SyncedValue<List<DownloadItem>>> get downloads => _downloads;

  /// The hashes, lowercase, the engine accepted and does not list yet.
  ObservableValue<Set<String>> get requestedDownloads => _requestedDownloads;

  /// How many times the app came back to the foreground with the engine
  /// expected: it grows at every [onAppResumed] that re-reads. It is the
  /// signal for whoever holds a value the stream does not update (the
  /// preferences, which amuleapi announces with no event) and that someone
  /// else may have changed in the background.
  ObservableValue<int> get resumes => _resumes;

  StreamSubscription<EngineEventFrame>? _subscription;
  Timer? _reconnectTimer;
  Timer? _pollTimer;
  Timer? _downloadsCoalesceTimer;
  Timer? _streamStableTimer;
  final Map<String, Timer> _requestedExpiries = {};
  bool _streamOpen = false;
  int _streamAttempt = 0;
  String? _lastEventId;

  DateTime? _startedAt;
  bool _everAnswered = false;
  DateTime? _lastHealAttempt;
  Future<void>? _downloadsRead;
  Completer<void>? _downloadsReadAgain;
  bool _disposed = false;

  // The engine is not there and the native side said so: see [setHeld].
  bool _held = false;

  // The app is not visible: nobody is watching, and the engine works anyway.
  // See [onAppPaused].
  bool _backgrounded = false;

  // The native side is still starting the engine: see [setNativeStarting].
  bool _nativeStarting = false;

  // True when `/shared` may have changed: on a full phone that list is heavy,
  // and re-reading it at every speed update cost more than everything else.
  bool _sharedStale = true;
  Set<String> _lastListed = const {};

  // The last successful read of `/shared`: a passing failure must not make the
  // finished files vanish from the list.
  List<DownloadItem>? _knownShared;
  DateTime? _sharedReadAt;
  final Map<String, _SpeedTrack> _speedTracks = {};

  // A status read started before another one, or before a `status_changed`,
  // may come back after it: it is stale, and must not overwrite.
  int _statusGeneration = 0;

  bool get _quiet => _held || _backgrounded;

  /// Opens the stream and starts reading. Call it once.
  void start() {
    _startedAt = _now();
    if (_held) return;
    // First the stream, then the reads (docs/vendor/amule.md, "SSE stream"):
    // whatever changes in between still arrives as an event.
    _openStream();
    unawaited(_pollNow());
  }

  /// The app is back in the foreground: Android may have closed the
  /// connection, and waiting out the backoff no longer makes sense.
  void onAppResumed() {
    _backgrounded = false;
    if (_disposed || _held) return;
    // If the engine restarted with the screen off, it has not been heard yet:
    // it is not silent.
    if (!_everAnswered) _startedAt = _now();
    _reconnectTimer?.cancel();
    _streamAttempt = 0;
    _sharedStale = true;
    _openStream();
    unawaited(_pollNow());
    _onSearchEvent?.call(const EngineResyncEvent());
    _resumes.value += 1;
  }

  /// The app is no longer visible: the stream and the reads stop, as with the
  /// screen off they serve nobody. The engine and the native service keep
  /// working; on return [onAppResumed] re-reads everything.
  void onAppPaused() {
    if (_disposed || _backgrounded) return;
    _backgrounded = true;
    _silence();
  }

  void _silence() {
    _reconnectTimer?.cancel();
    _pollTimer?.cancel();
    _downloadsCoalesceTimer?.cancel();
    _downloadsCoalesceTimer = null;
    _streamStableTimer?.cancel();
    unawaited(_subscription?.cancel());
    _subscription = null;
    _streamOpen = false;
    // A read already started will come back with an error: it must not count.
    _statusGeneration += 1;
  }

  /// The native side is starting the engine. When it stops, the start-up
  /// grace (the constructor's `startupGrace`) starts over from there: that is
  /// when `amuleapi` must answer.
  ///
  /// An engine that had already answered and that the native side restarts
  /// is starting again: without starting over from here, its first failed
  /// read said "does not respond" at once, because the wait applies only to
  /// an engine that never answered.
  void setNativeStarting(bool starting) {
    if (starting == _nativeStarting) return;
    _nativeStarting = starting;
    if (starting && _everAnswered) {
      _everAnswered = false;
      if (_startedAt != null) _startedAt = _now();
    }
    if (!starting && _startedAt != null) _startedAt = _now();
  }

  /// The engine is stopped on purpose (waiting for Wi-Fi, stopped by the
  /// user, given up) or is expected again.
  ///
  /// While held nobody is queried: every 3 seconds on a closed port, for
  /// hours, only to say "does not respond" of an engine that is not supposed
  /// to. The downloads list stays: the files did not vanish, and completed
  /// ones open without the engine too. On release it starts over as from a
  /// start.
  void setHeld(bool held) {
    if (_disposed || held == _held) return;
    _held = held;
    if (_startedAt == null) return;
    if (held) {
      _silence();
      _status.value = const SyncedLoading();
      if (_downloads.value is SyncedFailure<List<DownloadItem>>) {
        _downloads.value = const SyncedLoading();
      }
      return;
    }
    _startedAt = _now();
    _everAnswered = false;
    _streamAttempt = 0;
    _sharedStale = true;
    _openStream();
    unawaited(_pollNow());
  }

  Future<void> dispose() async {
    _disposed = true;
    _reconnectTimer?.cancel();
    _pollTimer?.cancel();
    _downloadsCoalesceTimer?.cancel();
    _streamStableTimer?.cancel();
    for (final expiry in _requestedExpiries.values) {
      expiry.cancel();
    }
    await _subscription?.cancel();
    _status.dispose();
    _downloads.dispose();
    _requestedDownloads.dispose();
    _resumes.dispose();
  }

  // --- Stream -------------------------------------------------------------

  void _openStream() {
    if (_disposed || _quiet || _subscription != null) return;
    _subscription = _repository
        .watchEvents(lastEventId: _lastEventId)
        .listen(
          _onFrame,
          onError: (Object error) {
            _logger.d('Event stream interrupted', error: error);
            _onStreamClosed();
          },
          onDone: _onStreamClosed,
          cancelOnError: true,
        );
  }

  void _onStreamClosed() {
    _subscription = null;
    _streamOpen = false;
    _streamStableTimer?.cancel();
    if (_disposed || _quiet) return;
    _reconnectTimer = Timer(streamBackoff(_streamAttempt), _openStream);
    _streamAttempt += 1;
    _schedulePoll();
  }

  void _onFrame(EngineEventFrame frame) {
    if (frame.id case final id?) _lastEventId = id;
    switch (frame.event) {
      case EngineStreamOpenedEvent():
        _streamOpen = true;
        _streamStableTimer?.cancel();
        _streamStableTimer = Timer(
          _streamStableAfter,
          () => _streamAttempt = 0,
        );
        // What happened while the stream was closed will never arrive as an
        // event.
        _sharedStale = true;
        unawaited(refreshAll());
        _onSearchEvent?.call(const EngineResyncEvent());
        _schedulePoll();
      case EngineStatusChangedEvent(:final status):
        _statusGeneration += 1;
        _applyStatus(status);
      case EngineDownloadsUpdatedEvent():
        _downloadsCoalesceTimer ??= Timer(_downloadsCoalesceWindow, () {
          _downloadsCoalesceTimer = null;
          unawaited(refreshDownloads());
        });
      case final EngineResyncEvent event:
        _sharedStale = true;
        unawaited(refreshAll());
        _onSearchEvent?.call(event);
      case final EngineSearchUpdatedEvent event:
        _onSearchEvent?.call(event);
      case final EngineSearchClosedEvent event:
        _onSearchEvent?.call(event);
      case null:
        break;
    }
  }

  // --- Reads --------------------------------------------------------------

  void _schedulePoll() {
    _pollTimer?.cancel();
    if (_disposed || _quiet) return;
    _pollTimer = Timer(
      pollDelay(
        streamOpen: _streamOpen,
        statusKnown: _status.value is SyncedData<EngineStatus>,
        safety: _safetyPoll,
        fast: _fastPoll,
      ),
      () => unawaited(_pollNow()),
    );
  }

  Future<void> _pollNow() async {
    await refreshAll();
    _schedulePoll();
  }

  Future<void> refreshAll() async {
    await Future.wait([refreshStatus(), refreshDownloads()]);
  }

  /// Re-reads the status and the active search's results: a technical details
  /// view shows them together (the filter's count comes from the search), and
  /// a refresh button that refreshed half of them would lie.
  Future<void> refreshDetails() async {
    await Future.wait([refreshStatus(), ?_refreshSearch?.call()]);
  }

  /// Re-reads the status. A failure ends up in [status], not in the caller.
  Future<void> refreshStatus() async {
    if (_quiet) return;
    final generation = ++_statusGeneration;
    try {
      final next = await _repository.fetchStatus();
      if (_disposed || generation != _statusGeneration) return;
      _applyStatus(next);
    } on AmuleException catch (error) {
      if (_disposed || generation != _statusGeneration) return;
      final wasKnown = _status.value is SyncedData<EngineStatus>;
      _status.value = _failureOf(error);
      // With the stream open the timer slept for 30 seconds: an engine that
      // just vanished must go back to the fast pace now, not at the next read.
      if (wasKnown && _startedAt != null) _schedulePoll();
    }
  }

  /// Re-reads the downloads. One read at a time: a request made while one is
  /// in progress gets another one right after, because the one in progress
  /// may already be stale.
  ///
  /// The future is the queued re-read's, not the one in progress: a caller
  /// that just paused or removed a file and awaits this future must find the
  /// effect of its action in the list, which the earlier read could not see.
  Future<void> refreshDownloads() {
    if (_quiet) return Future.value();
    if (_downloadsRead != null) {
      return (_downloadsReadAgain ??= Completer<void>()).future;
    }
    final read = _readDownloads().whenComplete(() {
      _downloadsRead = null;
      final again = _downloadsReadAgain;
      _downloadsReadAgain = null;
      if (again == null) return;
      // Once disposed nothing is re-read, but whoever waits must not hang.
      again.complete(_disposed ? null : refreshDownloads());
    });
    _downloadsRead = read;
    return read;
  }

  Future<void> _readDownloads() async {
    try {
      final next = await _repository.fetchDownloads();
      if (_disposed || _quiet) return;
      await _readSharedIfChanged(next);
      if (_disposed || _quiet) return;
      _everAnswered = true;
      final merged = mergeDownloadsWithShared(
        _withAverages(next),
        _knownShared,
      );
      _downloads.value = SyncedData(merged);
      _forgetRequested(merged);
    } on AmuleException catch (error) {
      if (_disposed || _quiet) return;
      _downloads.value = _failureOf(error);
    }
  }

  // A file finished, added or removed changes the downloads list for `/shared`
  // too. The rest of the time only the speeds change, and re-reading it every
  // time says nothing: it is re-read at most once a minute, see
  // [sharedReadDue].
  Future<void> _readSharedIfChanged(List<DownloadItem> downloads) async {
    final listed = {
      for (final item in downloads)
        '${item.hash.toLowerCase()}:${item.isCompleted}',
    };
    final changed =
        listed.length != _lastListed.length || !listed.containsAll(_lastListed);
    _lastListed = listed;
    final now = _now();
    if (!sharedReadDue(
      listChanged: changed,
      stale: _sharedStale,
      lastReadAt: _sharedReadAt,
      now: now,
    )) {
      return;
    }
    _sharedStale = false;
    try {
      final shared = await _repository.fetchCompletedShared();
      if (!_disposed) {
        _knownShared = shared;
        _sharedReadAt = now;
      }
    } on AmuleException catch (error) {
      _sharedStale = true;
      _logger.d('Reading the shared files failed', error: error);
    }
  }

  // The average lives here and not in the model: it needs the history of the
  // reads, which the engine does not give. A file that is not downloading
  // starts over, because the speed before a pause says nothing of the one
  // after.
  List<DownloadItem> _withAverages(List<DownloadItem> items) {
    final now = _now();
    final tracked = <String>{};
    final result = <DownloadItem>[];
    for (final item in items) {
      if (item.status != DownloadStatus.downloading) {
        result.add(item);
        continue;
      }
      tracked.add(item.hash);
      final track = _speedTracks[item.hash];
      if (track == null) {
        _speedTracks[item.hash] = _SpeedTrack(
          item.speedBytesPerSecond.toDouble(),
          now,
          now,
        );
        result.add(item);
        continue;
      }
      track.average = smoothedSpeed(
        previous: track.average,
        sample: item.speedBytesPerSecond,
        elapsed: now.difference(track.lastAt),
      );
      track.lastAt = now;
      final observed = now.difference(track.firstAt);
      result.add(
        observed < _speedAverageMinObservation
            ? item
            : item.withLocalKnowledge(
                averageSpeedBytesPerSecond: track.average,
              ),
      );
    }
    _speedTracks.removeWhere((hash, _) => !tracked.contains(hash));
    return result;
  }

  SyncedValue<T> _failureOf<T>(AmuleException error) {
    final startedAt = _startedAt;
    final stillStarting =
        !_everAnswered &&
        startedAt != null &&
        _now().difference(startedAt) <
            (_nativeStarting ? nativeStartingGrace : _startupWait);
    return stillStarting ? SyncedLoading<T>() : SyncedFailure<T>(error);
  }

  void _applyStatus(EngineStatus next) {
    final wasKnown = _status.value is SyncedData<EngineStatus>;
    _everAnswered = true;
    _status.value = SyncedData(next);
    if (!wasKnown) {
      // The engine just became reachable: the list may still show an error,
      // and the polling can slow down.
      unawaited(refreshDownloads());
      if (_startedAt != null) _schedulePoll();
    }
    _healIfNeeded(next);
    _onStatus?.call(next);
  }

  // --- Reconnection -------------------------------------------------------

  void _healIfNeeded(EngineStatus status) {
    if (!_autoHeal || !status.ecConnected) return;
    final network = networksToConnect(status);
    if (network == null) return;
    final now = _now();
    final last = _lastHealAttempt;
    if (last != null && now.difference(last) < autoHealInterval) return;
    _lastHealAttempt = now;
    unawaited(_connectQuietly(network));
  }

  Future<void> _connectQuietly(NetworkSelection network) async {
    try {
      await _repository.connectNetworks(network: network);
    } on AmuleException catch (error) {
      _logger.d('Automatic reconnection failed', error: error);
    }
  }

  /// Reconnects now whatever is down, at the user's request: unlike the
  /// automatic reconnection, a failure here reaches the caller.
  Future<ReconnectOutcome> reconnectNetworks() async {
    // Before the read: the status just read would also trigger the automatic
    // reconnection, and the same request would go out twice.
    _lastHealAttempt = _now();
    await refreshStatus();
    final current = _status.value.valueOrNull;
    final NetworkSelection? network;
    if (current != null && current.ecConnected) {
      network = networksToConnect(current);
      if (network == null) {
        return current.ed2k.isConnecting || current.kad.isConnecting
            ? ReconnectOutcome.alreadyConnecting
            : ReconnectOutcome.alreadyConnected;
      }
    } else {
      // Without a good status nobody knows what is down: ask for everything,
      // and the engine's answer (`503`) is what the user must know.
      network = NetworkSelection.both;
    }
    await _repository.connectNetworks(network: network);
    await refreshStatus();
    return ReconnectOutcome.requested;
  }

  // --- Download commands --------------------------------------------------

  /// Starts a search result and completes when the outcome is known. If the
  /// engine accepts but the file does not show up within the maximum number
  /// of checks, it goes into [requestedDownloads].
  ///
  /// Throws [InsufficientSpaceException] without bothering the engine if the
  /// file does not fit; without a measure of the space it does not block.
  Future<void> startSearchDownload(SearchResultItem item) async {
    final missing = await missingSpaceForResults([item]);
    if (missing != null) {
      throw InsufficientSpaceException(
        'The file does not fit on the disk',
        requiredBytes: missing,
      );
    }
    await _repository.startSearchResultDownload(item.hash);
    final listed = await _waitUntilListed(item.hash);
    if (!listed) _markRequested(item.hash);
  }

  /// Downloads a result, then re-reads the search: the result's `status`
  /// changes (queued), and without re-reading it a button would stay as it
  /// was until the next event. Throws like [startSearchDownload], and then
  /// re-reads nothing: nothing changed.
  Future<void> downloadSearchResult(SearchResultItem item) async {
    await startSearchDownload(item);
    await _refreshSearch?.call();
  }

  /// The space missing to download [items] together, counted on the total as
  /// [missingSpaceFor] counts a single file (the copies on disk, the queue,
  /// the engine's threshold); `null` if they fit or the free space is unknown.
  ///
  /// One check for one file and for many, so the two cannot count
  /// differently; public so that a caller asking for a confirmation knows
  /// beforehand whether the files fit.
  Future<int?> missingSpaceForResults(List<SearchResultItem> items) =>
      _missingSpaceForBytes(
        items.fold(0, (total, item) => total + item.sizeBytes),
      );

  Future<int?> _missingSpaceForBytes(int sizeBytes) async {
    final freeBytes = _status.value.valueOrNull?.tempFreeBytes;
    final queued = _downloads.value.valueOrNull ?? const <DownloadItem>[];
    return missingSpaceFor(
      sizeBytes: sizeBytes,
      freeBytes: freeBytes,
      minFreeBytes: freeBytes == null ? 0 : await _stopThresholdBytes(),
      queueBytes: activeQueueBytes(queued),
      diskCopies: _diskCopiesPerDownload,
    );
  }

  /// Starts several search results together (the episodes of a season), then
  /// re-reads the search once.
  ///
  /// The space is checked once, on the total and before asking the engine
  /// anything: either they all fit or none starts, and then it throws
  /// [InsufficientSpaceException]. Then it requests them one after the other,
  /// without waiting for each to show up among the downloads — ten files
  /// would wait ten times for the daemon's ticks — and at the end waits once:
  /// those not listed yet go into [requestedDownloads]. A refusal does not
  /// stop the others and nothing is rolled back: the outcome says which
  /// started and which did not.
  Future<SearchDownloadsOutcome> startSearchDownloads(
    List<SearchResultItem> items,
  ) async {
    // Again, even if the caller already asked [missingSpaceForResults]: the
    // queue may have grown between the question and the confirmation.
    final missing = await missingSpaceForResults(items);
    if (missing != null) {
      throw InsufficientSpaceException(
        'The files do not fit on the disk',
        requiredBytes: missing,
      );
    }
    final started = <String>[];
    final failed = <String, AmuleException>{};
    for (final item in items) {
      try {
        await _repository.startSearchResultDownload(item.hash);
        started.add(item.hash);
        // "Requested" at once, not after the wait: in the seconds spent waiting
        // for the others it would still show the download button, and a tap would
        // request it again. When it shows up among the downloads, the list
        // read removes it.
        _markRequested(item.hash);
      } on AmuleException catch (error) {
        failed[item.hash] = error;
      }
    }
    if (started.isNotEmpty) {
      // Those not listed yet stay "requested", with the expiry starting from
      // here as for a single file.
      for (final hash in await _unlistedAfterWaiting(started)) {
        _markRequested(hash);
      }
      await _refreshSearch?.call();
    }
    return SearchDownloadsOutcome(started: started, failed: failed);
  }

  // The threshold below which the engine stops. Without an answer it counts
  // as zero: a download is not blocked by a measure that does not exist.
  Future<int> _stopThresholdBytes() async {
    try {
      final preferences = await _repository.fetchPreferences();
      return preferences.stopsOnLowDiskSpace
          ? preferences.minFreeSpaceMib * _bytesPerMib
          : 0;
    } on AmuleException catch (error) {
      _logger.d('Disk space threshold not read', error: error);
      return 0;
    }
  }

  void _markRequested(String hash) {
    if (_disposed) return;
    final wanted = hash.toLowerCase();
    _requestedExpiries[wanted]?.cancel();
    _requestedExpiries[wanted] = Timer(_requestedExpiry, () {
      _dropRequested({wanted});
    });
    _requestedDownloads.value = {..._requestedDownloads.value, wanted};
  }

  void _forgetRequested(List<DownloadItem> listed) {
    if (_requestedDownloads.value.isEmpty) return;
    final hashes = {for (final item in listed) item.hash.toLowerCase()};
    final found = _requestedDownloads.value.intersection(hashes);
    if (found.isNotEmpty) _dropRequested(found);
  }

  void _dropRequested(Set<String> hashes) {
    for (final hash in hashes) {
      _requestedExpiries.remove(hash)?.cancel();
    }
    _requestedDownloads.value = _requestedDownloads.value.difference(hashes);
  }

  /// Adds a link. The outcome is the engine's answer, which for a refused link
  /// is a `207` with `ok:false`.
  ///
  /// An `ed2k://` link carries the file's size: if the file does not fit, it
  /// throws [InsufficientSpaceException] without bothering the engine, as
  /// [startSearchDownload] does. A link without a size (a magnet) is not
  /// checked.
  Future<void> startLinkDownload(String link) async {
    final sizeBytes = int.tryParse(
      _ed2kSizeInLink.firstMatch(link)?.group(1) ?? '',
    );
    if (sizeBytes != null) {
      // The size comes from whoever wrote the link: one near the top of the
      // int range, multiplied by the disk copies, would wrap negative and
      // pass the check. Larger than the free space, it cannot fit anyway.
      final freeBytes = _status.value.valueOrNull?.tempFreeBytes;
      final missing = freeBytes != null && sizeBytes > freeBytes
          ? sizeBytes
          : await _missingSpaceForBytes(sizeBytes);
      if (missing != null) {
        throw InsufficientSpaceException(
          'The file does not fit on the disk',
          requiredBytes: missing,
        );
      }
    }
    await _repository.startDownloadFromLinks([link]);
    final hash = _ed2kHashInLink.firstMatch(link)?.group(1);
    if (hash != null) {
      unawaited(_waitUntilListed(hash));
    } else {
      unawaited(refreshDownloads());
    }
  }

  Future<bool> _waitUntilListed(String hash) async {
    final wanted = hash.toLowerCase();
    for (var check = 0; check < _addedDownloadMaxChecks; check++) {
      if (check > 0) {
        await Future<void>.delayed(_addedDownloadCheckInterval);
      }
      if (_disposed) return false;
      await refreshDownloads();
      if (_disposed) return false;
      final items = _downloads.value.valueOrNull;
      if (items != null &&
          items.any((item) => item.hash.toLowerCase() == wanted)) {
        return true;
      }
    }
    return false;
  }

  // Like [_waitUntilListed], but for several files: re-reads until all are
  // listed or the checks run out, and returns those still missing.
  Future<Set<String>> _unlistedAfterWaiting(List<String> hashes) async {
    final waiting = {for (final hash in hashes) hash.toLowerCase()};
    for (
      var check = 0;
      check < _addedDownloadMaxChecks && waiting.isNotEmpty;
      check++
    ) {
      if (check > 0) {
        await Future<void>.delayed(_addedDownloadCheckInterval);
      }
      if (_disposed) return waiting;
      await refreshDownloads();
      if (_disposed) return waiting;
      final items = _downloads.value.valueOrNull ?? const <DownloadItem>[];
      waiting.removeAll(items.map((item) => item.hash.toLowerCase()));
    }
    return waiting;
  }

  /// Pauses or resumes, depending on what [item] allows.
  Future<void> togglePause(DownloadItem item) async {
    if (item.canResume) {
      await _repository.resumeDownload(item.hash);
    } else {
      await _repository.pauseDownload(item.hash);
    }
    await refreshDownloads();
  }

  /// Removes a completed file from the list, or cancels a download not yet
  /// finished.
  ///
  /// A completed file `/shared` does not know is simply cleared. One `/shared`
  /// holds is removed by deleting its original, only if the public copy
  /// exists and the engine still describes the file that was copied (same
  /// name, complete, same folder). With [deletesOnlyCopy] also
  /// without a copy ([ExportCheckStatus.noCopy]): the person agreed to delete
  /// the file. A service built without `confirmExported` has no copies to
  /// check: the original is the only file, and it is deleted only with
  /// [deletesOnlyCopy]; otherwise it stays ([ExportRefusal.unverifiable]). A
  /// `404` is the wanted outcome: the file is gone, perhaps by the previous
  /// tap.
  Future<void> removeDownload(
    DownloadItem item, {
    bool deletesOnlyCopy = false,
  }) async {
    try {
      if (!item.isCompleted) {
        // First the pause, then the wait: see [cancelWriteDrainWait]. Only for
        // a file that can receive: one paused, failed or out of space does not
        // write, and a refused pause must not prevent its cancellation.
        if (item.canPause) {
          await _repository.pauseDownload(item.hash);
          await Future<void>.delayed(cancelWriteDrainWait);
        }
        await _repository.cancelDownload(item.hash);
      } else if (item.canClearFromList) {
        // Completed files are cleared by `hash`: without it, the engine clears
        // them all.
        await _repository.clearCompletedDownload(item.hash);
      } else {
        await _deleteExportedOriginal(item, deletesOnlyCopy: deletesOnlyCopy);
      }
    } on NotFoundException {
      // The tap came from a stale list: re-read it, the row must not stay.
      _logger.d('Download already removed');
    }
    _sharedStale = true;
    await refreshDownloads();
  }

  // Deletes one copy of a file a person wants to keep: any doubt leaves the
  // file where it is. The copy is checked now and not from the state in
  // memory, because the person may have deleted it from the folder. And the
  // file is compared with the one copied: another file with that hash, in
  // another folder, was copied by nobody.
  //
  // Without a confirmer there is no copy, and no folder to compare with: what
  // remains is the name and completeness of the file just read. Without
  // [deletesOnlyCopy] it refuses as before (the MCP server relies on it), with
  // `unverifiable` and without asking the engine.
  Future<void> _deleteExportedOriginal(
    DownloadItem item, {
    required bool deletesOnlyCopy,
  }) async {
    final confirm = _confirmExported;
    String? incoming;
    if (confirm == null) {
      if (!deletesOnlyCopy) {
        throw const ExportNotConfirmedException(
          'Nobody confirms the copy: the original stays',
          reason: ExportRefusal.unverifiable,
        );
      }
    } else {
      final check = await confirm(item.name, item.sizeBytes);
      final refusal = exportRefusalOf(
        check.status,
        deletesOnlyCopy: deletesOnlyCopy,
      );
      incoming = check.directory;
      if (refusal != null || incoming == null) {
        throw ExportNotConfirmedException(
          'The public copy is not confirmed: the original stays',
          reason: refusal ?? ExportRefusal.unverifiable,
        );
      }
    }
    final target = await _repository.fetchSharedFileTarget(item.hash);
    if (target.incomplete ||
        target.name != item.name ||
        (incoming != null && !sameDirectory(target.directory, incoming))) {
      throw const ExportNotConfirmedException(
        'The engine describes a file other than the one copied',
        reason: ExportRefusal.differentFile,
      );
    }
    await _repository.deleteSharedFile(item.hash, target);
  }
}
