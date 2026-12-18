import '../api/amule_dtos.dart';
import '../models/engine_status.dart';

/// Maps [StatusResponseDto] to the domain model [EngineStatus].
EngineStatus engineStatusFromDto(StatusResponseDto dto) {
  final serverIp = dto.ed2k.serverIp;
  final serverPort = dto.ed2k.serverPort;
  final serverAddress = (serverIp != null && serverPort != null)
      ? '$serverIp:$serverPort'
      : serverIp;

  return EngineStatus(
    ecConnected: dto.ecConnected,
    searchAllSupported: dto.searchAllSupported,
    ed2k: Ed2kConnectionStatus(
      state: ed2kConnectionStateFromWire(dto.ed2k.state),
      highId: dto.ed2k.highId,
      serverName: dto.ed2k.serverName,
      serverAddress: serverAddress,
      users: dto.ed2k.network?.userCount,
      files: dto.ed2k.network?.fileCount,
    ),
    kad: KadConnectionStatus(
      state: kadConnectionStateFromWire(dto.kad.state),
      firewalledTcp: dto.kad.firewalledTcp,
      users: dto.kad.network?.userCount,
      files: dto.kad.network?.fileCount,
    ),
    downloadSpeedBytesPerSecond: dto.speeds.downloadSpeedBytesPerSecond,
    uploadSpeedBytesPerSecond: dto.speeds.uploadSpeedBytesPerSecond,
    tempFreeBytes: dto.disk?.tempFreeBytes,
  );
}

/// The `ed2k.state` field of `GET /api/v1/status`. An unknown value maps to
/// [Ed2kConnectionState.disconnected]: that is how the string was treated
/// before the mapping (neither connected nor connecting), so the automatic
/// reconnection tries again instead of trusting a state it cannot read.
Ed2kConnectionState ed2kConnectionStateFromWire(String state) =>
    switch (state) {
      'connected' => Ed2kConnectionState.connected,
      'connecting' => Ed2kConnectionState.connecting,
      _ => Ed2kConnectionState.disconnected,
    };

/// The `kad.state` field of `GET /api/v1/status`; an unknown value maps to
/// [KadConnectionState.disconnected], for the same reason as eD2k's.
KadConnectionState kadConnectionStateFromWire(String state) => switch (state) {
  'connected' => KadConnectionState.connected,
  'connecting' => KadConnectionState.connecting,
  'disabled' => KadConnectionState.disabled,
  _ => KadConnectionState.disconnected,
};

/// The `network` amuleapi reads in `POST /api/v1/networks/connect`.
String networkSelectionToWire(NetworkSelection networks) => switch (networks) {
  NetworkSelection.ed2k => 'ed2k',
  NetworkSelection.kad => 'kad',
  NetworkSelection.both => 'both',
};
