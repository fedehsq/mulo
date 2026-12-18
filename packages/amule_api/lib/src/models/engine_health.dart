/// What `GET /api/v1/health` says: whether `amuleapi` is connected to `amuled`
/// and whether it already has its first snapshot.
///
/// The probe needs no login (docs/vendor/amule.md): whoever waits for the
/// engine to start can read it before having the password.
class EngineHealth {
  const EngineHealth({required this.ecConnected, required this.snapshotReady});

  /// The EC channel to `amuled` is up.
  final bool ecConnected;

  /// The first round of `amuleapi`'s reads has arrived: before it, the other
  /// requests answer `503`.
  final bool snapshotReady;

  /// The engine answers reads.
  bool get isReady => ecConnected && snapshotReady;
}
