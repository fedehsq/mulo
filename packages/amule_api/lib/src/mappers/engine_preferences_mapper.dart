import '../api/amule_dtos.dart';
import '../models/engine_preferences.dart';

/// Maps [PreferencesResponseDto] to the domain model [EnginePreferences].
EnginePreferences enginePreferencesFromDto(PreferencesResponseDto dto) {
  return EnginePreferences(
    tcpPort: dto.connection.tcpPort,
    udpPort: dto.connection.udpPort,
    maxDownloadKibps: dto.connection.maxDownloadKibibytesPerSecond,
    maxUploadKibps: dto.connection.maxUploadKibibytesPerSecond,
    incomingPath: dto.directories.incomingPath,
    tempPath: dto.directories.tempPath,
    obfuscationEnabled: dto.security.protocolObfuscationEnabled,
    minFreeSpaceMib: dto.files.minFreeSpaceMebibytes,
    stopsOnLowDiskSpace: dto.files.stopOnLowDiskSpace,
  );
}
