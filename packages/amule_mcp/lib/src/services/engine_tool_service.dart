import 'dart:async';

import 'package:amule_api/amule_api.dart';
import 'package:dio/dio.dart';
import 'package:logger/logger.dart';

import '../repositories/macos_keychain_password_repository.dart';
import 'mcp_tool_exception.dart';
import 'search_wait.dart';

/// An eD2k hash: 32 hexadecimal digits.
final RegExp ed2kHashPattern = RegExp(r'^[0-9a-fA-F]{32}$');

/// Which downloads to list. [DownloadsFilter.active] is everything not
/// finished: paused, stopped and failed included.
enum DownloadsFilter { all, active, completed }

/// What `download_search_result` did.
enum DownloadStartOutcome {
  /// Requested from the engine now.
  started,

  /// It was already among the downloads in progress: not added again.
  alreadyDownloading,

  /// It was already among the finished downloads: not added again.
  alreadyDownloaded,
}

/// What `remove_download` did.
enum RemovalOutcome {
  /// An unfinished download, cancelled: the partial data is deleted.
  cancelled,

  /// A finished one the engine does not share, removed from the list: the
  /// file stays where it is.
  clearedFromList,
}

/// What the tools do on the engine, one workflow per tool.
///
/// Each workflow first waits for the engine ([_ensureReady]), then goes
/// through `amule_api`'s services as the app does, with the same rules: the
/// space before downloading, the anti-fake filter on the results, a finished
/// file that is not deleted without its copy. No `ServerPriorityService` and
/// no `onStatus`: the app writes the servers' priorities, and two writers
/// would contradict each other.
class EngineToolService {
  EngineToolService({
    required this._repository,
    required this._sync,
    required this._search,
    required this._ensureReady,
    required this._renewCredentials,
    Logger? logger,
  }) : _logger = logger ?? silentLogger();

  final P2pEngineRepository _repository;
  final EngineSyncService _sync;
  final SearchService _search;

  /// Returns when the engine answers; throws [McpToolException] otherwise.
  final Future<void> Function() _ensureReady;

  /// Forgets the password read and the wait after the refusal: the next
  /// request logs in again with the password read again.
  final void Function() _renewCredentials;
  final Logger _logger;

  // The password was rejected even after reading it again: every other login
  // would fail, and five in a minute block the address for five minutes for
  // the app too (docs/vendor/amule.md, "Login limiter").
  bool _passwordMismatch = false;

  // Calls go through one at a time. `EngineSyncService` drops a read
  // superseded by a newer one, and the state the first call read afterwards
  // was "loading": three `engine_status` at once gave two false
  // `engine_unavailable`. And with the wrong password every parallel call
  // reset the interceptor's wait and logged in again: rejected logins must be
  // two per process, not two per call.
  Future<void>? _queue;

  Future<EngineStatus> engineStatus() => _run(() async {
    await _sync.refreshStatus();
    return _current(_sync.status.value);
  });

  /// Searches [query] and waits at most [wait] for the search to finish.
  Future<SearchState> search({
    required String query,
    required SearchFileType fileType,
    required Duration wait,
  }) {
    final trimmed = query.trim();
    return _run(
      check: () {
        if (trimmed.isEmpty) {
          throw const McpToolException(
            McpErrorCode.invalidArgument,
            'The query is empty.',
          );
        }
        if (isDownloadLink(trimmed)) {
          throw const McpToolException(
            McpErrorCode.invalidArgument,
            'This is a download link, not a search: use add_download_link.',
          );
        }
      },
      () async {
        await _sync.refreshStatus();
        final status = _current(_sync.status.value);
        await _search.submit(
          SearchRequest(
            query: trimmed,
            scope: searchScopeFor(
              searchAllSupported: status.searchAllSupported,
            ),
            fileType: fileType,
          ),
        );
        return _settled(await waitForSearch(_search.state, wait));
      },
    );
  }

  /// The current search, read again.
  Future<SearchState> searchResults() => _run(() async {
    await _search.refresh();
    return _settled(_search.state.value);
  });

  /// Downloads the result [hash] of the current search, unless it is already
  /// among the downloads: the agent read "started" for a file already queued
  /// too.
  Future<({SearchResultItem item, DownloadStartOutcome outcome})>
  downloadSearchResult(
    String hash,
  ) => _run(check: () => _checkHash(hash), () async {
    final current = _search.state.value;
    final item = switch (current) {
      SearchShowing(:final session) =>
        session.results
            .where((result) => result.hash.toLowerCase() == hash.toLowerCase())
            .firstOrNull,
      _ => null,
    };
    if (item == null) {
      throw const McpToolException(
        McpErrorCode.notFound,
        'No result with this hash in the current search: search again.',
      );
    }
    if (current case SearchShowing(phase: SearchPhase.closed)) {
      throw const McpToolException(
        McpErrorCode.notFound,
        'The engine closed this search: search again.',
      );
    }
    // Space is checked on status and queue read now, as the app does.
    await Future.wait([_sync.refreshStatus(), _sync.refreshDownloads()]);
    // The list just read, not the result's `status`: that is read again only
    // when the search changes (like `downloadButtonStateFor` in the app).
    // A list that cannot be read skips the check, like the space: better a
    // duplicate the engine ignores than a download refused for nothing.
    final wanted = hash.toLowerCase();
    final listed = _sync.downloads.value.valueOrNull
        ?.where((download) => download.hash.toLowerCase() == wanted)
        .firstOrNull;
    // Requested and accepted, but not listed yet: it is already on its way.
    if (listed == null && _sync.requestedDownloads.value.contains(wanted)) {
      return (item: item, outcome: DownloadStartOutcome.alreadyDownloading);
    }
    if (listed != null) {
      return (
        item: item,
        outcome: listed.isCompleted
            ? DownloadStartOutcome.alreadyDownloaded
            : DownloadStartOutcome.alreadyDownloading,
      );
    }
    await _sync.downloadSearchResult(item);
    return (item: item, outcome: DownloadStartOutcome.started);
  });

  /// Adds an `ed2k://` or `magnet:` link.
  Future<void> addDownloadLink(String link) {
    final trimmed = link.trim();
    return _run(
      check: () {
        if (!isDownloadLink(trimmed)) {
          throw const McpToolException(
            McpErrorCode.invalidArgument,
            'Only ed2k:// and magnet: links are accepted.',
          );
        }
      },
      () => _sync.startLinkDownload(trimmed),
    );
  }

  Future<List<DownloadItem>> listDownloads(DownloadsFilter filter) =>
      _run(() async {
        await _sync.refreshDownloads();
        final items = _current(_sync.downloads.value);
        return switch (filter) {
          DownloadsFilter.all => items,
          DownloadsFilter.active => [
            for (final item in items)
              if (!item.isCompleted) item,
          ],
          DownloadsFilter.completed => [
            for (final item in items)
              if (item.isCompleted) item,
          ],
        };
      });

  Future<DownloadItem> pauseDownload(String hash) =>
      _run(check: () => _checkHash(hash), () async {
        final item = await _listed(hash);
        if (!item.canPause) {
          throw McpToolException(
            McpErrorCode.notAllowed,
            'This download cannot be paused while ${item.status.name}.',
          );
        }
        final paused = await _repository.pauseDownload(item.hash);
        await _sync.refreshDownloads();
        return paused;
      });

  Future<DownloadItem> resumeDownload(String hash) =>
      _run(check: () => _checkHash(hash), () async {
        final item = await _listed(hash);
        if (!item.canResume) {
          throw McpToolException(
            McpErrorCode.notAllowed,
            'This download cannot be resumed while ${item.status.name}.',
          );
        }
        final resumed = await _repository.resumeDownload(item.hash);
        await _sync.refreshDownloads();
        return resumed;
      });

  /// Cancels a download in progress, or removes from the list a completed one
  /// the engine does not share. A finished, shared file stays: deleting it
  /// means checking the copy, and only the app knows about that. It is refused
  /// by `EngineSyncService`, which without `confirmExported` never deletes the
  /// original unless it is passed `deletesOnlyCopy`, and here it is not
  /// (`ExportNotConfirmedException`).
  ///
  /// The outcome is chosen as `EngineSyncService.removeDownload` chooses it:
  /// an unfinished one is cancelled, a finished one that can be cleared is
  /// removed from the list, and the rest throws before returning.
  Future<({DownloadItem item, RemovalOutcome outcome})> removeDownload(
    String hash,
  ) => _run(check: () => _checkHash(hash), () async {
    final item = await _listed(hash);
    if (!item.isCompleted && !item.canCancel) {
      throw McpToolException(
        McpErrorCode.notAllowed,
        'This download cannot be cancelled while ${item.status.name}.',
      );
    }
    await _sync.removeDownload(item);
    return (
      item: item,
      outcome: item.isCompleted
          ? RemovalOutcome.clearedFromList
          : RemovalOutcome.cancelled,
    );
  });

  Future<EnginePreferences> preferences() => _run(_repository.fetchPreferences);

  /// Writes [preset]'s limits; `changed` says whether they were different
  /// before.
  Future<({EnginePreferences preferences, bool changed})> setSpeedProfile(
    SpeedProfilePreset preset,
  ) => _run(() async {
    final before = await _repository.fetchPreferences();
    final limits = speedLimitsOf(preset);
    final preferences = await _repository.updateBandwidthLimits(
      maxDownloadKibps: limits.downKibps,
      maxUploadKibps: limits.upKibps,
    );
    return (
      preferences: preferences,
      changed:
          before.maxDownloadKibps != limits.downKibps ||
          before.maxUploadKibps != limits.upKibps,
    );
  });

  /// Writes the low-disk-space stop; `changed` says whether it was different
  /// before.
  Future<({EnginePreferences preferences, bool changed})> setStopOnLowDiskSpace(
    bool enabled,
  ) => _run(() async {
    final before = await _repository.fetchPreferences();
    final preferences = await _repository.setStopOnLowDiskSpace(enabled);
    return (
      preferences: preferences,
      changed: before.stopsOnLowDiskSpace != enabled,
    );
  });

  Future<ReconnectOutcome> reconnectNetworks() => _run(_sync.reconnectNetworks);

  // --- Helpers ------------------------------------------------------------

  /// The engine ready, then [action]. A rejected login is retried once, with
  /// the password read again: the app may have regenerated it (a reset
  /// keychain). Rejected again, the server stops trying.
  ///
  /// [check] validates the arguments first, before the queue and before the
  /// engine is waited for: an empty query or an `https://` link would
  /// otherwise open the app and wait up to a minute and a half to be told
  /// `invalid_argument`.
  Future<T> _run<T>(Future<T> Function() action, {void Function()? check}) {
    try {
      check?.call();
    } on McpToolException catch (error) {
      return Future.error(error);
    }
    final previous = _queue;
    final result = previous == null
        ? _runNow(action)
        : previous.then((_) => _runNow(action));
    _queue = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<T> _runNow<T>(Future<T> Function() action) async {
    if (_passwordMismatch) throw _mismatch;
    await _ensureReady();
    try {
      try {
        return await action();
      } on UnauthorizedException {
        _logger.w('Password rejected: reading it again and retrying once');
        _renewCredentials();
        try {
          return await action();
        } on UnauthorizedException {
          _passwordMismatch = true;
          throw _mismatch;
        }
      }
    } on UnexpectedException catch (error) {
      throw _keychainFailureIn(error) ?? error;
    }
  }

  // The password is read inside the interceptor, which wraps each of its
  // errors in a `DioException` of type `unknown`: the repository translates it
  // into `UnexpectedException`, and the agent read "unexpected" for a denied
  // keychain or a consent never given. The `TimeoutException` in there is the
  // wait for the password (`passwordTimeout`): HTTP calls time out as a
  // `DioException`, not like this.
  McpToolException? _keychainFailureIn(UnexpectedException error) {
    final cause = error.cause;
    if (cause is! DioException) return null;
    return switch (cause.error) {
      KeychainException(:final message) => McpToolException(
        McpErrorCode.keychainUnavailable,
        message,
      ),
      TimeoutException() => const McpToolException(
        McpErrorCode.keychainUnavailable,
        'The engine password was not read in time: on macOS, allow the '
        'keychain read when asked; on Windows, run this server as the user '
        'who runs the app. Then try again.',
      ),
      _ => null,
    };
  }

  static const McpToolException _mismatch = McpToolException(
    McpErrorCode.passwordMismatch,
    'The engine rejects the password this server read. Restart the MCP '
    'server (and allow the keychain read) after the app has started the '
    'engine once.',
  );

  // The hash was checked by `_run`'s `check`, before the engine was awaited.
  Future<DownloadItem> _listed(String hash) async {
    await _sync.refreshDownloads();
    final wanted = hash.toLowerCase();
    final item = _current(
      _sync.downloads.value,
    ).where((item) => item.hash.toLowerCase() == wanted).firstOrNull;
    if (item == null) {
      throw const McpToolException(
        McpErrorCode.notFound,
        'No download with this hash: list the downloads again.',
      );
    }
    return item;
  }

  void _checkHash(String hash) {
    if (!ed2kHashPattern.hasMatch(hash)) {
      throw const McpToolException(
        McpErrorCode.invalidArgument,
        'A hash is 32 hexadecimal digits.',
      );
    }
  }

  // The service is not started (no stream: each tool reads when it needs
  // to), so a failed read is a failure at once, never a "starting".
  T _current<T>(SyncedValue<T> value) => switch (value) {
    SyncedData<T>(:final value) => value,
    SyncedFailure<T>(:final error) => throw error,
    SyncedLoading<T>() => throw const NetworkException(
      'The engine did not answer',
    ),
  };

  // A failed search comes back as an error, not as a state: the agent must
  // know why.
  SearchState _settled(SearchState state) {
    if (state case SearchFailed(:final error)) throw error;
    return state;
  }
}
