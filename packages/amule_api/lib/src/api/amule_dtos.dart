import 'package:json_annotation/json_annotation.dart';

part 'amule_dtos.g.dart';

/// Response of `GET /api/v1/health`, the public probe: `status` is not needed.
@JsonSerializable(fieldRename: FieldRename.snake)
class HealthResponseDto {
  const HealthResponseDto({required this.ecConnected, this.snapshotReady});

  factory HealthResponseDto.fromJson(Map<String, dynamic> json) =>
      _$HealthResponseDtoFromJson(json);

  final bool ecConnected;
  final bool? snapshotReady;

  Map<String, dynamic> toJson() => _$HealthResponseDtoToJson(this);
}

/// Response of `GET /api/v1/status`.
@JsonSerializable(fieldRename: FieldRename.snake)
class StatusResponseDto {
  const StatusResponseDto({
    required this.ecConnected,
    required this.searchAllSupported,
    required this.ed2k,
    required this.kad,
    required this.speeds,
    this.disk,
  });

  factory StatusResponseDto.fromJson(Map<String, dynamic> json) =>
      _$StatusResponseDtoFromJson(json);

  final bool ecConnected;
  final bool searchAllSupported;
  final Ed2kStatusDto ed2k;
  final KadStatusDto kad;
  final SpeedsStatusDto speeds;
  final DiskStatusDto? disk;

  Map<String, dynamic> toJson() => _$StatusResponseDtoToJson(this);
}

/// The `disk` section of `GET /api/v1/status`: `null` until the daemon has a
/// measurement, where `0` would mean a full disk.
@JsonSerializable(fieldRename: FieldRename.snake)
class DiskStatusDto {
  const DiskStatusDto({this.tempFreeBytes});

  factory DiskStatusDto.fromJson(Map<String, dynamic> json) =>
      _$DiskStatusDtoFromJson(json);

  final int? tempFreeBytes;

  Map<String, dynamic> toJson() => _$DiskStatusDtoToJson(this);
}

/// The `ed2k.network` section of `GET /api/v1/status`: all `null` while the
/// network is down.
@JsonSerializable(fieldRename: FieldRename.snake)
class Ed2kNetworkDto {
  const Ed2kNetworkDto({this.userCount, this.fileCount});

  factory Ed2kNetworkDto.fromJson(Map<String, dynamic> json) =>
      _$Ed2kNetworkDtoFromJson(json);

  final int? userCount;
  final int? fileCount;

  Map<String, dynamic> toJson() => _$Ed2kNetworkDtoToJson(this);
}

/// The `kad.network` section of `GET /api/v1/status`: all `null` while the
/// network is down.
@JsonSerializable(fieldRename: FieldRename.snake)
class KadNetworkDto {
  const KadNetworkDto({this.userCount, this.fileCount});

  factory KadNetworkDto.fromJson(Map<String, dynamic> json) =>
      _$KadNetworkDtoFromJson(json);

  final int? userCount;
  final int? fileCount;

  Map<String, dynamic> toJson() => _$KadNetworkDtoToJson(this);
}

/// The `ed2k` section of `GET /api/v1/status`.
@JsonSerializable(fieldRename: FieldRename.snake)
class Ed2kStatusDto {
  const Ed2kStatusDto({
    required this.state,
    required this.highId,
    this.serverName,
    this.serverIp,
    this.serverPort,
    this.network,
  });

  factory Ed2kStatusDto.fromJson(Map<String, dynamic> json) =>
      _$Ed2kStatusDtoFromJson(json);

  final String state;
  final bool highId;
  final String? serverName;
  final String? serverIp;
  final int? serverPort;
  final Ed2kNetworkDto? network;

  Map<String, dynamic> toJson() => _$Ed2kStatusDtoToJson(this);
}

/// The `kad` section of `GET /api/v1/status`.
@JsonSerializable(fieldRename: FieldRename.snake)
class KadStatusDto {
  const KadStatusDto({required this.state, this.firewalledTcp, this.network});

  factory KadStatusDto.fromJson(Map<String, dynamic> json) =>
      _$KadStatusDtoFromJson(json);

  final String state;
  final bool? firewalledTcp;
  final KadNetworkDto? network;

  Map<String, dynamic> toJson() => _$KadStatusDtoToJson(this);
}

/// The `speeds` section of `GET /api/v1/status`.
@JsonSerializable(fieldRename: FieldRename.snake)
class SpeedsStatusDto {
  const SpeedsStatusDto({
    required this.downloadSpeedBytesPerSecond,
    required this.uploadSpeedBytesPerSecond,
  });

  factory SpeedsStatusDto.fromJson(Map<String, dynamic> json) =>
      _$SpeedsStatusDtoFromJson(json);

  final int downloadSpeedBytesPerSecond;
  final int uploadSpeedBytesPerSecond;

  Map<String, dynamic> toJson() => _$SpeedsStatusDtoToJson(this);
}

/// Request body of `POST /api/v1/search`.
@JsonSerializable(fieldRename: FieldRename.snake, includeIfNull: false)
class StartSearchRequestDto {
  const StartSearchRequestDto({
    required this.query,
    required this.type,
    this.fileType,
  });

  factory StartSearchRequestDto.fromJson(Map<String, dynamic> json) =>
      _$StartSearchRequestDtoFromJson(json);

  final String query;
  final String type;
  final String? fileType;

  Map<String, dynamic> toJson() => _$StartSearchRequestDtoToJson(this);
}

/// Response of `POST /api/v1/search`.
@JsonSerializable(fieldRename: FieldRename.snake)
class SearchEntryDto {
  const SearchEntryDto({required this.searchId});

  factory SearchEntryDto.fromJson(Map<String, dynamic> json) =>
      _$SearchEntryDtoFromJson(json);

  final int searchId;

  Map<String, dynamic> toJson() => _$SearchEntryDtoToJson(this);
}

/// Response of `GET /api/v1/search/{id}/results`.
@JsonSerializable(fieldRename: FieldRename.snake)
class SearchResultsResponseDto {
  const SearchResultsResponseDto({
    required this.results,
    required this.searchId,
    required this.query,
    required this.progress,
  });

  factory SearchResultsResponseDto.fromJson(Map<String, dynamic> json) =>
      _$SearchResultsResponseDtoFromJson(json);

  final List<SearchResultItemDto> results;
  final int searchId;
  final String query;
  final SearchProgressDto progress;

  Map<String, dynamic> toJson() => _$SearchResultsResponseDtoToJson(this);
}

/// Search progress in `GET /api/v1/search/{id}/results`.
@JsonSerializable(fieldRename: FieldRename.snake)
class SearchProgressDto {
  const SearchProgressDto({required this.state, required this.percent});

  factory SearchProgressDto.fromJson(Map<String, dynamic> json) =>
      _$SearchProgressDtoFromJson(json);

  final String state;
  final int percent;

  Map<String, dynamic> toJson() => _$SearchProgressDtoToJson(this);
}

/// A single result in `GET /api/v1/search/{id}/results`.
@JsonSerializable(fieldRename: FieldRename.snake)
class SearchResultItemDto {
  const SearchResultItemDto({
    required this.hash,
    required this.name,
    required this.sizeBytes,
    required this.sources,
    required this.alreadyDownloaded,
    required this.status,
    required this.fileType,
  });

  factory SearchResultItemDto.fromJson(Map<String, dynamic> json) =>
      _$SearchResultItemDtoFromJson(json);

  final String hash;
  final String name;
  final int sizeBytes;
  final SearchSourcesDto sources;
  final bool alreadyDownloaded;
  final String status;
  final String fileType;

  Map<String, dynamic> toJson() => _$SearchResultItemDtoToJson(this);
}

/// Source counts of a search result.
@JsonSerializable(fieldRename: FieldRename.snake)
class SearchSourcesDto {
  const SearchSourcesDto({required this.total, required this.complete});

  factory SearchSourcesDto.fromJson(Map<String, dynamic> json) =>
      _$SearchSourcesDtoFromJson(json);

  final int total;
  final int complete;

  Map<String, dynamic> toJson() => _$SearchSourcesDtoToJson(this);
}

/// Response of `GET /api/v1/downloads`.
@JsonSerializable(fieldRename: FieldRename.snake)
class DownloadsResponseDto {
  const DownloadsResponseDto({required this.downloads});

  factory DownloadsResponseDto.fromJson(Map<String, dynamic> json) =>
      _$DownloadsResponseDtoFromJson(json);

  final List<DownloadItemDto> downloads;

  Map<String, dynamic> toJson() => _$DownloadsResponseDtoToJson(this);
}

/// A single transfer in `GET /api/v1/downloads` or
/// `PATCH /api/v1/downloads/{hash}`.
@JsonSerializable(fieldRename: FieldRename.snake)
class DownloadItemDto {
  const DownloadItemDto({
    required this.hash,
    required this.name,
    required this.sizeBytes,
    required this.completedBytes,
    required this.speedBytesPerSecond,
    required this.status,
    required this.sources,
    required this.progress,
    this.priority,
    this.priorityAuto,
  });

  factory DownloadItemDto.fromJson(Map<String, dynamic> json) =>
      _$DownloadItemDtoFromJson(json);

  final String hash;
  final String name;
  final int sizeBytes;
  final int completedBytes;
  final int speedBytesPerSecond;
  final String status;
  final DownloadSourcesDto sources;
  final DownloadProgressDto progress;
  final String? priority;
  final bool? priorityAuto;

  Map<String, dynamic> toJson() => _$DownloadItemDtoToJson(this);
}

/// Source counts of a download in progress.
@JsonSerializable(fieldRename: FieldRename.snake)
class DownloadSourcesDto {
  const DownloadSourcesDto({
    required this.total,
    required this.transferring,
    required this.unavailable,
  });

  factory DownloadSourcesDto.fromJson(Map<String, dynamic> json) =>
      _$DownloadSourcesDtoFromJson(json);

  final int total;
  final int transferring;
  final int unavailable;

  Map<String, dynamic> toJson() => _$DownloadSourcesDtoToJson(this);
}

/// Response of `GET /api/v1/shared`.
@JsonSerializable(fieldRename: FieldRename.snake)
class SharedFilesResponseDto {
  const SharedFilesResponseDto({required this.shared});

  factory SharedFilesResponseDto.fromJson(Map<String, dynamic> json) =>
      _$SharedFilesResponseDtoFromJson(json);

  final List<SharedFileDto> shared;

  Map<String, dynamic> toJson() => _$SharedFilesResponseDtoToJson(this);
}

/// A single file in `GET /api/v1/shared`, reduced to what the client reads.
@JsonSerializable(fieldRename: FieldRename.snake)
class SharedFileDto {
  const SharedFileDto({
    required this.hash,
    required this.name,
    required this.sizeBytes,
    required this.incomplete,
  });

  factory SharedFileDto.fromJson(Map<String, dynamic> json) =>
      _$SharedFileDtoFromJson(json);

  final String hash;
  final String name;
  final int sizeBytes;

  /// `true` for a file still downloading, which is of no interest here.
  final bool incomplete;

  Map<String, dynamic> toJson() => _$SharedFileDtoToJson(this);
}

/// `GET /api/v1/shared/{hash}`, reduced to the identity `DELETE` wants back.
@JsonSerializable(fieldRename: FieldRename.snake)
class SharedFileDetailDto {
  const SharedFileDetailDto({
    required this.ecid,
    required this.name,
    required this.directory,
    required this.incomplete,
  });

  factory SharedFileDetailDto.fromJson(Map<String, dynamic> json) =>
      _$SharedFileDetailDtoFromJson(json);

  final int ecid;
  final String name;
  final String directory;
  final bool incomplete;

  Map<String, dynamic> toJson() => _$SharedFileDetailDtoToJson(this);
}

/// Body of `DELETE /api/v1/shared/{hash}`.
@JsonSerializable(fieldRename: FieldRename.snake, explicitToJson: true)
class DeleteSharedFileRequestDto {
  const DeleteSharedFileRequestDto({required this.confirmedTarget});

  factory DeleteSharedFileRequestDto.fromJson(Map<String, dynamic> json) =>
      _$DeleteSharedFileRequestDtoFromJson(json);

  final SharedFileDetailDto confirmedTarget;

  Map<String, dynamic> toJson() => _$DeleteSharedFileRequestDtoToJson(this);
}

/// Progress percentage of a download.
@JsonSerializable(fieldRename: FieldRename.snake)
class DownloadProgressDto {
  const DownloadProgressDto({required this.percent});

  factory DownloadProgressDto.fromJson(Map<String, dynamic> json) =>
      _$DownloadProgressDtoFromJson(json);

  final num percent;

  Map<String, dynamic> toJson() => _$DownloadProgressDtoToJson(this);
}

/// Response of `GET /api/v1/downloads/{hash}`: the list row, plus the fields
/// only the detail carries. Only those the preview reads are declared here.
@JsonSerializable(fieldRename: FieldRename.snake)
class DownloadDetailDto {
  const DownloadDetailDto({
    required this.hash,
    required this.name,
    required this.sizeBytes,
    required this.status,
    required this.progress,
    required this.directory,
    this.partFileName,
    this.priority,
    this.priorityAuto,
    this.media,
  });

  factory DownloadDetailDto.fromJson(Map<String, dynamic> json) =>
      _$DownloadDetailDtoFromJson(json);

  final String hash;
  final String name;
  final int sizeBytes;
  final String status;
  final DownloadDetailProgressDto progress;

  /// The file's folder: Temp while it arrives, the destination folder once it
  /// is finished.
  final String directory;

  /// The name of the `.part` file in [directory] (`001.part`). Absent, not
  /// `null`, once the file is finished: a completed file has no part file.
  final String? partFileName;
  final String? priority;
  final bool? priorityAuto;

  /// `null` until amuled has probed the file (or when it is not a media file).
  final MediaInfoDto? media;

  Map<String, dynamic> toJson() => _$DownloadDetailDtoToJson(this);
}

/// The progress in a download's detail: with the parts.
@JsonSerializable(fieldRename: FieldRename.snake)
class DownloadDetailProgressDto {
  const DownloadDetailProgressDto({required this.percent, this.parts});

  factory DownloadDetailProgressDto.fromJson(Map<String, dynamic> json) =>
      _$DownloadDetailProgressDtoFromJson(json);

  final num percent;
  final List<DownloadPartDto>? parts;

  Map<String, dynamic> toJson() => _$DownloadDetailProgressDtoToJson(this);
}

/// One part (~9.28 MiB) of the file: `complete`, `pending` or `unavailable`.
@JsonSerializable(fieldRename: FieldRename.snake)
class DownloadPartDto {
  const DownloadPartDto({required this.state});

  factory DownloadPartDto.fromJson(Map<String, dynamic> json) =>
      _$DownloadPartDtoFromJson(json);

  final String state;

  Map<String, dynamic> toJson() => _$DownloadPartDtoToJson(this);
}

/// The audio/video metadata amuled has probed.
@JsonSerializable(fieldRename: FieldRename.snake)
class MediaInfoDto {
  const MediaInfoDto({this.durationSeconds, this.bitrateKilobitsPerSecond});

  factory MediaInfoDto.fromJson(Map<String, dynamic> json) =>
      _$MediaInfoDtoFromJson(json);

  final int? durationSeconds;
  final int? bitrateKilobitsPerSecond;

  Map<String, dynamic> toJson() => _$MediaInfoDtoToJson(this);
}

/// Request body of `PATCH /api/v1/downloads/{hash}`: a command (`pause`,
/// `resume`) or a priority (`low`, `normal`, `high`, `auto`). An absent field
/// is not sent (`include_if_null: false`, build.yaml), and to the daemon it
/// means "leave it alone".
@JsonSerializable(fieldRename: FieldRename.snake)
class DownloadActionRequestDto {
  const DownloadActionRequestDto({this.action, this.priority});

  factory DownloadActionRequestDto.fromJson(Map<String, dynamic> json) =>
      _$DownloadActionRequestDtoFromJson(json);

  final String? action;
  final String? priority;

  Map<String, dynamic> toJson() => _$DownloadActionRequestDtoToJson(this);
}

/// Request body of `POST /api/v1/downloads`, adding `ed2k://` or `magnet:`
/// links.
@JsonSerializable(fieldRename: FieldRename.snake)
class AddDownloadLinksRequestDto {
  const AddDownloadLinksRequestDto({required this.links});

  factory AddDownloadLinksRequestDto.fromJson(Map<String, dynamic> json) =>
      _$AddDownloadLinksRequestDtoFromJson(json);

  final List<String> links;

  Map<String, dynamic> toJson() => _$AddDownloadLinksRequestDtoToJson(this);
}

/// Request body of `POST /api/v1/networks/connect`.
@JsonSerializable(fieldRename: FieldRename.snake)
class NetworkConnectRequestDto {
  const NetworkConnectRequestDto({required this.network});

  factory NetworkConnectRequestDto.fromJson(Map<String, dynamic> json) =>
      _$NetworkConnectRequestDtoFromJson(json);

  final String network;

  Map<String, dynamic> toJson() => _$NetworkConnectRequestDtoToJson(this);
}

/// Response of `GET /api/v1/preferences` and `PATCH /api/v1/preferences`.
@JsonSerializable(fieldRename: FieldRename.snake)
class PreferencesResponseDto {
  const PreferencesResponseDto({
    required this.connection,
    required this.directories,
    required this.files,
    required this.security,
  });

  factory PreferencesResponseDto.fromJson(Map<String, dynamic> json) =>
      _$PreferencesResponseDtoFromJson(json);

  final ConnectionPreferencesDto connection;
  final DirectoriesPreferencesDto directories;
  final FilesPreferencesDto files;
  final SecurityPreferencesDto security;

  Map<String, dynamic> toJson() => _$PreferencesResponseDtoToJson(this);
}

/// The `connection` section of `/api/v1/preferences`.
@JsonSerializable(fieldRename: FieldRename.snake)
class ConnectionPreferencesDto {
  const ConnectionPreferencesDto({
    required this.tcpPort,
    required this.udpPort,
    required this.maxDownloadKibibytesPerSecond,
    required this.maxUploadKibibytesPerSecond,
  });

  factory ConnectionPreferencesDto.fromJson(Map<String, dynamic> json) =>
      _$ConnectionPreferencesDtoFromJson(json);

  final int tcpPort;
  final int udpPort;
  final int maxDownloadKibibytesPerSecond;
  final int maxUploadKibibytesPerSecond;

  Map<String, dynamic> toJson() => _$ConnectionPreferencesDtoToJson(this);
}

/// The `directories` section of `/api/v1/preferences`.
@JsonSerializable(fieldRename: FieldRename.snake)
class DirectoriesPreferencesDto {
  const DirectoriesPreferencesDto({
    required this.incomingPath,
    required this.tempPath,
  });

  factory DirectoriesPreferencesDto.fromJson(Map<String, dynamic> json) =>
      _$DirectoriesPreferencesDtoFromJson(json);

  final String incomingPath;
  final String tempPath;

  Map<String, dynamic> toJson() => _$DirectoriesPreferencesDtoToJson(this);
}

/// The `files` section of `/api/v1/preferences`.
@JsonSerializable(fieldRename: FieldRename.snake)
class FilesPreferencesDto {
  const FilesPreferencesDto({
    required this.minFreeSpaceMebibytes,
    required this.stopOnLowDiskSpace,
  });

  factory FilesPreferencesDto.fromJson(Map<String, dynamic> json) =>
      _$FilesPreferencesDtoFromJson(json);

  final int minFreeSpaceMebibytes;
  final bool stopOnLowDiskSpace;

  Map<String, dynamic> toJson() => _$FilesPreferencesDtoToJson(this);
}

/// The `security` section of `/api/v1/preferences`.
@JsonSerializable(fieldRename: FieldRename.snake)
class SecurityPreferencesDto {
  const SecurityPreferencesDto({required this.protocolObfuscationEnabled});

  factory SecurityPreferencesDto.fromJson(Map<String, dynamic> json) =>
      _$SecurityPreferencesDtoFromJson(json);

  final bool protocolObfuscationEnabled;

  Map<String, dynamic> toJson() => _$SecurityPreferencesDtoToJson(this);
}

/// Request body of `PATCH /api/v1/preferences`: absent sections stay as they
/// are.
@JsonSerializable(
  fieldRename: FieldRename.snake,
  includeIfNull: false,
  explicitToJson: true,
)
class UpdatePreferencesRequestDto {
  const UpdatePreferencesRequestDto({this.connection, this.files});

  factory UpdatePreferencesRequestDto.fromJson(Map<String, dynamic> json) =>
      _$UpdatePreferencesRequestDtoFromJson(json);

  final UpdateConnectionPreferencesDto? connection;
  final UpdateFilesPreferencesDto? files;

  Map<String, dynamic> toJson() => _$UpdatePreferencesRequestDtoToJson(this);
}

/// The writable fields of the `connection` section in
/// `PATCH /api/v1/preferences`.
@JsonSerializable(fieldRename: FieldRename.snake, includeIfNull: false)
class UpdateConnectionPreferencesDto {
  const UpdateConnectionPreferencesDto({
    this.maxDownloadKibibytesPerSecond,
    this.maxUploadKibibytesPerSecond,
  });

  factory UpdateConnectionPreferencesDto.fromJson(Map<String, dynamic> json) =>
      _$UpdateConnectionPreferencesDtoFromJson(json);

  final int? maxDownloadKibibytesPerSecond;
  final int? maxUploadKibibytesPerSecond;

  Map<String, dynamic> toJson() => _$UpdateConnectionPreferencesDtoToJson(this);
}

/// The writable fields of the `files` section in
/// `PATCH /api/v1/preferences`.
@JsonSerializable(fieldRename: FieldRename.snake, includeIfNull: false)
class UpdateFilesPreferencesDto {
  const UpdateFilesPreferencesDto({this.stopOnLowDiskSpace});

  factory UpdateFilesPreferencesDto.fromJson(Map<String, dynamic> json) =>
      _$UpdateFilesPreferencesDtoFromJson(json);

  final bool? stopOnLowDiskSpace;

  Map<String, dynamic> toJson() => _$UpdateFilesPreferencesDtoToJson(this);
}

/// The `results` envelope of per-item mutations (`POST /api/v1/downloads`,
/// `POST /api/v1/downloads_clear_completed`).
@JsonSerializable(fieldRename: FieldRename.snake)
class BulkResultsResponseDto {
  const BulkResultsResponseDto({required this.results});

  factory BulkResultsResponseDto.fromJson(Map<String, dynamic> json) =>
      _$BulkResultsResponseDtoFromJson(json);

  final List<BulkResultItemDto> results;

  Map<String, dynamic> toJson() => _$BulkResultsResponseDtoToJson(this);
}

/// The outcome of a single item in the `results` envelope.
@JsonSerializable(fieldRename: FieldRename.snake)
class BulkResultItemDto {
  const BulkResultItemDto({required this.id, required this.ok, this.error});

  factory BulkResultItemDto.fromJson(Map<String, dynamic> json) =>
      _$BulkResultItemDtoFromJson(json);

  final String id;
  final bool ok;
  final BulkResultErrorDto? error;

  Map<String, dynamic> toJson() => _$BulkResultItemDtoToJson(this);
}

/// Why a single item was refused.
@JsonSerializable(fieldRename: FieldRename.snake)
class BulkResultErrorDto {
  const BulkResultErrorDto({required this.code, required this.message});

  factory BulkResultErrorDto.fromJson(Map<String, dynamic> json) =>
      _$BulkResultErrorDtoFromJson(json);

  final String code;
  final String message;

  Map<String, dynamic> toJson() => _$BulkResultErrorDtoToJson(this);
}

/// Response of `GET /api/v1/servers`.
@JsonSerializable(fieldRename: FieldRename.snake)
class ServersResponseDto {
  const ServersResponseDto({required this.servers});

  factory ServersResponseDto.fromJson(Map<String, dynamic> json) =>
      _$ServersResponseDtoFromJson(json);

  final List<ServerDto> servers;

  Map<String, dynamic> toJson() => _$ServersResponseDtoToJson(this);
}

/// A single server of `GET /api/v1/servers` (and the response of `PATCH
/// /api/v1/servers/{ecid}`), reduced to what the client reads.
@JsonSerializable(fieldRename: FieldRename.snake)
class ServerDto {
  const ServerDto({
    required this.ecid,
    required this.name,
    required this.address,
    required this.userCount,
    required this.fileCount,
    required this.pingMs,
    required this.priority,
    required this.permanent,
  });

  factory ServerDto.fromJson(Map<String, dynamic> json) =>
      _$ServerDtoFromJson(json);

  final int ecid;
  final String name;

  /// `ip:port`.
  final String address;

  /// `0` means "not reported yet", not zero users (upstream).
  final int userCount;

  /// Like [userCount]: `0` is "not reported yet".
  final int fileCount;
  final int pingMs;

  /// `low`, `normal` or `high`.
  final String priority;

  /// The "static" server: amuled keeps it across server list updates.
  final bool permanent;

  Map<String, dynamic> toJson() => _$ServerDtoToJson(this);
}

/// Body of `POST /api/v1/servers`.
@JsonSerializable(fieldRename: FieldRename.snake, includeIfNull: false)
class AddServerRequestDto {
  const AddServerRequestDto({required this.address, this.name});

  factory AddServerRequestDto.fromJson(Map<String, dynamic> json) =>
      _$AddServerRequestDtoFromJson(json);

  /// `host:port`.
  final String address;
  final String? name;

  Map<String, dynamic> toJson() => _$AddServerRequestDtoToJson(this);
}

/// Body of `PATCH /api/v1/servers/{ecid}`, reduced to the priority.
@JsonSerializable(fieldRename: FieldRename.snake)
class UpdateServerRequestDto {
  const UpdateServerRequestDto({required this.priority});

  factory UpdateServerRequestDto.fromJson(Map<String, dynamic> json) =>
      _$UpdateServerRequestDtoFromJson(json);

  final String priority;

  Map<String, dynamic> toJson() => _$UpdateServerRequestDtoToJson(this);
}

/// Body of `POST /api/v1/servers_update` and `POST /api/v1/kad/update`:
/// upstream calls the field `url` in both.
@JsonSerializable(fieldRename: FieldRename.snake)
class UpdateFromUrlRequestDto {
  const UpdateFromUrlRequestDto({required this.url});

  factory UpdateFromUrlRequestDto.fromJson(Map<String, dynamic> json) =>
      _$UpdateFromUrlRequestDtoFromJson(json);

  final String url;

  Map<String, dynamic> toJson() => _$UpdateFromUrlRequestDtoToJson(this);
}

/// Body of `POST /api/v1/kad/bootstrap`: [ip] as four octets, never an
/// integer.
@JsonSerializable(fieldRename: FieldRename.snake)
class KadBootstrapRequestDto {
  const KadBootstrapRequestDto({required this.ip, required this.port});

  factory KadBootstrapRequestDto.fromJson(Map<String, dynamic> json) =>
      _$KadBootstrapRequestDtoFromJson(json);

  final String ip;

  /// The node's UDP port.
  final int port;

  Map<String, dynamic> toJson() => _$KadBootstrapRequestDtoToJson(this);
}
