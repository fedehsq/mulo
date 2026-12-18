import 'dart:async';

import 'package:amule_api/amule_api.dart';
import 'package:flutter/foundation.dart';
import 'package:logger/logger.dart';

import '../models/preview.dart';
import '../repositories/preview_file_repository.dart';
import 'preview_readiness.dart';
import 'preview_stream_server.dart';

/// How often an open session re-reads the file's parts.
const Duration previewPollInterval = Duration(seconds: 2);

/// How often, at most, a download's detail is re-read to know whether its
/// preview is ready: the list changes every second, the detail is not needed
/// that often.
const Duration previewCheckInterval = Duration(seconds: 10);

/// The priority amuled starts a download with (`auto`: it picks it from the
/// sources), and the one the app never changes: only the preview raises a
/// file, and it puts it back to this.
const DownloadPriority defaultDownloadPriority = DownloadPriority.auto;

/// The downloads to put back to [defaultDownloadPriority]: those at high
/// priority while no preview is open.
///
/// The app lets no one choose a priority: a file at high was raised by a
/// preview that did not get to put it back — the app killed with a session
/// open, the engine down at the close — and amuled saves the priority in the
/// `.part.met`, so it would stay high for good. A completed file is left alone
/// (a download's priority no longer matters), and so is one already tried less
/// than [previewCheckInterval] ago: the list arrives every second, and a
/// failing write must not be repeated in a burst.
List<String> priorityRestoresDue({
  required List<DownloadItem> downloads,
  required bool sessionOpen,
  required Map<String, DateTime> lastAttempts,
  required DateTime now,
}) => sessionOpen
    ? const []
    : [
        for (final item in downloads)
          if (!item.isCompleted &&
              item.priority == DownloadPriority.high &&
              switch (lastAttempts[item.hash]) {
                null => true,
                final at => now.difference(at) >= previewCheckInterval,
              })
            item.hash,
      ];

/// The preview of an audio/video file while it arrives: it says which
/// downloads can already be watched, and opens the session that serves them to
/// the player.
///
/// A preview, not streaming: it is for seeing that the file is the right one.
/// The player reads from a loopback server ([PreviewStreamServer]) that exists
/// only while a session is open, and one session at a time.
class PreviewService {
  PreviewService({
    required this._repository,
    this._files = const PreviewFileRepository(),
    PreviewStreamServer Function()? serverFactory,
    this._pollInterval = previewPollInterval,
    Timer Function(Duration interval, void Function(Timer) tick)? periodicTimer,
    DateTime Function()? now,
    Logger? logger,
  }) : _serverFactory = serverFactory ?? PreviewStreamServer.new,
       _periodicTimer = periodicTimer ?? Timer.periodic,
       _now = now ?? DateTime.now,
       _logger = logger ?? silentLogger();

  final P2pEngineRepository _repository;
  final PreviewFileRepository _files;
  final PreviewStreamServer Function() _serverFactory;
  final Duration _pollInterval;
  // A session's periodic re-read: injected so that tests see it stop instead
  // of waiting for it.
  final Timer Function(Duration interval, void Function(Timer) tick)
  _periodicTimer;
  final DateTime Function() _now;
  final Logger _logger;

  final ValueNotifier<Set<String>> _previewable = ValueNotifier(const {});

  // Per hash: when it was last checked, and with how many bytes.
  final Map<String, ({DateTime at, int completedBytes})> _checked = {};

  // An MP4's layout does not change once the first part has arrived: it is
  // read only once.
  final Map<String, Mp4Layout> _mp4Layouts = {};

  // Per hash: when its priority was last tried to be put back.
  final Map<String, DateTime> _restoreAttempts = {};

  bool _checking = false;
  ServedPreviewSession? _session;

  /// The hashes of the downloads that can already be previewed.
  ValueListenable<Set<String>> get previewable => _previewable;

  /// Like [onDownloads], from a list read as its syncer holds it: only a
  /// successful read says which downloads exist. An error or a loading state
  /// is not an empty list: passed as one, they emptied the previewable set
  /// and the MP4 layouts already read at every failed read.
  void onSyncedDownloads(SyncedValue<List<DownloadItem>> downloads) {
    if (downloads case SyncedData(:final value)) onDownloads(value);
  }

  /// The downloads list changed: check whether any has become previewable.
  /// Called by whoever holds the list, at every read.
  ///
  /// Only files still arriving and in a format we can read; one already ready
  /// is not re-read (complete parts do not go back), and neither is a stalled
  /// one — its bytes have not changed.
  void onDownloads(List<DownloadItem> downloads) {
    final current = {for (final item in downloads) item.hash};
    _checked.removeWhere((hash, _) => !current.contains(hash));
    _mp4Layouts.removeWhere((hash, _) => !current.contains(hash));
    _restoreAttempts.removeWhere((hash, _) => !current.contains(hash));
    final kept = _previewable.value.where(current.contains).toSet();
    if (kept.length != _previewable.value.length) _previewable.value = kept;
    final now = _now();
    _restorePriorities(downloads, now);
    if (_checking) return;
    final due = [
      for (final item in downloads)
        if (!item.isCompleted &&
            previewContainerOf(item.name) != null &&
            !_previewable.value.contains(item.hash) &&
            switch (_checked[item.hash]) {
              null => true,
              final last =>
                last.completedBytes != item.completedBytes &&
                    now.difference(last.at) >= previewCheckInterval,
            })
          item,
    ];
    if (due.isEmpty) return;
    for (final item in due) {
      _checked[item.hash] = (at: now, completedBytes: item.completedBytes);
    }
    _checking = true;
    unawaited(_check(due).whenComplete(() => _checking = false));
  }

  // At every list read, and so also the first after the engine started or
  // restarted and the one after a session closed: see
  // [priorityRestoresDue].
  void _restorePriorities(List<DownloadItem> downloads, DateTime now) {
    final due = priorityRestoresDue(
      downloads: downloads,
      sessionOpen: _session != null,
      lastAttempts: _restoreAttempts,
      now: now,
    );
    for (final hash in due) {
      _restoreAttempts[hash] = now;
      unawaited(_restorePriority(hash, defaultDownloadPriority));
    }
  }

  Future<void> _restorePriority(String hash, DownloadPriority priority) async {
    try {
      await _repository.setDownloadPriority(hash, priority);
    } on Object catch (error) {
      // The next list read tries again: the file is still at high.
      _logger.d('Preview: priority of $hash not restored: $error');
    }
  }

  // One at a time: on the loopback it takes milliseconds, and a burst of reads
  // at the first list would serve no purpose.
  Future<void> _check(List<DownloadItem> items) async {
    for (final item in items) {
      try {
        final detail = await _repository.fetchDownloadDetail(item.hash);
        final readiness = await _readinessOf(detail);
        if (readiness is PreviewReady) {
          _previewable.value = {..._previewable.value, item.hash};
        }
      } on Object catch (error) {
        // A file removed meanwhile, an engine restarting: the next list read
        // tries again.
        _logger.d('Preview: check of ${item.hash} failed: $error');
      }
    }
  }

  Future<PreviewReadiness> _readinessOf(DownloadDetail detail) async {
    final container = previewContainerOf(detail.name);
    final partZeroComplete =
        detail.parts.isNotEmpty &&
        detail.parts.first == DownloadPartState.complete;
    Mp4Layout? layout;
    if (container == PreviewContainer.mp4 &&
        partZeroComplete &&
        !detail.isCompleted) {
      layout = _mp4Layouts[detail.hash] ??= await _probeMp4(detail);
    }
    return previewReadiness(
      fileName: detail.name,
      sizeBytes: detail.sizeBytes,
      parts: detail.parts,
      completed: detail.isCompleted,
      mp4Layout: layout,
    );
  }

  Future<Mp4Layout> _probeMp4(DownloadDetail detail) async {
    final reader = await _files.open(detail);
    try {
      final head = await reader.read(0, partRange(0, detail.sizeBytes).length);
      return probeMp4(head, detail.sizeBytes);
    } finally {
      await reader.close();
    }
  }

  /// Opens the preview of download [hash]. A session already open is closed:
  /// one player at a time.
  ///
  /// On the same file the new one starts only once the close is done: the
  /// close puts the previous priority back, and landing after the new one's
  /// raise it left the watched file at `auto`.
  ServedPreviewSession open(String hash) {
    final previous = _session;
    final closing = previous?.close() ?? Future<void>.value();
    final session = ServedPreviewSession._(this, hash);
    _session = session;
    if (previous?.hash == hash) {
      // The number is taken now, as in [ServedPreviewSession.resume]: a
      // suspension or a close arriving during the wait changes it, and the
      // session no longer starts.
      final generation = session._generation;
      unawaited(
        closing.then((_) {
          if (generation == session._generation) return session._start();
        }),
      );
    } else {
      unawaited(closing);
      unawaited(session._start());
    }
    return session;
  }

  /// The app goes to the background: the open session is suspended, and
  /// starts again only with [PreviewSession.resume].
  void onAppPaused() {
    if (_session case final session?) unawaited(session._suspend());
  }
}

/// A preview session, as its user sees it. Whoever opens it closes it with
/// [close].
abstract interface class PreviewSession {
  ValueListenable<PreviewState> get state;

  /// Reopens a [PreviewPhase.suspended] session: a new address, the priority
  /// high again. In any other phase it does nothing.
  void resume();

  Future<void> close();
}

/// The real session: the loopback server and the periodic read of the parts,
/// while someone is watching.
class ServedPreviewSession implements PreviewSession, PreviewSource {
  ServedPreviewSession._(this._service, this.hash);

  final PreviewService _service;
  final String hash;

  final ValueNotifier<PreviewState> _state = ValueNotifier(
    PreviewState.opening,
  );
  final List<_Waiter> _waiters = [];

  PreviewStreamServer? _server;
  Timer? _poll;
  DownloadDetail? _detail;
  DownloadPriority? _priorityToRestore;
  bool _closed = false;

  // The last teardown (close, suspension, failure), which includes the earlier
  // ones and the PATCH to high in flight: [resume], [close] and reopening the
  // same file finish only after it, so that the priority it restores does not
  // land on top of the restarting session's high. Before, only the suspension
  // was awaited: a close after a failure returned while the failure's teardown
  // still had to put `auto` back.
  Future<void> _teardownDone = Future<void>.value();

  // The last start's PATCH to high, with the restore it does by itself if the
  // session was torn down meanwhile (see [_raisePriority]).
  Future<void> _raising = Future<void>.value();

  // Grows at every teardown (close, suspension, failure). An operation started
  // before and finished after — a read, a PATCH, the server's start — finds
  // the number changed and touches nothing more: that is how a failure stays a
  // failure even if a re-read in flight comes back fine afterwards.
  int _generation = 0;

  @override
  ValueListenable<PreviewState> get state => _state;

  P2pEngineRepository get _repository => _service._repository;

  Future<void> _start() async {
    final generation = _generation;
    bool stale() => _closed || generation != _generation;
    final DownloadDetail detail;
    try {
      detail = await _repository.fetchDownloadDetail(hash);
    } on NotFoundException {
      _fail(PreviewFailure.notFound, generation);
      return;
    } on Object catch (error) {
      _service._logger.w('Preview: detail of $hash not read: $error');
      _fail(PreviewFailure.unavailable, generation);
      return;
    }
    if (stale()) return;
    final container = previewContainerOf(detail.name);
    if (container == null) {
      _fail(PreviewFailure.unsupportedFormat, generation);
      return;
    }
    _detail = detail;
    _state.value = PreviewState(
      phase: PreviewPhase.opening,
      container: container,
      sizeBytes: detail.sizeBytes,
      duration: detail.media?.duration,
    );
    await _raisePriority(detail, generation);
    if (stale()) return;
    final server = _service._serverFactory();
    _server = server;
    final extension = detail.name.substring(detail.name.lastIndexOf('.') + 1);
    final Uri url;
    try {
      url = await server.start(this, extension: extension.toLowerCase());
    } on Object catch (error) {
      _service._logger.w('Preview: server not started: $error');
      _fail(PreviewFailure.unavailable, generation);
      return;
    }
    if (stale()) {
      // Torn down while the server was opening: the teardown stopped it before
      // it listened, so it must be stopped now.
      await server.stop();
      return;
    }
    _state.value = _state.value.copyWith(url: url);
    await _apply(detail, generation);
    if (stale()) return;
    _poll = _service._periodicTimer(
      _service._pollInterval,
      (_) => unawaited(_refresh()),
    );
  }

  // High during the session: more sources pick this file, and the missing
  // parts arrive sooner. Put back as it was when the session is torn down.
  // Kept in [_raising]: a teardown waits for it, or its restore would land
  // after a resume's raise.
  Future<void> _raisePriority(DownloadDetail detail, int generation) {
    final previous = detail.priority;
    if (detail.isCompleted ||
        previous == null ||
        previous == DownloadPriority.high) {
      return Future<void>.value();
    }
    return _raising = _raiseFrom(previous, generation);
  }

  Future<void> _raiseFrom(DownloadPriority previous, int generation) async {
    try {
      await _repository.setDownloadPriority(hash, DownloadPriority.high);
    } on Object catch (error) {
      // Without it the preview works anyway: it just arrives more slowly.
      _service._logger.d('Preview: priority not raised: $error');
      return;
    }
    if (_closed || generation != _generation) {
      // Torn down while the PATCH was in flight: whoever tore it down did not
      // know there was a priority to put back, and the file would stay high.
      await _service._restorePriority(hash, previous);
    } else {
      _priorityToRestore = previous;
    }
  }

  bool _refreshing = false;

  Future<void> _refresh() async {
    if (_closed || _refreshing) return;
    final generation = _generation;
    _refreshing = true;
    try {
      final detail = await _repository.fetchDownloadDetail(hash);
      await _apply(detail, generation);
    } on NotFoundException {
      // Cancelled while being watched: the file is gone.
      _fail(PreviewFailure.notFound, generation);
    } on Object catch (error) {
      // An engine restarting: the next read tries again, and the player waits.
      _service._logger.d('Preview: re-read of $hash failed: $error');
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _apply(DownloadDetail detail, int generation) async {
    if (_closed || generation != _generation) return;
    _detail = detail;
    final PreviewReadiness readiness;
    try {
      readiness = await _service._readinessOf(detail);
    } on PreviewFileUnavailable catch (error) {
      _service._logger.w('Preview: file of $hash not readable: $error');
      _fail(PreviewFailure.unavailable, generation);
      return;
    } on Object catch (error) {
      // Any other error reading the layout: from the start nobody caught it
      // (an unhandled error), and from the re-read it repeated every two
      // seconds forever. The same file gives the same error: it is a preview
      // that cannot be done.
      _service._logger.w('Preview: readiness of $hash not read: $error');
      _fail(PreviewFailure.unavailable, generation);
      return;
    }
    if (_closed || generation != _generation) return;
    final current = _state.value;
    final available = availableRanges(detail.parts, detail.sizeBytes);
    switch (readiness) {
      case PreviewReady(:final available):
        _state.value = current.copyWith(
          phase: PreviewPhase.ready,
          available: available,
          missingParts: const [],
        );
      case PreviewWaiting(:final missingParts):
        // Once started, the preview stays started: complete parts do not go
        // back, and the player already has what it needed.
        _state.value = current.phase == PreviewPhase.ready
            ? current.copyWith(available: available)
            : current.copyWith(
                phase: PreviewPhase.waiting,
                available: available,
                missingParts: missingParts,
              );
      case PreviewUnsupported():
        _fail(PreviewFailure.unsupportedFormat, generation);
        return;
    }
    _wakeWaiters();
  }

  // Final: tears everything down, and the changing [_generation] makes what
  // was in flight ignored. A re-read that comes back fine later does not
  // bring it back up. The address does not stay: the server stops, and
  // [PreviewState.url] exists only for a served session. `copyWith` does not
  // remove it, as in [_suspend].
  void _fail(PreviewFailure failure, int generation) {
    if (_closed || generation != _generation) return;
    final current = _state.value;
    _state.value = PreviewState(
      phase: PreviewPhase.failed,
      container: current.container,
      sizeBytes: current.sizeBytes,
      available: current.available,
      duration: current.duration,
      failure: failure,
    );
    unawaited(_teardown());
  }

  @override
  int get sizeBytes => _detail?.sizeBytes ?? 0;

  @override
  bool isAvailable(int offset) {
    final detail = _detail;
    if (detail == null || offset < 0 || offset >= detail.sizeBytes) {
      return false;
    }
    if (detail.isCompleted) return true;
    final index = offset ~/ ed2kPartSize;
    return index < detail.parts.length &&
        detail.parts[index] == DownloadPartState.complete;
  }

  @override
  int availableEnd(int offset) {
    final detail = _detail;
    if (detail == null || !isAvailable(offset)) return offset;
    if (detail.isCompleted) return detail.sizeBytes;
    var index = offset ~/ ed2kPartSize;
    while (index + 1 < detail.parts.length &&
        detail.parts[index + 1] == DownloadPartState.complete) {
      index++;
    }
    return partRange(index, detail.sizeBytes).end;
  }

  @override
  Future<void> waitFor(int offset, {required Future<void> cancel}) {
    if (isAvailable(offset)) return Future.value();
    // Without a server the session is torn down: no re-read would wake whoever
    // waits.
    if (_closed || _server == null) {
      return Future.error(StateError('session not served'));
    }
    final waiter = _Waiter(offset);
    _waiters.add(waiter);
    _showHeldPart();
    unawaited(
      cancel.then((_) {
        if (_waiters.remove(waiter)) {
          waiter.completer.completeError(StateError('player went away'));
          _showHeldPart();
        }
      }),
    );
    return waiter.completer.future;
  }

  /// The file, for one request. If it does not open, the detail is re-read
  /// once: a file that finishes moves from Temp to the destination folder,
  /// and the request can arrive between the move and the periodic re-read.
  @override
  Future<PreviewFileReader> openReader() async {
    final detail = _detail;
    if (detail == null) {
      throw const PreviewFileUnavailable('session not open');
    }
    try {
      return await _service._files.open(detail);
    } on PreviewFileUnavailable {
      final fresh = await _repository.fetchDownloadDetail(hash);
      if (fresh.directory == detail.directory &&
          fresh.partFileName == detail.partFileName &&
          fresh.name == detail.name) {
        rethrow;
      }
      if (!_closed) _detail = fresh;
      return _service._files.open(fresh);
    }
  }

  void _wakeWaiters() {
    final ready = _waiters.where((waiter) => isAvailable(waiter.offset));
    for (final waiter in ready.toList()) {
      _waiters.remove(waiter);
      waiter.completer.complete();
    }
    _showHeldPart();
  }

  void _showHeldPart() {
    if (_closed) return;
    final held = _waiters.isEmpty
        ? null
        : _waiters.first.offset ~/ ed2kPartSize;
    if (held != _state.value.heldPart) {
      _state.value = _state.value.copyWith(heldPart: () => held);
    }
  }

  // Stops the server and the re-read, releases the waiters, puts the priority
  // back. The priority is taken *before* waiting: a PATCH that finishes later
  // finds [_generation] changed and puts it back by itself (see
  // [_raisePriority]). It finishes only after the earlier teardowns and that
  // PATCH: see [_teardownDone].
  Future<void> _teardown() =>
      _teardownDone = _teardownAfter(_teardownDone, _raising);

  Future<void> _teardownAfter(
    Future<void> previous,
    Future<void> raising,
  ) async {
    _generation++;
    _poll?.cancel();
    _poll = null;
    final waiters = _waiters.toList();
    _waiters.clear();
    for (final waiter in waiters) {
      waiter.completer.completeError(StateError('session torn down'));
    }
    final server = _server;
    _server = null;
    final restore = _priorityToRestore;
    _priorityToRestore = null;
    await server?.stop();
    if (restore != null) await _service._restorePriority(hash, restore);
    await raising;
    await previous;
  }

  // The app in the background: nobody is watching, and there is no reason to
  // keep a server listening, the engine re-read every two seconds and the
  // file at high priority. The state changes before the teardown: whoever
  // listens stops the player before the server vanishes under it.
  Future<void> _suspend() async {
    final current = _state.value;
    if (_closed ||
        current.phase == PreviewPhase.failed ||
        current.phase == PreviewPhase.suspended) {
      return;
    }
    _state.value = PreviewState(
      phase: PreviewPhase.suspended,
      container: current.container,
      sizeBytes: current.sizeBytes,
      available: current.available,
      duration: current.duration,
    );
    await _teardown();
  }

  @override
  void resume() {
    final current = _state.value;
    if (_closed || current.phase != PreviewPhase.suspended) return;
    _state.value = PreviewState(
      phase: PreviewPhase.opening,
      container: current.container,
      sizeBytes: current.sizeBytes,
      available: current.available,
      duration: current.duration,
    );
    // Suspended or closed again during the wait: [_generation] changed and it
    // does not start again.
    final generation = _generation;
    unawaited(
      _teardownDone.then((_) {
        if (generation == _generation) return _start();
      }),
    );
  }

  /// Closes the session: stops the server and the periodic read, puts the
  /// priority back as it was. Returns once a teardown already in progress
  /// (from a failure, from a suspension) and the PATCH to high in flight have
  /// finished too.
  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    if (identical(_service._session, this)) _service._session = null;
    await _teardown();
  }
}

class _Waiter {
  _Waiter(this.offset);

  final int offset;
  final Completer<void> completer = Completer<void>();
}
