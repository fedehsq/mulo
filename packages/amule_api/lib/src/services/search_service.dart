import 'dart:async';

import 'package:logger/logger.dart';

import '../observable_value.dart';
import '../exceptions/amule_exception.dart';
import '../models/engine_event.dart';
import '../models/search_result.dart';
import '../models/search_state.dart';
import '../repositories/amule_repository.dart';
import 'silent_logger.dart';
import 'suspicious_search_results.dart';

/// How often the results are re-read while the engine is searching, even
/// without events: the stream may be down, and the outcome of a search must not
/// depend on it.
const Duration searchPollInterval = Duration(seconds: 2);

/// Past this, the service stops waiting. A Kad search lives 45 seconds, but a
/// global search goes server by server, and `all` lasts as long as the longer
/// of the two.
const Duration searchTimeout = Duration(minutes: 2);

/// A search sends one event per result: they are gathered into one read, or
/// fifty results would become fifty reads of the whole list.
const Duration searchCoalesceWindow = Duration(milliseconds: 500);

// A search just created can read as `idle` and empty until the daemon gets
// round to it: calling it finished would show «no results» to someone who has
// just asked.
const Duration _startupGrace = Duration(seconds: 5);

/// Owns the search: starting it, reading it, when to stop and what to retry.
///
/// It is pure Dart, and receives the engine's events from `EngineSyncService`
/// through [onEngineEvent]. UI state mirrors [state].
///
/// With [filterSuspicious] set to `false` the results arrive as the engine
/// gives them, without the anti-fake filter, and `filteredFakeCount` stays 0.
/// [isSuspicious] replaces the filter's rules: it defaults to
/// [isSuspiciousSearchResult], which a caller that only wants to change one
/// rule can call from its own.
///
/// `searchTimeout` (2 minutes by default) is how long to wait for a search the
/// engine still reports as running, before calling it finished.
class SearchService {
  SearchService({
    required this._repository,
    this._filterSuspicious = true,
    this._isSuspicious = isSuspiciousSearchResult,
    // Same name as the constant: the default is resolved in the file's
    // scope, not the parameters'.
    Duration searchTimeout = searchTimeout,
    Logger? logger,
  }) : assert(
         searchTimeout > Duration.zero,
         'a search must be allowed to last',
       ),
       _timeout = searchTimeout,
       _logger = logger ?? silentLogger();

  final P2pEngineRepository _repository;
  final bool _filterSuspicious;
  final SuspiciousResultTest _isSuspicious;
  final Duration _timeout;
  final Logger _logger;

  final MutableObservableValue<SearchState> _state = MutableObservableValue(
    const SearchIdle(),
  );

  ObservableValue<SearchState> get state => _state;

  SearchRequest? _request;
  int? _activeId;

  // Each `submit` opens a new one: whatever comes back from the previous one
  // is discarded.
  int _generation = 0;
  bool _reading = false;
  Completer<void>? _readAgain;
  bool _everRead = false;
  bool _expired = false;
  bool _graceOver = false;
  bool _disposed = false;
  bool _held = false;
  AmuleException? _lastError;

  Timer? _pollTimer;
  Timer? _deadlineTimer;
  Timer? _graceTimer;
  Timer? _coalesceTimer;

  /// The engine is stopped on purpose: no reads on a closed port. The deadline
  /// keeps running, so the search does not stay «running» forever, and on
  /// resume the one still alive is read again.
  void setHeld(bool held) {
    if (_disposed || held == _held) return;
    _held = held;
    if (!held && _pollTimer != null) unawaited(_read());
  }

  /// Starts a search in place of the current one, which is closed.
  Future<void> submit(SearchRequest request) async {
    if (_disposed) return;
    if (request.query.trim().isEmpty) return;

    final previous = _activeId;
    _resetForNewSearch();
    final generation = _generation;
    _request = request;
    _state.value = SearchStarting(request);
    if (previous != null) unawaited(_closeQuietly(previous));

    final int searchId;
    try {
      searchId = await _repository.startSearch(
        query: request.query,
        scope: request.scope,
        fileType: request.fileType,
      );
    } on AmuleException catch (error) {
      if (_isStale(generation)) return;
      _state.value = SearchFailed(request, error);
      return;
    }
    if (_isStale(generation)) {
      // Another one was asked for meanwhile: nobody will look at this one.
      unawaited(_closeQuietly(searchId));
      return;
    }

    _activeId = searchId;
    _state.value = SearchShowing(
      SearchSession(
        searchId: searchId,
        query: request.query,
        isRunning: true,
        progressPercent: 0,
        results: const [],
        fileType: request.fileType,
      ),
      SearchPhase.running,
    );
    _startWatching();
    _graceTimer = Timer(_startupGrace, () => _graceOver = true);
    await _read();
  }

  /// Submits the last request again: after a failure or a close.
  Future<void> retry() async {
    final request = _request;
    if (request != null) await submit(request);
  }

  /// Re-reads the results now, if there is a search to read.
  Future<void> refresh() => _read();

  /// Receives from the event stream what concerns the search.
  void onEngineEvent(EngineEvent event) {
    if (_disposed) return;
    switch (event) {
      case EngineSearchClosedEvent(:final searchId):
        if (searchId == _activeId) _markClosed();
      case EngineSearchUpdatedEvent(:final searchId):
        // Without an id it is read anyway: at worst one read too many. With
        // another id it is the previous search, and must not touch the
        // spinner.
        if (_activeId != null && (searchId == null || searchId == _activeId)) {
          _coalesceTimer ??= Timer(searchCoalesceWindow, () {
            _coalesceTimer = null;
            unawaited(_read());
          });
        }
      case EngineResyncEvent():
        // Lost events do not come back: only a read sets things right.
        unawaited(_read());
      case EngineStreamOpenedEvent() ||
          EngineStatusChangedEvent() ||
          EngineDownloadsUpdatedEvent():
        break;
    }
  }

  void dispose() {
    _disposed = true;
    _generation += 1;
    _releaseQueuedRead();
    _cancelTimers();
    _state.dispose();
  }

  // --- Reads --------------------------------------------------------------

  // One at a time: a caller asking while one is in flight gets another right
  // after it, because the one in flight may already be stale. And it waits for
  // that one: whoever has just downloaded a result must find it queued, and
  // the read started before their command could not know that.
  Future<void> _read() async {
    final searchId = _activeId;
    if (searchId == null || _held) return;
    if (_reading) {
      return (_readAgain ??= Completer<void>()).future;
    }
    final generation = _generation;
    _reading = true;
    try {
      final read = await _repository.fetchSearchResults(
        searchId,
        fileType: _request?.fileType ?? SearchFileType.any,
      );
      final session = _filterSuspicious
          ? withoutSuspiciousResults(read, isSuspicious: _isSuspicious)
          : read;
      if (_isStale(generation) || session.searchId != _activeId) return;
      _everRead = true;
      _lastError = null;
      _apply(session);
    } on NotFoundException {
      if (!_isStale(generation) && searchId == _activeId) _markClosed();
    } on AmuleException catch (error) {
      if (_isStale(generation)) return;
      // A transient failure does not touch what is shown: the list stays, and
      // the next round tries again. If it does not recover, the deadline
      // decides.
      _lastError = error;
      _logger.d('Reading the search results failed', error: error);
    } finally {
      if (!_isStale(generation)) {
        _reading = false;
        final again = _readAgain;
        _readAgain = null;
        again?.complete(_read());
      }
    }
  }

  void _apply(SearchSession session) {
    final stillRunning =
        !_expired &&
        (session.isRunning || (session.results.isEmpty && !_graceOver));
    if (stillRunning) {
      _startWatching();
    } else {
      _stopWatching();
    }
    _state.value = SearchShowing(
      _withRunning(session, stillRunning),
      stillRunning ? SearchPhase.running : SearchPhase.finished,
    );
  }

  SearchSession _withRunning(SearchSession session, bool isRunning) =>
      SearchSession(
        searchId: session.searchId,
        query: session.query,
        isRunning: isRunning,
        progressPercent: session.progressPercent,
        results: session.results,
        filteredFakeCount: session.filteredFakeCount,
        fileType: session.fileType,
      );

  // --- Wait ---------------------------------------------------------------

  void _startWatching() {
    _pollTimer ??= Timer.periodic(
      searchPollInterval,
      (_) => unawaited(_read()),
    );
    _deadlineTimer ??= Timer(_timeout, _onDeadline);
  }

  void _stopWatching() {
    _pollTimer?.cancel();
    _pollTimer = null;
    _deadlineTimer?.cancel();
    _deadlineTimer = null;
    _graceTimer?.cancel();
    _graceTimer = null;
    _graceOver = true;
  }

  void _onDeadline() {
    _deadlineTimer = null;
    _expired = true;
    _stopWatching();
    final request = _request;
    if (!_everRead && request != null) {
      // The engine accepted it and then never answered again: an empty list
      // would say «no results», which nobody knows. It is closed on the daemon
      // too: nobody will read it again, and there it would keep holding a
      // slot.
      final abandoned = _activeId;
      _activeId = null;
      if (abandoned != null) unawaited(_closeQuietly(abandoned));
      _state.value = SearchFailed(
        request,
        _lastError ?? const NetworkException('The search does not answer'),
      );
      return;
    }
    final current = _state.value;
    if (current is SearchShowing) {
      _state.value = SearchShowing(
        _withRunning(current.session, false),
        SearchPhase.finished,
      );
    }
  }

  void _markClosed() {
    _activeId = null;
    _stopWatching();
    _coalesceTimer?.cancel();
    _coalesceTimer = null;
    final current = _state.value;
    if (current is SearchShowing) {
      _state.value = SearchShowing(
        _withRunning(current.session, false),
        SearchPhase.closed,
      );
    }
  }

  // --- Helpers -----------------------------------------------------------

  bool _isStale(int generation) => _disposed || generation != _generation;

  void _resetForNewSearch() {
    _generation += 1;
    _cancelTimers();
    _activeId = null;
    _reading = false;
    _releaseQueuedRead();
    _everRead = false;
    _expired = false;
    _graceOver = false;
    _lastError = null;
  }

  // The queued read will never happen (a new search, the service disposed):
  // whoever awaits it must not hang.
  void _releaseQueuedRead() {
    _readAgain?.complete();
    _readAgain = null;
  }

  void _cancelTimers() {
    _stopWatching();
    _coalesceTimer?.cancel();
    _coalesceTimer = null;
  }

  // Freeing the slot is a courtesy: if it fails, the daemon recycles searches
  // on its own.
  Future<void> _closeQuietly(int searchId) async {
    try {
      await _repository.closeSearch(searchId);
    } on AmuleException catch (error) {
      _logger.d('Closing search $searchId failed', error: error);
    }
  }
}
