/// The priority of an eD2k server: three levels, no `auto` (upstream).
enum ServerPriority { low, normal, high }

/// A server in amuled's eD2k list.
///
/// [ecid] is valid only while the daemon stays up: it starts over at every
/// restart, so it must not be stored.
class Ed2kServer {
  const Ed2kServer({
    required this.ecid,
    required this.name,
    required this.address,
    required this.userCount,
    required this.fileCount,
    required this.pingMs,
    required this.priority,
    required this.isStatic,
  });

  final int ecid;

  /// May be empty: a server with no name is shown by its [address].
  final String name;

  /// `ip:port`.
  final String address;

  /// `null` until the server has reported it.
  final int? userCount;

  /// `null` until the server has reported it.
  final int? fileCount;
  final int pingMs;
  final ServerPriority priority;

  /// amuled keeps it from one update of the list to the next.
  final bool isStatic;
}
