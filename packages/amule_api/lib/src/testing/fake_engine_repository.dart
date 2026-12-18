import 'dart:async';

import '../exceptions/amule_exception.dart';
import '../models/download_detail.dart';
import '../models/download_item.dart';
import '../models/ed2k_server.dart';
import '../models/engine_event.dart';
import '../models/engine_health.dart';
import '../models/engine_preferences.dart';
import '../models/engine_status.dart';
import '../models/search_result.dart';
import '../models/search_state.dart';
import '../models/shared_file_target.dart';
import '../repositories/amule_repository.dart';

import 'fixtures.dart';

/// The services' collaborator, faked by hand: the surface is small, and every
/// test must be able to decide what the engine answers and to look at what it
/// was asked.
class FakeEngineRepository implements P2pEngineRepository {
  /// The answer of [fetchHealth]; an [AmuleException] is thrown.
  Object healthAnswer = const EngineHealth(
    ecConnected: true,
    snapshotReady: true,
  );
  int healthReads = 0;

  /// The answer of [fetchStatus]; an [AmuleException] is thrown.
  Object statusAnswer = anEngineStatus();

  /// The answer of [fetchDownloads]; an [AmuleException] is thrown.
  Object downloadsAnswer = const <DownloadItem>[];

  /// The answer of [fetchCompletedShared]; an [AmuleException] is thrown.
  Object sharedAnswer = const <DownloadItem>[];

  /// The answers of [fetchDownloadDetail], by hash; an [AmuleException] is
  /// thrown, and a missing hash is a `404`.
  final Map<String, Object> detailAnswers = {};
  int detailReads = 0;

  /// When set, the commands throw it.
  AmuleException? commandFailure;

  /// The next `search_id` the engine assigns.
  int nextSearchId = 7;

  /// When set, [startSearch] throws it.
  AmuleException? searchStartFailure;

  /// An answer of [startSearch] driven by the test, to make it arrive late.
  Future<int> Function(String query)? onStartSearch;

  /// An answer of [fetchSearchResults] driven by the test; without it, a
  /// finished search with [searchResults].
  Future<SearchSession> Function(int searchId)? onReadSearch;

  List<SearchResultItem> searchResults = const [];

  final List<String> startedSearches = [];
  final List<int> searchReads = [];
  final List<SearchFileType> searchReadTypes = [];
  final List<int> closedSearches = [];

  final List<NetworkSelection> connectCalls = [];
  final List<String> commands = [];
  int statusReads = 0;
  int downloadsReads = 0;
  int sharedReads = 0;

  /// One controller per opening of the stream, in order.
  final List<StreamController<EngineEventFrame>> streams = [];
  final List<String?> lastEventIds = [];

  @override
  Stream<EngineEventFrame> watchEvents({String? lastEventId}) {
    lastEventIds.add(lastEventId);
    final controller = StreamController<EngineEventFrame>();
    streams.add(controller);
    return controller.stream;
  }

  @override
  Future<EngineHealth> fetchHealth() async {
    healthReads += 1;
    final answer = healthAnswer;
    if (answer is AmuleException) throw answer;
    return answer as EngineHealth;
  }

  @override
  Future<EngineStatus> fetchStatus() async {
    statusReads += 1;
    final answer = statusAnswer;
    if (answer is AmuleException) throw answer;
    return answer as EngineStatus;
  }

  /// When set, [fetchDownloads] waits for it to complete, and answers with
  /// [downloadsAnswer] as it was when the read started: for a read in flight
  /// while the engine changes.
  Completer<void>? downloadsGate;

  @override
  Future<List<DownloadItem>> fetchDownloads() async {
    downloadsReads += 1;
    final answer = downloadsAnswer;
    await downloadsGate?.future;
    if (answer is AmuleException) throw answer;
    return answer as List<DownloadItem>;
  }

  @override
  Future<List<DownloadItem>> fetchCompletedShared() async {
    sharedReads += 1;
    final answer = sharedAnswer;
    if (answer is AmuleException) throw answer;
    return answer as List<DownloadItem>;
  }

  Future<void> _command(String name) async {
    commands.add(name);
    final failure = commandFailure;
    if (failure != null) throw failure;
  }

  @override
  Future<void> connectNetworks({
    NetworkSelection network = NetworkSelection.both,
  }) async {
    connectCalls.add(network);
    final failure = commandFailure;
    if (failure != null) throw failure;
  }

  /// The hashes [startSearchResultDownload] refuses, each with its own error:
  /// for a start of several files that only partly succeeds.
  final Map<String, AmuleException> searchDownloadFailures = {};

  @override
  Future<void> startSearchResultDownload(String hash) async {
    await _command('search:$hash');
    final failure = searchDownloadFailures[hash];
    if (failure != null) throw failure;
  }

  @override
  Future<void> startDownloadFromLinks(List<String> links) =>
      _command('links:${links.join(',')}');

  @override
  Future<DownloadItem> pauseDownload(String hash) async {
    await _command('pause:$hash');
    return aDownload(hash: hash, status: DownloadStatus.paused);
  }

  @override
  Future<DownloadItem> resumeDownload(String hash) async {
    await _command('resume:$hash');
    return aDownload(hash: hash);
  }

  @override
  Future<void> cancelDownload(String hash) => _command('cancel:$hash');

  @override
  Future<void> clearCompletedDownload(String hash) => _command('clear:$hash');

  @override
  Future<DownloadDetail> fetchDownloadDetail(String hash) async {
    detailReads += 1;
    final answer =
        detailAnswers[hash] ?? const NotFoundException('unknown download');
    if (answer is AmuleException) throw answer;
    return answer as DownloadDetail;
  }

  /// When set, [setDownloadPriority] waits for it to complete: to close a
  /// preview while the write is in flight.
  Completer<void>? downloadPriorityGate;

  @override
  Future<void> setDownloadPriority(
    String hash,
    DownloadPriority priority,
  ) async {
    commands.add('priority:$hash:${priority.name}');
    await downloadPriorityGate?.future;
    if (commandFailure case final failure?) throw failure;
  }

  @override
  Future<int> startSearch({
    required String query,
    SearchScope scope = SearchScope.global,
    SearchFileType fileType = SearchFileType.any,
  }) async {
    startedSearches.add(query);
    final failure = searchStartFailure;
    if (failure != null) throw failure;
    final answer = onStartSearch;
    if (answer != null) return answer(query);
    return nextSearchId++;
  }

  @override
  Future<SearchSession> fetchSearchResults(
    int searchId, {
    SearchFileType fileType = SearchFileType.any,
  }) async {
    searchReads.add(searchId);
    searchReadTypes.add(fileType);
    final answer = onReadSearch;
    if (answer != null) return answer(searchId);
    return aSearchSession(searchId: searchId, results: searchResults);
  }

  @override
  Future<void> closeSearch(int searchId) async {
    closedSearches.add(searchId);
  }

  /// The answer of [fetchSharedFileTarget]; an [AmuleException] is thrown.
  Object sharedTargetAnswer = const SharedFileTarget(
    ecid: 3,
    name: 'file.iso',
    directory: '/in',
    incomplete: false,
  );

  @override
  Future<SharedFileTarget> fetchSharedFileTarget(String hash) async {
    commands.add('target:$hash');
    return switch (sharedTargetAnswer) {
      final AmuleException error => throw error,
      final SharedFileTarget target => target,
      final other => throw StateError('$other'),
    };
  }

  /// The confirmation body received by the last deletion.
  SharedFileTarget? deletedTarget;

  @override
  Future<void> deleteSharedFile(String hash, SharedFileTarget target) async {
    if (commandFailure case final failure?) throw failure;
    commands.add('delete:$hash');
    deletedTarget = target;
  }

  /// The answer of [fetchPreferences]; without it, the engine gives none.
  EnginePreferences? preferencesAnswer;

  @override
  Future<EnginePreferences> fetchPreferences() async =>
      preferencesAnswer ?? (throw const NetworkException('no answer'));

  /// The bandwidth limits written, `(download, upload)` in KiB/s, in order.
  final List<(int, int)> bandwidthWrites = [];

  @override
  Future<EnginePreferences> updateBandwidthLimits({
    required int maxDownloadKibps,
    required int maxUploadKibps,
  }) async {
    bandwidthWrites.add((maxDownloadKibps, maxUploadKibps));
    final current = preferencesAnswer!;
    final next = EnginePreferences(
      tcpPort: current.tcpPort,
      udpPort: current.udpPort,
      maxDownloadKibps: maxDownloadKibps,
      maxUploadKibps: maxUploadKibps,
      incomingPath: current.incomingPath,
      tempPath: current.tempPath,
      obfuscationEnabled: current.obfuscationEnabled,
      minFreeSpaceMib: current.minFreeSpaceMib,
      stopsOnLowDiskSpace: current.stopsOnLowDiskSpace,
    );
    preferencesAnswer = next;
    return next;
  }

  /// The writes of the stop on low disk space, in order.
  final List<bool> diskStopWrites = [];

  /// When set, [setStopOnLowDiskSpace] waits for it to complete: to look at
  /// the state while the write is in progress.
  Completer<void>? diskStopGate;

  /// When set, [setStopOnLowDiskSpace] throws it.
  AmuleException? diskStopFailure;

  @override
  Future<EnginePreferences> setStopOnLowDiskSpace(bool enabled) async {
    diskStopWrites.add(enabled);
    await diskStopGate?.future;
    if (diskStopFailure case final failure?) throw failure;
    final next = preferencesAnswer!.withStopsOnLowDiskSpace(enabled);
    preferencesAnswer = next;
    return next;
  }

  /// The answer of [listServers]; anything that is not a list is thrown.
  Object serversAnswer = const <Ed2kServer>[];

  /// When set, [setServerPriority] throws it.
  AmuleException? priorityFailure;

  int serversReads = 0;

  /// The priorities written, in order: `ecid` and level.
  final List<(int, ServerPriority)> priorityWrites = [];

  @override
  Future<List<Ed2kServer>> listServers() async {
    serversReads += 1;
    final answer = serversAnswer;
    if (answer is! List<Ed2kServer>) throw answer;
    return answer;
  }

  @override
  Future<void> addServer({required String address, String? name}) =>
      _command('addServer:$address:${name ?? ''}');

  @override
  Future<void> connectToServer(int ecid) => _command('connectServer:$ecid');

  @override
  Future<void> removeServer(int ecid) => _command('removeServer:$ecid');

  @override
  Future<Ed2kServer> setServerPriority(
    int ecid,
    ServerPriority priority,
  ) async {
    if (priorityFailure case final failure?) throw failure;
    priorityWrites.add((ecid, priority));
    return anEd2kServer(ecid: ecid, priority: priority);
  }

  @override
  Future<void> updateServerList(String url) => _command('serverList:$url');

  @override
  Future<void> bootstrapKad(String ip, int port) =>
      _command('kadBootstrap:$ip:$port');

  @override
  Future<void> updateKadNodes(String url) => _command('kadNodes:$url');
}
