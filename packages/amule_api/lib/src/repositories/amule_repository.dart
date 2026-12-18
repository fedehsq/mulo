import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:logger/logger.dart';

import '../api/amule_api_client.dart';
import '../api/amule_dtos.dart';
import '../exceptions/amule_exception.dart';
import '../mappers/download_detail_mapper.dart';
import '../mappers/download_item_mapper.dart';
import '../mappers/ed2k_server_mapper.dart';
import '../mappers/engine_event_mapper.dart';
import '../mappers/engine_health_mapper.dart';
import '../mappers/engine_preferences_mapper.dart';
import '../mappers/engine_status_mapper.dart';
import '../mappers/search_result_mapper.dart';
import '../mappers/shared_file_target_mapper.dart';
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
import '../services/silent_logger.dart';
import 'transport_errors.dart';

// "The whole collection" has to be asked for explicitly: without it you get the
// first 100 rows (docs/vendor/amule.md), and `status=all` uses them up
// quickly — an active download could vanish from the list.
const int _wholeCollection = 1000000000;

// The daemon sorts before cutting to `searchResultsWindow`.
const String _searchResultsSort = 'sources.total';

// The filter loses nothing else: these are the only events the client listens
// to, and `resync` arrives anyway (docs/vendor/amule.md).
const String _eventChannels = 'status,downloads,search';

// Until the headers arrive no other limit applies: `receiveTimeout` is off for
// the stream, and a hung daemon would keep it open forever.
const Duration _streamHeadersLimit = Duration(seconds: 20);

// The daemon sends a heartbeat every 15 seconds (docs/vendor/amule.md): three
// silences in a row mean the connection died without saying so.
const Duration _streamSilenceLimit = Duration(seconds: 45);

/// The abstract contract of the P2P engine, independent of the implementation
/// underneath (`amuleapi` REST/SSE, etc.).
///
/// The services depend on this interface, not on [AmuleRepository]: it is
/// their seam, and what a test fake implements.
abstract interface class P2pEngineRepository {
  Future<EngineHealth> fetchHealth();
  Future<EngineStatus> fetchStatus();
  Future<void> connectNetworks({
    NetworkSelection network = NetworkSelection.both,
  });
  Future<int> startSearch({
    required String query,
    SearchScope scope = SearchScope.global,
    SearchFileType fileType = SearchFileType.any,
  });
  Future<SearchSession> fetchSearchResults(
    int searchId, {
    SearchFileType fileType = SearchFileType.any,
  });
  Future<void> closeSearch(int searchId);
  Future<void> startSearchResultDownload(String hash);
  Future<void> startDownloadFromLinks(List<String> links);
  Future<List<DownloadItem>> fetchDownloads();
  Future<List<DownloadItem>> fetchCompletedShared();
  Future<DownloadItem> pauseDownload(String hash);
  Future<DownloadItem> resumeDownload(String hash);
  Future<void> cancelDownload(String hash);
  Future<void> clearCompletedDownload(String hash);
  Future<DownloadDetail> fetchDownloadDetail(String hash);
  Future<void> setDownloadPriority(String hash, DownloadPriority priority);
  Future<SharedFileTarget> fetchSharedFileTarget(String hash);
  Future<void> deleteSharedFile(String hash, SharedFileTarget target);
  Future<EnginePreferences> fetchPreferences();
  Future<EnginePreferences> updateBandwidthLimits({
    required int maxDownloadKibps,
    required int maxUploadKibps,
  });
  Future<EnginePreferences> setStopOnLowDiskSpace(bool enabled);
  Future<List<Ed2kServer>> listServers();
  Future<void> addServer({required String address, String? name});
  Future<void> connectToServer(int ecid);
  Future<void> removeServer(int ecid);
  Future<Ed2kServer> setServerPriority(int ecid, ServerPriority priority);
  Future<void> updateServerList(String url);
  Future<void> bootstrapKad(String ip, int port);
  Future<void> updateKadNodes(String url);
  Stream<EngineEventFrame> watchEvents({String? lastEventId});
}

/// The network repository for the local `amuleapi` daemon.
///
/// Maps the DTOs to domain models and turns every transport exception into an
/// [AmuleException] subtype.
class AmuleRepository implements P2pEngineRepository {
  AmuleRepository({required this.apiClient, required this.dio, Logger? logger})
    : _logger = logger ?? silentLogger();

  final AmuleApiClient apiClient;

  /// The event stream does not go through the generated client: without this
  /// [watchEvents] would have no way to open it.
  final Dio dio;
  final Logger _logger;

  /// Reads the engine's health probe, which needs no login: you can wait for an
  /// engine that is starting before you have its password.
  @override
  Future<EngineHealth> fetchHealth() async {
    try {
      return engineHealthFromDto(await apiClient.getHealth());
    } catch (error, stackTrace) {
      throw translateException(error, stackTrace, logger: _logger);
    }
  }

  /// Reads the current state of the eD2k and Kad connections.
  @override
  Future<EngineStatus> fetchStatus() async {
    try {
      final dto = await apiClient.getStatus();
      return engineStatusFromDto(dto);
    } catch (error, stackTrace) {
      throw translateException(error, stackTrace, logger: _logger);
    }
  }

  /// Asks the engine to connect to eD2k, Kad or both.
  @override
  Future<void> connectNetworks({
    NetworkSelection network = NetworkSelection.both,
  }) async {
    try {
      await apiClient.connectNetworks(
        NetworkConnectRequestDto(network: networkSelectionToWire(network)),
      );
    } catch (error, stackTrace) {
      throw translateException(error, stackTrace, logger: _logger);
    }
  }

  /// Starts a new search on the P2P engine and returns its `searchId`.
  @override
  Future<int> startSearch({
    required String query,
    SearchScope scope = SearchScope.global,
    SearchFileType fileType = SearchFileType.any,
  }) async {
    try {
      final dto = await apiClient.startSearch(
        StartSearchRequestDto(
          query: query.trim(),
          type: searchScopeToWire(scope),
          fileType: searchFileTypeToWire(fileType),
        ),
      );
      return dto.searchId;
    } catch (error, stackTrace) {
      throw translateException(error, stackTrace, logger: _logger);
    }
  }

  /// Reads the progress and the current results of search [searchId].
  @override
  Future<SearchSession> fetchSearchResults(
    int searchId, {
    SearchFileType fileType = SearchFileType.any,
  }) async {
    try {
      final dto = await apiClient.getSearchResults(
        searchId,
        limit: searchResultsWindow,
        sort: _searchResultsSort,
        order: 'desc',
      );
      return searchSessionFromDto(dto, fileType: fileType);
    } catch (error, stackTrace) {
      throw translateException(error, stackTrace, logger: _logger);
    }
  }

  /// Stops the search and frees its slot: the daemon keeps about twenty.
  @override
  Future<void> closeSearch(int searchId) async {
    try {
      await apiClient.deleteSearch(searchId);
    } catch (error, stackTrace) {
      throw translateException(error, stackTrace, logger: _logger);
    }
  }

  /// Starts downloading a file from the search results by its [hash].
  @override
  Future<void> startSearchResultDownload(String hash) async {
    try {
      await apiClient.downloadSearchResult(hash, const <String, dynamic>{});
    } catch (error, stackTrace) {
      throw translateException(error, stackTrace, logger: _logger);
    }
  }

  /// Starts one or more downloads from `ed2k://` or `magnet:` links.
  @override
  Future<void> startDownloadFromLinks(List<String> links) async {
    final cleaned = links
        .map((link) => link.trim())
        .where((link) => link.isNotEmpty)
        .toList(growable: false);
    if (cleaned.isEmpty) return;

    try {
      _throwIfRejected(
        await apiClient.addDownloadLinks(
          AddDownloadLinksRequestDto(links: cleaned),
        ),
      );
    } catch (error, stackTrace) {
      throw translateException(error, stackTrace, logger: _logger);
    }
  }

  /// Reads the list of transfers, in progress or completed.
  @override
  Future<List<DownloadItem>> fetchDownloads() async {
    try {
      // Without `all` the daemon leaves out the completed ones, which then
      // vanished from the list.
      final dto = await apiClient.getDownloads('all', limit: _wholeCollection);
      return downloadItemsFromDto(dto);
    } catch (error, stackTrace) {
      throw translateException(error, stackTrace, logger: _logger);
    }
  }

  /// Reads the finished files among the shared ones.
  ///
  /// The completed entries of `/downloads` live in memory and are lost when the
  /// engine restarts; these are not. With no other shared folder configured,
  /// amuled shares only the one downloads finish in, so no file of another
  /// origin shows up here.
  @override
  Future<List<DownloadItem>> fetchCompletedShared() async {
    try {
      final dto = await apiClient.getShared(limit: _wholeCollection);
      return completedDownloadsFromSharedDto(dto);
    } catch (error, stackTrace) {
      throw translateException(error, stackTrace, logger: _logger);
    }
  }

  /// Reads the current identity of a shared file, which a deletion must
  /// confirm.
  @override
  Future<SharedFileTarget> fetchSharedFileTarget(String hash) async {
    try {
      return sharedFileTargetFromDto(await apiClient.getSharedFile(hash));
    } catch (error, stackTrace) {
      throw translateException(error, stackTrace, logger: _logger);
    }
  }

  /// Deletes the engine's own copy of a shared file from the disk, and the file
  /// stops being shared. The hash is not added to the cancelled files: it can
  /// be downloaded again.
  @override
  Future<void> deleteSharedFile(String hash, SharedFileTarget target) async {
    try {
      await apiClient.deleteSharedFile(hash, deleteRequestFromTarget(target));
    } catch (error, stackTrace) {
      throw translateException(error, stackTrace, logger: _logger);
    }
  }

  /// Pauses an active download.
  @override
  Future<DownloadItem> pauseDownload(String hash) async {
    try {
      final dto = await apiClient.updateDownload(
        hash,
        const DownloadActionRequestDto(action: 'pause'),
      );
      return downloadItemFromDto(dto);
    } catch (error, stackTrace) {
      throw translateException(error, stackTrace, logger: _logger);
    }
  }

  /// Resumes a paused download.
  @override
  Future<DownloadItem> resumeDownload(String hash) async {
    try {
      final dto = await apiClient.updateDownload(
        hash,
        const DownloadActionRequestDto(action: 'resume'),
      );
      return downloadItemFromDto(dto);
    } catch (error, stackTrace) {
      throw translateException(error, stackTrace, logger: _logger);
    }
  }

  /// Reads a download's detail: its parts, and where it sits on the disk.
  @override
  Future<DownloadDetail> fetchDownloadDetail(String hash) async {
    try {
      return downloadDetailFromDto(await apiClient.getDownload(hash));
    } catch (error, stackTrace) {
      throw translateException(error, stackTrace, logger: _logger);
    }
  }

  /// Changes a download's priority.
  @override
  Future<void> setDownloadPriority(
    String hash,
    DownloadPriority priority,
  ) async {
    try {
      await apiClient.updateDownload(
        hash,
        DownloadActionRequestDto(priority: downloadPriorityToWire(priority)),
      );
    } catch (error, stackTrace) {
      throw translateException(error, stackTrace, logger: _logger);
    }
  }

  /// Cancels and removes a download that is not completed yet.
  @override
  Future<void> cancelDownload(String hash) async {
    try {
      await apiClient.deleteDownload(hash, const <String, dynamic>{});
    } catch (error, stackTrace) {
      throw translateException(error, stackTrace, logger: _logger);
    }
  }

  /// Removes a completed download from the list, leaving the file on disk.
  ///
  /// The body with `hash` is not optional: without it the daemon clears **all**
  /// the completed downloads, and the X on one row emptied the whole list.
  @override
  Future<void> clearCompletedDownload(String hash) async {
    try {
      _throwIfRejected(
        await apiClient.clearCompletedDownloads(<String, dynamic>{
          'hash': hash,
        }),
      );
    } catch (error, stackTrace) {
      throw translateException(error, stackTrace, logger: _logger);
    }
  }

  /// Reads the daemon's current settings (`/api/v1/preferences`).
  @override
  Future<EnginePreferences> fetchPreferences() async {
    try {
      final dto = await apiClient.getPreferences();
      return enginePreferencesFromDto(dto);
    } catch (error, stackTrace) {
      throw translateException(error, stackTrace, logger: _logger);
    }
  }

  /// Updates the download and upload bandwidth limits, in KiB/s (`0` =
  /// unlimited).
  @override
  Future<EnginePreferences> updateBandwidthLimits({
    required int maxDownloadKibps,
    required int maxUploadKibps,
  }) async {
    try {
      final dto = await apiClient.updatePreferences(
        UpdatePreferencesRequestDto(
          connection: UpdateConnectionPreferencesDto(
            maxDownloadKibibytesPerSecond: maxDownloadKibps,
            maxUploadKibibytesPerSecond: maxUploadKibps,
          ),
        ),
      );
      return enginePreferencesFromDto(dto);
    } catch (error, stackTrace) {
      throw translateException(error, stackTrace, logger: _logger);
    }
  }

  /// Turns on or off stopping the downloads below the free-space threshold
  /// (`files.stop_on_low_disk_space`); the threshold stays as it is.
  @override
  Future<EnginePreferences> setStopOnLowDiskSpace(bool enabled) async {
    try {
      final dto = await apiClient.updatePreferences(
        UpdatePreferencesRequestDto(
          files: UpdateFilesPreferencesDto(stopOnLowDiskSpace: enabled),
        ),
      );
      return enginePreferencesFromDto(dto);
    } catch (error, stackTrace) {
      throw translateException(error, stackTrace, logger: _logger);
    }
  }

  /// Reads the whole list of eD2k servers amuled knows.
  @override
  Future<List<Ed2kServer>> listServers() async {
    try {
      final dto = await apiClient.getServers(limit: _wholeCollection);
      return ed2kServersFromDto(dto);
    } catch (error, stackTrace) {
      throw translateException(error, stackTrace, logger: _logger);
    }
  }

  /// Adds a server, [address] in the form `host:port`.
  ///
  /// The daemon does not return the server it created: it shows up when
  /// [listServers] is read again.
  @override
  Future<void> addServer({required String address, String? name}) async {
    try {
      await apiClient.addServer(
        AddServerRequestDto(address: address, name: name),
      );
    } catch (error, stackTrace) {
      throw translateException(error, stackTrace, logger: _logger);
    }
  }

  /// Asks amuled to leave the current server and connect to [ecid].
  ///
  /// The `202` only says the request was accepted: the outcome arrives on
  /// `/status` and on the stream.
  @override
  Future<void> connectToServer(int ecid) async {
    try {
      await apiClient.connectToServer(ecid);
    } catch (error, stackTrace) {
      throw translateException(error, stackTrace, logger: _logger);
    }
  }

  /// Removes a server from the list. The daemon refuses the one it is connected
  /// to (`amuled_rejected`): disconnect from it first.
  @override
  Future<void> removeServer(int ecid) async {
    try {
      await apiClient.deleteServer(ecid);
    } catch (error, stackTrace) {
      throw translateException(error, stackTrace, logger: _logger);
    }
  }

  /// Changes a server's priority and returns the server as it is now.
  @override
  Future<Ed2kServer> setServerPriority(
    int ecid,
    ServerPriority priority,
  ) async {
    try {
      final dto = await apiClient.updateServer(
        ecid,
        UpdateServerRequestDto(priority: serverPriorityToWire(priority)),
      );
      return ed2kServerFromDto(dto);
    } catch (error, stackTrace) {
      throw translateException(error, stackTrace, logger: _logger);
    }
  }

  /// Downloads a `server.met` from [url] and merges it into the list. The URL is
  /// not saved in the preferences; an update already in progress is a `409`.
  @override
  Future<void> updateServerList(String url) async {
    try {
      await apiClient.updateServerList(UpdateFromUrlRequestDto(url: url));
    } catch (error, stackTrace) {
      throw translateException(error, stackTrace, logger: _logger);
    }
  }

  /// Bootstraps Kad from a known node: [ip] as four octets, [port] UDP.
  ///
  /// The `202` says amuled accepted the request, not that the node answers.
  @override
  Future<void> bootstrapKad(String ip, int port) async {
    try {
      await apiClient.bootstrapKad(KadBootstrapRequestDto(ip: ip, port: port));
    } catch (error, stackTrace) {
      throw translateException(error, stackTrace, logger: _logger);
    }
  }

  /// Downloads a `nodes.dat` from [url] and rebuilds the list of Kad nodes.
  ///
  /// Unlike the servers' one, the URL stays in the preferences
  /// (`kad.update_url`), and once the download is done amuled stops and
  /// restarts Kad.
  @override
  Future<void> updateKadNodes(String url) async {
    try {
      await apiClient.updateKadNodes(UpdateFromUrlRequestDto(url: url));
    } catch (error, stackTrace) {
      throw translateException(error, stackTrace, logger: _logger);
    }
  }

  // A `207` answers like a success: the real outcome is in each item.
  // As for whole responses (`translateException`), only `amuled_rejected` is a
  // refusal by the engine: any other code is our own mistake, and calling it
  // "rejected" would hide it.
  void _throwIfRejected(BulkResultsResponseDto dto) {
    for (final item in dto.results) {
      if (item.ok) continue;
      final code = item.error?.code;
      final message = item.error?.message ?? 'Item rejected: ${item.id}';
      if (code == 'amuled_rejected') {
        throw EngineRejectedException(message, code: 'amuled_rejected');
      }
      throw UnexpectedException('$message (${code ?? 'no code'})');
    }
  }

  /// Opens the daemon's Server-Sent Events stream (`/api/v1/events`) and yields
  /// the messages as they arrive.
  ///
  /// A drop reaches the listener as an error or as the end of the stream: the
  /// listener decides whether and when to reopen, passing [lastEventId] back.
  @override
  Stream<EngineEventFrame> watchEvents({String? lastEventId}) async* {
    final cancel = CancelToken();
    try {
      final response = await dio
          .get<ResponseBody>(
            '/api/v1/events',
            queryParameters: const <String, dynamic>{
              'channels': _eventChannels,
            },
            cancelToken: cancel,
            options: Options(
              responseType: ResponseType.stream,
              receiveTimeout: Duration.zero,
              headers: <String, dynamic>{
                'Accept': 'text/event-stream',
                'Last-Event-ID': ?lastEventId,
              },
            ),
          )
          .timeout(
            _streamHeadersLimit,
            onTimeout: () {
              // Otherwise the request stays alive even after giving up on it.
              cancel.cancel('No response from the event stream');
              throw TimeoutException('The event stream is not answering');
            },
          );
      final body = response.data;
      if (body == null) return;

      yield const EngineEventFrame(event: EngineStreamOpenedEvent());

      // The decoder sits on the stream and not on each chunk: a multibyte
      // character can straddle two TCP chunks, and decoding them one by one
      // garbled the names with accents.
      final lines = body.stream
          .timeout(_streamSilenceLimit)
          .cast<List<int>>()
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter());

      String? currentId;
      String? currentEvent;
      final dataBuffer = StringBuffer();

      await for (final line in lines) {
        if (line.isEmpty) {
          if (currentEvent case final eventName?) {
            yield EngineEventFrame(
              id: currentId,
              event: _parseFrame(eventName, dataBuffer.toString().trim()),
            );
          }
          currentId = null;
          currentEvent = null;
          dataBuffer.clear();
          continue;
        }
        if (line.startsWith(':')) {
          continue;
        }
        if (line.startsWith('event:')) {
          currentEvent = line.substring('event:'.length).trim();
        } else if (line.startsWith('id:')) {
          currentId = line.substring('id:'.length).trim();
        } else if (line.startsWith('data:')) {
          if (dataBuffer.isNotEmpty) {
            dataBuffer.writeln();
          }
          dataBuffer.write(line.substring('data:'.length).trim());
        }
      }
    } catch (error, stackTrace) {
      throw translateException(error, stackTrace, logger: _logger);
    } finally {
      // A listener that stops listening while the headers are awaited ends the
      // generator at the first `yield`, and nobody reads the body: without
      // this the connection to the daemon stayed open.
      cancel.cancel();
    }
  }

  // An unreadable message is no reason to close the stream.
  EngineEvent? _parseFrame(String eventName, String rawData) {
    try {
      return parseSseEngineEvent(eventName, rawData);
    } on Object catch (error) {
      _logger.w('Unreadable $eventName event', error: error);
      return null;
    }
  }
}
