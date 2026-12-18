import '../api/amule_dtos.dart';
import '../models/ed2k_server.dart';

/// Maps [ServerDto] to the domain model [Ed2kServer].
Ed2kServer ed2kServerFromDto(ServerDto dto) => Ed2kServer(
  ecid: dto.ecid,
  name: dto.name,
  address: dto.address,
  // `0` is upstream's sentinel for "not reported yet": shown as a number it
  // would say the server is empty.
  userCount: dto.userCount == 0 ? null : dto.userCount,
  fileCount: dto.fileCount == 0 ? null : dto.fileCount,
  pingMs: dto.pingMs,
  priority: serverPriorityFromWire(dto.priority),
  isStatic: dto.permanent,
);

/// Maps the list of `GET /api/v1/servers`.
List<Ed2kServer> ed2kServersFromDto(ServersResponseDto dto) =>
    dto.servers.map(ed2kServerFromDto).toList(growable: false);

/// Maps the `priority` field of a server.
///
/// Upstream sends only three values, the same it accepts when writing; an
/// unknown value maps to [ServerPriority.normal], the middle level.
ServerPriority serverPriorityFromWire(String priority) => switch (priority) {
  'low' => ServerPriority.low,
  'high' => ServerPriority.high,
  _ => ServerPriority.normal,
};

/// The value of `priority` for `PATCH /api/v1/servers/{ecid}`.
String serverPriorityToWire(ServerPriority priority) => switch (priority) {
  ServerPriority.low => 'low',
  ServerPriority.normal => 'normal',
  ServerPriority.high => 'high',
};
