// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'amule_dtos.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

HealthResponseDto _$HealthResponseDtoFromJson(Map<String, dynamic> json) =>
    HealthResponseDto(
      ecConnected: json['ec_connected'] as bool,
      snapshotReady: json['snapshot_ready'] as bool?,
    );

Map<String, dynamic> _$HealthResponseDtoToJson(HealthResponseDto instance) =>
    <String, dynamic>{
      'ec_connected': instance.ecConnected,
      'snapshot_ready': ?instance.snapshotReady,
    };

StatusResponseDto _$StatusResponseDtoFromJson(Map<String, dynamic> json) =>
    StatusResponseDto(
      ecConnected: json['ec_connected'] as bool,
      searchAllSupported: json['search_all_supported'] as bool,
      ed2k: Ed2kStatusDto.fromJson(json['ed2k'] as Map<String, dynamic>),
      kad: KadStatusDto.fromJson(json['kad'] as Map<String, dynamic>),
      speeds: SpeedsStatusDto.fromJson(json['speeds'] as Map<String, dynamic>),
      disk: json['disk'] == null
          ? null
          : DiskStatusDto.fromJson(json['disk'] as Map<String, dynamic>),
    );

Map<String, dynamic> _$StatusResponseDtoToJson(StatusResponseDto instance) =>
    <String, dynamic>{
      'ec_connected': instance.ecConnected,
      'search_all_supported': instance.searchAllSupported,
      'ed2k': instance.ed2k,
      'kad': instance.kad,
      'speeds': instance.speeds,
      'disk': ?instance.disk,
    };

DiskStatusDto _$DiskStatusDtoFromJson(Map<String, dynamic> json) =>
    DiskStatusDto(tempFreeBytes: (json['temp_free_bytes'] as num?)?.toInt());

Map<String, dynamic> _$DiskStatusDtoToJson(DiskStatusDto instance) =>
    <String, dynamic>{'temp_free_bytes': ?instance.tempFreeBytes};

Ed2kNetworkDto _$Ed2kNetworkDtoFromJson(Map<String, dynamic> json) =>
    Ed2kNetworkDto(
      userCount: (json['user_count'] as num?)?.toInt(),
      fileCount: (json['file_count'] as num?)?.toInt(),
    );

Map<String, dynamic> _$Ed2kNetworkDtoToJson(Ed2kNetworkDto instance) =>
    <String, dynamic>{
      'user_count': ?instance.userCount,
      'file_count': ?instance.fileCount,
    };

KadNetworkDto _$KadNetworkDtoFromJson(Map<String, dynamic> json) =>
    KadNetworkDto(
      userCount: (json['user_count'] as num?)?.toInt(),
      fileCount: (json['file_count'] as num?)?.toInt(),
    );

Map<String, dynamic> _$KadNetworkDtoToJson(KadNetworkDto instance) =>
    <String, dynamic>{
      'user_count': ?instance.userCount,
      'file_count': ?instance.fileCount,
    };

Ed2kStatusDto _$Ed2kStatusDtoFromJson(Map<String, dynamic> json) =>
    Ed2kStatusDto(
      state: json['state'] as String,
      highId: json['high_id'] as bool,
      serverName: json['server_name'] as String?,
      serverIp: json['server_ip'] as String?,
      serverPort: (json['server_port'] as num?)?.toInt(),
      network: json['network'] == null
          ? null
          : Ed2kNetworkDto.fromJson(json['network'] as Map<String, dynamic>),
    );

Map<String, dynamic> _$Ed2kStatusDtoToJson(Ed2kStatusDto instance) =>
    <String, dynamic>{
      'state': instance.state,
      'high_id': instance.highId,
      'server_name': ?instance.serverName,
      'server_ip': ?instance.serverIp,
      'server_port': ?instance.serverPort,
      'network': ?instance.network,
    };

KadStatusDto _$KadStatusDtoFromJson(Map<String, dynamic> json) => KadStatusDto(
  state: json['state'] as String,
  firewalledTcp: json['firewalled_tcp'] as bool?,
  network: json['network'] == null
      ? null
      : KadNetworkDto.fromJson(json['network'] as Map<String, dynamic>),
);

Map<String, dynamic> _$KadStatusDtoToJson(KadStatusDto instance) =>
    <String, dynamic>{
      'state': instance.state,
      'firewalled_tcp': ?instance.firewalledTcp,
      'network': ?instance.network,
    };

SpeedsStatusDto _$SpeedsStatusDtoFromJson(Map<String, dynamic> json) =>
    SpeedsStatusDto(
      downloadSpeedBytesPerSecond:
          (json['download_speed_bytes_per_second'] as num).toInt(),
      uploadSpeedBytesPerSecond: (json['upload_speed_bytes_per_second'] as num)
          .toInt(),
    );

Map<String, dynamic> _$SpeedsStatusDtoToJson(SpeedsStatusDto instance) =>
    <String, dynamic>{
      'download_speed_bytes_per_second': instance.downloadSpeedBytesPerSecond,
      'upload_speed_bytes_per_second': instance.uploadSpeedBytesPerSecond,
    };

StartSearchRequestDto _$StartSearchRequestDtoFromJson(
  Map<String, dynamic> json,
) => StartSearchRequestDto(
  query: json['query'] as String,
  type: json['type'] as String,
  fileType: json['file_type'] as String?,
);

Map<String, dynamic> _$StartSearchRequestDtoToJson(
  StartSearchRequestDto instance,
) => <String, dynamic>{
  'query': instance.query,
  'type': instance.type,
  'file_type': ?instance.fileType,
};

SearchEntryDto _$SearchEntryDtoFromJson(Map<String, dynamic> json) =>
    SearchEntryDto(searchId: (json['search_id'] as num).toInt());

Map<String, dynamic> _$SearchEntryDtoToJson(SearchEntryDto instance) =>
    <String, dynamic>{'search_id': instance.searchId};

SearchResultsResponseDto _$SearchResultsResponseDtoFromJson(
  Map<String, dynamic> json,
) => SearchResultsResponseDto(
  results: (json['results'] as List<dynamic>)
      .map((e) => SearchResultItemDto.fromJson(e as Map<String, dynamic>))
      .toList(),
  searchId: (json['search_id'] as num).toInt(),
  query: json['query'] as String,
  progress: SearchProgressDto.fromJson(
    json['progress'] as Map<String, dynamic>,
  ),
);

Map<String, dynamic> _$SearchResultsResponseDtoToJson(
  SearchResultsResponseDto instance,
) => <String, dynamic>{
  'results': instance.results,
  'search_id': instance.searchId,
  'query': instance.query,
  'progress': instance.progress,
};

SearchProgressDto _$SearchProgressDtoFromJson(Map<String, dynamic> json) =>
    SearchProgressDto(
      state: json['state'] as String,
      percent: (json['percent'] as num).toInt(),
    );

Map<String, dynamic> _$SearchProgressDtoToJson(SearchProgressDto instance) =>
    <String, dynamic>{'state': instance.state, 'percent': instance.percent};

SearchResultItemDto _$SearchResultItemDtoFromJson(Map<String, dynamic> json) =>
    SearchResultItemDto(
      hash: json['hash'] as String,
      name: json['name'] as String,
      sizeBytes: (json['size_bytes'] as num).toInt(),
      sources: SearchSourcesDto.fromJson(
        json['sources'] as Map<String, dynamic>,
      ),
      alreadyDownloaded: json['already_downloaded'] as bool,
      status: json['status'] as String,
      fileType: json['file_type'] as String,
    );

Map<String, dynamic> _$SearchResultItemDtoToJson(
  SearchResultItemDto instance,
) => <String, dynamic>{
  'hash': instance.hash,
  'name': instance.name,
  'size_bytes': instance.sizeBytes,
  'sources': instance.sources,
  'already_downloaded': instance.alreadyDownloaded,
  'status': instance.status,
  'file_type': instance.fileType,
};

SearchSourcesDto _$SearchSourcesDtoFromJson(Map<String, dynamic> json) =>
    SearchSourcesDto(
      total: (json['total'] as num).toInt(),
      complete: (json['complete'] as num).toInt(),
    );

Map<String, dynamic> _$SearchSourcesDtoToJson(SearchSourcesDto instance) =>
    <String, dynamic>{'total': instance.total, 'complete': instance.complete};

DownloadsResponseDto _$DownloadsResponseDtoFromJson(
  Map<String, dynamic> json,
) => DownloadsResponseDto(
  downloads: (json['downloads'] as List<dynamic>)
      .map((e) => DownloadItemDto.fromJson(e as Map<String, dynamic>))
      .toList(),
);

Map<String, dynamic> _$DownloadsResponseDtoToJson(
  DownloadsResponseDto instance,
) => <String, dynamic>{'downloads': instance.downloads};

DownloadItemDto _$DownloadItemDtoFromJson(Map<String, dynamic> json) =>
    DownloadItemDto(
      hash: json['hash'] as String,
      name: json['name'] as String,
      sizeBytes: (json['size_bytes'] as num).toInt(),
      completedBytes: (json['completed_bytes'] as num).toInt(),
      speedBytesPerSecond: (json['speed_bytes_per_second'] as num).toInt(),
      status: json['status'] as String,
      sources: DownloadSourcesDto.fromJson(
        json['sources'] as Map<String, dynamic>,
      ),
      progress: DownloadProgressDto.fromJson(
        json['progress'] as Map<String, dynamic>,
      ),
      priority: json['priority'] as String?,
      priorityAuto: json['priority_auto'] as bool?,
    );

Map<String, dynamic> _$DownloadItemDtoToJson(DownloadItemDto instance) =>
    <String, dynamic>{
      'hash': instance.hash,
      'name': instance.name,
      'size_bytes': instance.sizeBytes,
      'completed_bytes': instance.completedBytes,
      'speed_bytes_per_second': instance.speedBytesPerSecond,
      'status': instance.status,
      'sources': instance.sources,
      'progress': instance.progress,
      'priority': ?instance.priority,
      'priority_auto': ?instance.priorityAuto,
    };

DownloadSourcesDto _$DownloadSourcesDtoFromJson(Map<String, dynamic> json) =>
    DownloadSourcesDto(
      total: (json['total'] as num).toInt(),
      transferring: (json['transferring'] as num).toInt(),
      unavailable: (json['unavailable'] as num).toInt(),
    );

Map<String, dynamic> _$DownloadSourcesDtoToJson(DownloadSourcesDto instance) =>
    <String, dynamic>{
      'total': instance.total,
      'transferring': instance.transferring,
      'unavailable': instance.unavailable,
    };

SharedFilesResponseDto _$SharedFilesResponseDtoFromJson(
  Map<String, dynamic> json,
) => SharedFilesResponseDto(
  shared: (json['shared'] as List<dynamic>)
      .map((e) => SharedFileDto.fromJson(e as Map<String, dynamic>))
      .toList(),
);

Map<String, dynamic> _$SharedFilesResponseDtoToJson(
  SharedFilesResponseDto instance,
) => <String, dynamic>{'shared': instance.shared};

SharedFileDto _$SharedFileDtoFromJson(Map<String, dynamic> json) =>
    SharedFileDto(
      hash: json['hash'] as String,
      name: json['name'] as String,
      sizeBytes: (json['size_bytes'] as num).toInt(),
      incomplete: json['incomplete'] as bool,
    );

Map<String, dynamic> _$SharedFileDtoToJson(SharedFileDto instance) =>
    <String, dynamic>{
      'hash': instance.hash,
      'name': instance.name,
      'size_bytes': instance.sizeBytes,
      'incomplete': instance.incomplete,
    };

SharedFileDetailDto _$SharedFileDetailDtoFromJson(Map<String, dynamic> json) =>
    SharedFileDetailDto(
      ecid: (json['ecid'] as num).toInt(),
      name: json['name'] as String,
      directory: json['directory'] as String,
      incomplete: json['incomplete'] as bool,
    );

Map<String, dynamic> _$SharedFileDetailDtoToJson(
  SharedFileDetailDto instance,
) => <String, dynamic>{
  'ecid': instance.ecid,
  'name': instance.name,
  'directory': instance.directory,
  'incomplete': instance.incomplete,
};

DeleteSharedFileRequestDto _$DeleteSharedFileRequestDtoFromJson(
  Map<String, dynamic> json,
) => DeleteSharedFileRequestDto(
  confirmedTarget: SharedFileDetailDto.fromJson(
    json['confirmed_target'] as Map<String, dynamic>,
  ),
);

Map<String, dynamic> _$DeleteSharedFileRequestDtoToJson(
  DeleteSharedFileRequestDto instance,
) => <String, dynamic>{'confirmed_target': instance.confirmedTarget.toJson()};

DownloadProgressDto _$DownloadProgressDtoFromJson(Map<String, dynamic> json) =>
    DownloadProgressDto(percent: json['percent'] as num);

Map<String, dynamic> _$DownloadProgressDtoToJson(
  DownloadProgressDto instance,
) => <String, dynamic>{'percent': instance.percent};

DownloadDetailDto _$DownloadDetailDtoFromJson(Map<String, dynamic> json) =>
    DownloadDetailDto(
      hash: json['hash'] as String,
      name: json['name'] as String,
      sizeBytes: (json['size_bytes'] as num).toInt(),
      status: json['status'] as String,
      progress: DownloadDetailProgressDto.fromJson(
        json['progress'] as Map<String, dynamic>,
      ),
      directory: json['directory'] as String,
      partFileName: json['part_file_name'] as String?,
      priority: json['priority'] as String?,
      priorityAuto: json['priority_auto'] as bool?,
      media: json['media'] == null
          ? null
          : MediaInfoDto.fromJson(json['media'] as Map<String, dynamic>),
    );

Map<String, dynamic> _$DownloadDetailDtoToJson(DownloadDetailDto instance) =>
    <String, dynamic>{
      'hash': instance.hash,
      'name': instance.name,
      'size_bytes': instance.sizeBytes,
      'status': instance.status,
      'progress': instance.progress,
      'directory': instance.directory,
      'part_file_name': ?instance.partFileName,
      'priority': ?instance.priority,
      'priority_auto': ?instance.priorityAuto,
      'media': ?instance.media,
    };

DownloadDetailProgressDto _$DownloadDetailProgressDtoFromJson(
  Map<String, dynamic> json,
) => DownloadDetailProgressDto(
  percent: json['percent'] as num,
  parts: (json['parts'] as List<dynamic>?)
      ?.map((e) => DownloadPartDto.fromJson(e as Map<String, dynamic>))
      .toList(),
);

Map<String, dynamic> _$DownloadDetailProgressDtoToJson(
  DownloadDetailProgressDto instance,
) => <String, dynamic>{'percent': instance.percent, 'parts': ?instance.parts};

DownloadPartDto _$DownloadPartDtoFromJson(Map<String, dynamic> json) =>
    DownloadPartDto(state: json['state'] as String);

Map<String, dynamic> _$DownloadPartDtoToJson(DownloadPartDto instance) =>
    <String, dynamic>{'state': instance.state};

MediaInfoDto _$MediaInfoDtoFromJson(Map<String, dynamic> json) => MediaInfoDto(
  durationSeconds: (json['duration_seconds'] as num?)?.toInt(),
  bitrateKilobitsPerSecond: (json['bitrate_kilobits_per_second'] as num?)
      ?.toInt(),
);

Map<String, dynamic> _$MediaInfoDtoToJson(MediaInfoDto instance) =>
    <String, dynamic>{
      'duration_seconds': ?instance.durationSeconds,
      'bitrate_kilobits_per_second': ?instance.bitrateKilobitsPerSecond,
    };

DownloadActionRequestDto _$DownloadActionRequestDtoFromJson(
  Map<String, dynamic> json,
) => DownloadActionRequestDto(
  action: json['action'] as String?,
  priority: json['priority'] as String?,
);

Map<String, dynamic> _$DownloadActionRequestDtoToJson(
  DownloadActionRequestDto instance,
) => <String, dynamic>{
  'action': ?instance.action,
  'priority': ?instance.priority,
};

AddDownloadLinksRequestDto _$AddDownloadLinksRequestDtoFromJson(
  Map<String, dynamic> json,
) => AddDownloadLinksRequestDto(
  links: (json['links'] as List<dynamic>).map((e) => e as String).toList(),
);

Map<String, dynamic> _$AddDownloadLinksRequestDtoToJson(
  AddDownloadLinksRequestDto instance,
) => <String, dynamic>{'links': instance.links};

NetworkConnectRequestDto _$NetworkConnectRequestDtoFromJson(
  Map<String, dynamic> json,
) => NetworkConnectRequestDto(network: json['network'] as String);

Map<String, dynamic> _$NetworkConnectRequestDtoToJson(
  NetworkConnectRequestDto instance,
) => <String, dynamic>{'network': instance.network};

PreferencesResponseDto _$PreferencesResponseDtoFromJson(
  Map<String, dynamic> json,
) => PreferencesResponseDto(
  connection: ConnectionPreferencesDto.fromJson(
    json['connection'] as Map<String, dynamic>,
  ),
  directories: DirectoriesPreferencesDto.fromJson(
    json['directories'] as Map<String, dynamic>,
  ),
  files: FilesPreferencesDto.fromJson(json['files'] as Map<String, dynamic>),
  security: SecurityPreferencesDto.fromJson(
    json['security'] as Map<String, dynamic>,
  ),
);

Map<String, dynamic> _$PreferencesResponseDtoToJson(
  PreferencesResponseDto instance,
) => <String, dynamic>{
  'connection': instance.connection,
  'directories': instance.directories,
  'files': instance.files,
  'security': instance.security,
};

ConnectionPreferencesDto _$ConnectionPreferencesDtoFromJson(
  Map<String, dynamic> json,
) => ConnectionPreferencesDto(
  tcpPort: (json['tcp_port'] as num).toInt(),
  udpPort: (json['udp_port'] as num).toInt(),
  maxDownloadKibibytesPerSecond:
      (json['max_download_kibibytes_per_second'] as num).toInt(),
  maxUploadKibibytesPerSecond: (json['max_upload_kibibytes_per_second'] as num)
      .toInt(),
);

Map<String, dynamic> _$ConnectionPreferencesDtoToJson(
  ConnectionPreferencesDto instance,
) => <String, dynamic>{
  'tcp_port': instance.tcpPort,
  'udp_port': instance.udpPort,
  'max_download_kibibytes_per_second': instance.maxDownloadKibibytesPerSecond,
  'max_upload_kibibytes_per_second': instance.maxUploadKibibytesPerSecond,
};

DirectoriesPreferencesDto _$DirectoriesPreferencesDtoFromJson(
  Map<String, dynamic> json,
) => DirectoriesPreferencesDto(
  incomingPath: json['incoming_path'] as String,
  tempPath: json['temp_path'] as String,
);

Map<String, dynamic> _$DirectoriesPreferencesDtoToJson(
  DirectoriesPreferencesDto instance,
) => <String, dynamic>{
  'incoming_path': instance.incomingPath,
  'temp_path': instance.tempPath,
};

FilesPreferencesDto _$FilesPreferencesDtoFromJson(Map<String, dynamic> json) =>
    FilesPreferencesDto(
      minFreeSpaceMebibytes: (json['min_free_space_mebibytes'] as num).toInt(),
      stopOnLowDiskSpace: json['stop_on_low_disk_space'] as bool,
    );

Map<String, dynamic> _$FilesPreferencesDtoToJson(
  FilesPreferencesDto instance,
) => <String, dynamic>{
  'min_free_space_mebibytes': instance.minFreeSpaceMebibytes,
  'stop_on_low_disk_space': instance.stopOnLowDiskSpace,
};

SecurityPreferencesDto _$SecurityPreferencesDtoFromJson(
  Map<String, dynamic> json,
) => SecurityPreferencesDto(
  protocolObfuscationEnabled: json['protocol_obfuscation_enabled'] as bool,
);

Map<String, dynamic> _$SecurityPreferencesDtoToJson(
  SecurityPreferencesDto instance,
) => <String, dynamic>{
  'protocol_obfuscation_enabled': instance.protocolObfuscationEnabled,
};

UpdatePreferencesRequestDto _$UpdatePreferencesRequestDtoFromJson(
  Map<String, dynamic> json,
) => UpdatePreferencesRequestDto(
  connection: json['connection'] == null
      ? null
      : UpdateConnectionPreferencesDto.fromJson(
          json['connection'] as Map<String, dynamic>,
        ),
  files: json['files'] == null
      ? null
      : UpdateFilesPreferencesDto.fromJson(
          json['files'] as Map<String, dynamic>,
        ),
);

Map<String, dynamic> _$UpdatePreferencesRequestDtoToJson(
  UpdatePreferencesRequestDto instance,
) => <String, dynamic>{
  'connection': ?instance.connection?.toJson(),
  'files': ?instance.files?.toJson(),
};

UpdateConnectionPreferencesDto _$UpdateConnectionPreferencesDtoFromJson(
  Map<String, dynamic> json,
) => UpdateConnectionPreferencesDto(
  maxDownloadKibibytesPerSecond:
      (json['max_download_kibibytes_per_second'] as num?)?.toInt(),
  maxUploadKibibytesPerSecond: (json['max_upload_kibibytes_per_second'] as num?)
      ?.toInt(),
);

Map<String, dynamic> _$UpdateConnectionPreferencesDtoToJson(
  UpdateConnectionPreferencesDto instance,
) => <String, dynamic>{
  'max_download_kibibytes_per_second': ?instance.maxDownloadKibibytesPerSecond,
  'max_upload_kibibytes_per_second': ?instance.maxUploadKibibytesPerSecond,
};

UpdateFilesPreferencesDto _$UpdateFilesPreferencesDtoFromJson(
  Map<String, dynamic> json,
) => UpdateFilesPreferencesDto(
  stopOnLowDiskSpace: json['stop_on_low_disk_space'] as bool?,
);

Map<String, dynamic> _$UpdateFilesPreferencesDtoToJson(
  UpdateFilesPreferencesDto instance,
) => <String, dynamic>{'stop_on_low_disk_space': ?instance.stopOnLowDiskSpace};

BulkResultsResponseDto _$BulkResultsResponseDtoFromJson(
  Map<String, dynamic> json,
) => BulkResultsResponseDto(
  results: (json['results'] as List<dynamic>)
      .map((e) => BulkResultItemDto.fromJson(e as Map<String, dynamic>))
      .toList(),
);

Map<String, dynamic> _$BulkResultsResponseDtoToJson(
  BulkResultsResponseDto instance,
) => <String, dynamic>{'results': instance.results};

BulkResultItemDto _$BulkResultItemDtoFromJson(Map<String, dynamic> json) =>
    BulkResultItemDto(
      id: json['id'] as String,
      ok: json['ok'] as bool,
      error: json['error'] == null
          ? null
          : BulkResultErrorDto.fromJson(json['error'] as Map<String, dynamic>),
    );

Map<String, dynamic> _$BulkResultItemDtoToJson(BulkResultItemDto instance) =>
    <String, dynamic>{
      'id': instance.id,
      'ok': instance.ok,
      'error': ?instance.error,
    };

BulkResultErrorDto _$BulkResultErrorDtoFromJson(Map<String, dynamic> json) =>
    BulkResultErrorDto(
      code: json['code'] as String,
      message: json['message'] as String,
    );

Map<String, dynamic> _$BulkResultErrorDtoToJson(BulkResultErrorDto instance) =>
    <String, dynamic>{'code': instance.code, 'message': instance.message};

ServersResponseDto _$ServersResponseDtoFromJson(Map<String, dynamic> json) =>
    ServersResponseDto(
      servers: (json['servers'] as List<dynamic>)
          .map((e) => ServerDto.fromJson(e as Map<String, dynamic>))
          .toList(),
    );

Map<String, dynamic> _$ServersResponseDtoToJson(ServersResponseDto instance) =>
    <String, dynamic>{'servers': instance.servers};

ServerDto _$ServerDtoFromJson(Map<String, dynamic> json) => ServerDto(
  ecid: (json['ecid'] as num).toInt(),
  name: json['name'] as String,
  address: json['address'] as String,
  userCount: (json['user_count'] as num).toInt(),
  fileCount: (json['file_count'] as num).toInt(),
  pingMs: (json['ping_ms'] as num).toInt(),
  priority: json['priority'] as String,
  permanent: json['permanent'] as bool,
);

Map<String, dynamic> _$ServerDtoToJson(ServerDto instance) => <String, dynamic>{
  'ecid': instance.ecid,
  'name': instance.name,
  'address': instance.address,
  'user_count': instance.userCount,
  'file_count': instance.fileCount,
  'ping_ms': instance.pingMs,
  'priority': instance.priority,
  'permanent': instance.permanent,
};

AddServerRequestDto _$AddServerRequestDtoFromJson(Map<String, dynamic> json) =>
    AddServerRequestDto(
      address: json['address'] as String,
      name: json['name'] as String?,
    );

Map<String, dynamic> _$AddServerRequestDtoToJson(
  AddServerRequestDto instance,
) => <String, dynamic>{'address': instance.address, 'name': ?instance.name};

UpdateServerRequestDto _$UpdateServerRequestDtoFromJson(
  Map<String, dynamic> json,
) => UpdateServerRequestDto(priority: json['priority'] as String);

Map<String, dynamic> _$UpdateServerRequestDtoToJson(
  UpdateServerRequestDto instance,
) => <String, dynamic>{'priority': instance.priority};

UpdateFromUrlRequestDto _$UpdateFromUrlRequestDtoFromJson(
  Map<String, dynamic> json,
) => UpdateFromUrlRequestDto(url: json['url'] as String);

Map<String, dynamic> _$UpdateFromUrlRequestDtoToJson(
  UpdateFromUrlRequestDto instance,
) => <String, dynamic>{'url': instance.url};

KadBootstrapRequestDto _$KadBootstrapRequestDtoFromJson(
  Map<String, dynamic> json,
) => KadBootstrapRequestDto(
  ip: json['ip'] as String,
  port: (json['port'] as num).toInt(),
);

Map<String, dynamic> _$KadBootstrapRequestDtoToJson(
  KadBootstrapRequestDto instance,
) => <String, dynamic>{'ip': instance.ip, 'port': instance.port};
