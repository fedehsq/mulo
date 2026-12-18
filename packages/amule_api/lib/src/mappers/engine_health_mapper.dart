import '../api/amule_dtos.dart';
import '../models/engine_health.dart';

/// Maps [HealthResponseDto] to the domain model [EngineHealth].
///
/// The 3.2.0 binary does send `snapshot_ready` (seen on 2026-11-15). The
/// fallback to the EC channel stays for an `amuleapi` of another version that
/// might not send it: without it the DTO would not parse and the probe would
/// call a healthy engine broken; with it, a `503` arriving later is still an
/// engine that is not ready yet.
EngineHealth engineHealthFromDto(HealthResponseDto dto) => EngineHealth(
  ecConnected: dto.ecConnected,
  snapshotReady: dto.snapshotReady ?? dto.ecConnected,
);
