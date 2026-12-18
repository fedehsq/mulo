/// Test data for the domain models, and payloads as the server really sends
/// them.
///
/// The shapes come from amuleapi's upstream documentation, not from what the
/// client reads: earlier fixtures carried the fields the DTO expected, and so
/// hid exactly the fields the DTO got wrong.
library;

import '../mappers/search_result_mapper.dart';
import '../models/download_item.dart';
import '../models/ed2k_server.dart';
import '../models/engine_preferences.dart';
import '../models/engine_status.dart';
import '../models/search_result.dart';

/// `GET /api/v1/health`, the public probe: a ready engine by default.
Map<String, dynamic> healthPayload({
  bool ecConnected = true,
  bool snapshotReady = true,
}) => {
  'status': 'ok',
  'ec_connected': ecConnected,
  'snapshot_ready': snapshotReady,
};

/// `GET /api/v1/status` and `status_changed`: networks connected and open by
/// default.
Map<String, dynamic> statusPayload({
  bool ecConnected = true,
  String ed2kState = 'connected',
  bool highId = true,
  String kadState = 'connected',
  bool? firewalledTcp = false,
  String serverName = 'ed2k-rust',
}) {
  final ed2kUp = ed2kState == 'connected';
  final kadUp = kadState == 'connected';
  return {
    'ec_connected': ecConnected,
    'search_all_supported': true,
    'ed2k': {
      'state': ed2kState,
      'high_id': ed2kUp && highId,
      'user_id': ed2kUp ? 123456789 : 0,
      'public_ip': ed2kUp && highId ? '203.0.113.5' : null,
      'connected_since_at': ed2kUp ? 1751000000 : 0,
      'server_name': ed2kUp ? serverName : null,
      'server_ip': ed2kUp ? '85.17.116.222' : null,
      'server_port': ed2kUp ? 6082 : null,
      'network': {
        'user_count': ed2kUp ? 312000 : null,
        'file_count': ed2kUp ? 75000000 : null,
      },
    },
    'kad': {
      'state': kadState,
      'firewalled_tcp': kadUp ? firewalledTcp : null,
      'connected_since_at': kadUp ? 1751000000 : 0,
      'network': {
        'user_count': kadUp ? 5400000 : null,
        'file_count': kadUp ? 1400000000 : null,
        'node_count': kadUp ? 2400 : null,
      },
    },
    'speeds': {
      'download_speed_bytes_per_second': 1024,
      'upload_speed_bytes_per_second': 512,
      'download_overhead_bytes_per_second': 8700,
      'upload_overhead_bytes_per_second': 1100,
    },
    'disk': {'temp_free_bytes': 48318382080, 'incoming_free_bytes': null},
    'queue': {'waiting_upload_client_count': 12, 'download_source_count': 1843},
  };
}

/// One item of `GET /api/v1/downloads`.
Map<String, dynamic> downloadPayload({
  String hash = '551520eb1d4c2b09462c20ac911b0e9e',
  String name = 'ubuntu-plus-curl.zip',
  String status = 'downloading',
  num percent = 29.85,
}) => {
  'hash': hash,
  'name': name,
  'ed2k_link': 'ed2k://|file|$name|3825205248|$hash|/',
  'size_bytes': 3825205248,
  'completed_bytes': 1142000000,
  'transferred_bytes': 1102450000,
  'speed_bytes_per_second': 4500000,
  'status': status,
  'priority': 'normal',
  'priority_auto': true,
  'category_index': 0,
  'sources': {'total': 217, 'unavailable': 23, 'transferring': 8, 'a4af': 4},
  'progress': {'percent': percent},
  'kad_comment_lookup_running': false,
  'hashed_part_count': 0,
  'total_part_count': 394,
  'source_ecids': <int>[],
};

/// `GET /api/v1/downloads/{hash}`: the list row plus the detail fields.
/// [parts] has one letter per part: `#` complete, `.` arriving, `_` offered by
/// nobody. A `null` [partFileName] drops the key, as the daemon does for a
/// finished file.
Map<String, dynamic> downloadDetailPayload({
  String hash = '551520eb1d4c2b09462c20ac911b0e9e',
  String name = 'big_buck_bunny.mkv',
  String status = 'downloading',
  int sizeBytes = 3 * 9728000 + 1000,
  String parts = '#..#',
  String directory = '/data/amule/Temp',
  String? partFileName = '001.part',
  Map<String, dynamic>? media,
}) => {
  ...downloadPayload(hash: hash, name: name, status: status),
  'size_bytes': sizeBytes,
  'progress': {
    'percent': 50.0,
    'parts': [
      for (final letter in parts.split(''))
        {
          'state': switch (letter) {
            '#' => 'complete',
            '.' => 'pending',
            _ => 'unavailable',
          },
          'sources': 3,
        },
    ],
  },
  'directory': directory,
  'part_file_name': ?partFileName,
  'media': media,
  'last_seen_complete_at': null,
  'aich_hash': null,
};

/// `GET /api/v1/downloads`, with the pagination metadata.
Map<String, dynamic> downloadsPayload(List<Map<String, dynamic>> downloads) => {
  'downloads': downloads,
  'total': downloads.length,
  'offset': 0,
  'limit': 100,
};

/// `GET /api/v1/shared`, in the shape of the contract.
Map<String, dynamic> sharedPayload(List<Map<String, dynamic>> shared) => {
  'shared': shared,
  'total': shared.length,
  'offset': 0,
  'limit': 100,
};

/// One item of `GET /api/v1/shared`.
Map<String, dynamic> sharedFilePayload({
  String hash = '1a2b3c4d1a2b3c4d1a2b3c4d1a2b3c4d',
  String name = 'release-notes.txt',
  bool incomplete = false,
}) => {
  'hash': hash,
  'name': name,
  'ed2k_link': 'ed2k://|file|$name|3217|$hash|/',
  'size_bytes': 3217,
  'priority': 'normal',
  'priority_auto': false,
  'incomplete': incomplete,
  'sources': {'complete': 12},
  'uploaded_bytes_total': 314572800,
  'upload_speed_bytes_per_second': 0,
  'uploading_client_count': 0,
  'last_upload_at': null,
  'shared_since_at': 1699000000,
  'hashed_part_count': 0,
  'media': null,
};

/// One server of `GET /api/v1/servers`, with every field of the contract.
Map<String, dynamic> serverPayload({
  int ecid = 1,
  String name = 'eMule Server',
  int userCount = 312000,
  int fileCount = 75000000,
  String priority = 'normal',
  bool permanent = false,
}) => {
  'ecid': ecid,
  'name': name,
  'description': 'Public server',
  'software_version': null,
  'address': '203.0.113.5:4242',
  'ip': '203.0.113.5',
  'country_code': null,
  'port': 4242,
  'user_count': userCount,
  'max_user_count': 500000,
  'file_count': fileCount,
  'soft_file_limit': 0,
  'hard_file_limit': 0,
  'priority': priority,
  'ping_ms': 42,
  'failed_count': 0,
  'permanent': permanent,
  'tcp_flags': {'bitmask': 0},
  'udp_flags': {'bitmask': 0},
};

/// A domain eD2k server. By default it is not the one connected to: it
/// becomes so when the same address is passed to [anEngineStatus].
Ed2kServer anEd2kServer({
  int ecid = 1,
  String name = 'eMule Server',
  String address = '203.0.113.5:4242',
  int? userCount = 312000,
  int? fileCount = 75000000,
  int pingMs = 42,
  ServerPriority priority = ServerPriority.normal,
}) => Ed2kServer(
  ecid: ecid,
  name: name,
  address: address,
  userCount: userCount,
  fileCount: fileCount,
  pingMs: pingMs,
  priority: priority,
  isStatic: false,
);

/// `GET /api/v1/servers`, in the shape of the contract.
Map<String, dynamic> serversPayload(List<Map<String, dynamic>> servers) => {
  'servers': servers,
  'total': servers.length,
  'offset': 0,
  'limit': 1000000000,
};

/// One item of `GET /api/v1/search/{id}/results`.
Map<String, dynamic> searchResultPayload({
  String hash = '0123456789abcdef0123456789abcdef',
  String name = 'ubuntu-24.04-desktop-amd64.iso',
  int sizeBytes = 4800000000,
  String fileType = 'disc_image',
}) => {
  'hash': hash,
  'name': name,
  'size_bytes': sizeBytes,
  'sources': {'total': 42, 'complete': 39},
  'already_downloaded': false,
  'status': 'new',
  'file_type': fileType,
};

/// `GET /api/v1/search/{id}/results`.
Map<String, dynamic> searchResultsPayload(
  List<Map<String, dynamic>> results, {
  int searchId = 7,
  String query = 'ubuntu',
  String state = 'finished',
}) => {
  'results': results,
  'search_id': searchId,
  'query': query,
  'progress': {
    'state': state,
    'type': 'global',
    'kad_active': false,
    'percent': state == 'finished' ? 100 : 50,
  },
};

/// `GET /api/v1/preferences`, reduced to the sections the client reads. The
/// free-space threshold is in `files`, and the daemon starts from `1`.
Map<String, dynamic> preferencesPayload({
  int minFreeSpaceMebibytes = 1,
  int maxDownloadKibibytesPerSecond = 0,
  int maxUploadKibibytesPerSecond = 0,
  bool stopOnLowDiskSpace = true,
}) => {
  'connection': {
    'tcp_port': 4662,
    'udp_port': 4672,
    'max_download_kibibytes_per_second': maxDownloadKibibytesPerSecond,
    'max_upload_kibibytes_per_second': maxUploadKibibytesPerSecond,
  },
  'directories': {
    'incoming_path': '/data/user/0/app/files/amule/Incoming',
    'temp_path': '/data/user/0/app/files/amule/Temp',
  },
  'files': {
    'stop_on_low_disk_space': stopOnLowDiskSpace,
    'min_free_space_mebibytes': minFreeSpaceMebibytes,
  },
  'security': {'protocol_obfuscation_enabled': true},
};

DownloadItem aDownload({
  String hash = '551520eb1d4c2b09462c20ac911b0e9e',
  String name = 'ubuntu-plus-curl.zip',
  DownloadStatus status = DownloadStatus.downloading,
  int sizeBytes = 3825205248,
  int completedBytes = 1142000000,
  int speedBytesPerSecond = 0,
  int progressPercent = 30,
  int totalSources = 217,
  int unavailableSources = 23,
  double? averageSpeedBytesPerSecond,
  bool canClearFromList = false,
  DownloadPriority? priority,
}) => DownloadItem(
  hash: hash,
  name: name,
  sizeBytes: sizeBytes,
  completedBytes: completedBytes,
  speedBytesPerSecond: speedBytesPerSecond,
  status: status,
  progressPercent: progressPercent,
  totalSources: totalSources,
  transferringSources: 8,
  unavailableSources: unavailableSources,
  averageSpeedBytesPerSecond: averageSpeedBytesPerSecond,
  canClearFromList: canClearFromList,
  priority: priority,
);

SearchResultItem aSearchResult({
  String hash = '0123456789abcdef0123456789abcdef',
  String name = 'ubuntu-24.04-desktop-amd64.iso',
  SearchResultStatus status = SearchResultStatus.fresh,
  bool alreadyDownloaded = false,
  int sizeBytes = 4800000000,
  int totalSources = 42,
  int completeSources = 39,
  // The engine's token, not the enum: it goes through the real mapper, so a
  // UI test also sees what a token the client does not know turns into.
  String fileType = 'disc_image',
}) => SearchResultItem(
  hash: hash,
  name: name,
  sizeBytes: sizeBytes,
  totalSources: totalSources,
  completeSources: completeSources,
  fileType: searchResultFileTypeFromWire(fileType),
  alreadyDownloaded: alreadyDownloaded,
  status: status,
);

SearchSession aSearchSession({
  int searchId = 7,
  String query = 'ubuntu',
  bool isRunning = false,
  List<SearchResultItem> results = const [],
}) => SearchSession(
  searchId: searchId,
  query: query,
  isRunning: isRunning,
  progressPercent: isRunning ? 50 : 100,
  results: results,
);

/// The domain status matching [statusPayload], built without the mapper: for
/// tests of the services and of the screens.
EngineStatus anEngineStatus({
  bool ecConnected = true,
  Ed2kConnectionState ed2kState = Ed2kConnectionState.connected,
  bool highId = true,
  KadConnectionState kadState = KadConnectionState.connected,
  bool? firewalledTcp = false,
  int? tempFreeBytes,
  String? serverAddress,
}) => EngineStatus(
  ecConnected: ecConnected,
  searchAllSupported: true,
  ed2k: Ed2kConnectionStatus(
    state: ed2kState,
    highId: highId,
    serverAddress: serverAddress,
  ),
  kad: KadConnectionStatus(state: kadState, firewalledTcp: firewalledTcp),
  downloadSpeedBytesPerSecond: 1024,
  uploadSpeedBytesPerSecond: 512,
  tempFreeBytes: tempFreeBytes,
);

/// Engine preferences with the engine's usual ports and no speed limit, for
/// tests of the services and of the screens: each test names only the fields
/// it looks at.
EnginePreferences anEnginePreferences({
  int tcpPort = 4662,
  int udpPort = 4672,
  int maxDownloadKibps = 0,
  int maxUploadKibps = 0,
  String incomingPath = '/in',
  String tempPath = '/tmp',
  bool obfuscationEnabled = true,
  int minFreeSpaceMib = 5120,
  bool stopsOnLowDiskSpace = true,
}) => EnginePreferences(
  tcpPort: tcpPort,
  udpPort: udpPort,
  maxDownloadKibps: maxDownloadKibps,
  maxUploadKibps: maxUploadKibps,
  incomingPath: incomingPath,
  tempPath: tempPath,
  obfuscationEnabled: obfuscationEnabled,
  minFreeSpaceMib: minFreeSpaceMib,
  stopsOnLowDiskSpace: stopsOnLowDiskSpace,
);
