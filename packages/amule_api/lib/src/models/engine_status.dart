/// A summary connection level (a "traffic light" without technical jargon).
///
/// It tells the truth even where "connected" is enough for the user: a
/// technical view can show the difference between [optimal] and [limited],
/// while a compact status indicator may show them the same.
enum ConnectionQuality {
  /// Reachable from outside on at least one network: eD2k connected with a
  /// HighID, or Kad connected and not firewalled.
  optimal,

  /// Connected, but reachable from outside on no network: eD2k on a LowID (or
  /// down) and Kad firewalled (or down). Searching and downloading work, but
  /// only from peers that are reachable themselves.
  limited,

  /// Connecting to eD2k servers or Kad nodes.
  connecting,

  /// No network active.
  disconnected,
}

/// Where the eD2k network stands.
enum Ed2kConnectionState { connected, connecting, disconnected }

/// Where the Kad network stands.
///
/// [disabled] stays a value of its own: it is what the engine says of a Kad
/// that is turned off (`Refresher.cpp`), and whoever reads the state may want
/// to tell it apart from a drop.
enum KadConnectionState { connected, connecting, disconnected, disabled }

/// Which networks a reconnection asks for.
enum NetworkSelection { ed2k, kad, both }

/// The state of the eD2k network (servers).
class Ed2kConnectionStatus {
  const Ed2kConnectionStatus({
    required this.state,
    required this.highId,
    this.serverName,
    this.serverAddress,
    this.users,
    this.files,
  });

  final Ed2kConnectionState state;
  final bool highId;
  final String? serverName;
  final String? serverAddress;
  final int? users;
  final int? files;

  bool get isConnected => state == Ed2kConnectionState.connected;
  bool get isConnecting => state == Ed2kConnectionState.connecting;
}

/// The state of the Kad network (DHT).
///
/// Unlike eD2k, when turned off it is [KadConnectionState.disabled] and not
/// `disconnected` (`Refresher.cpp`): to know whether it is down, look at
/// [isConnected] and [isConnecting], not at a single value.
class KadConnectionStatus {
  const KadConnectionStatus({
    required this.state,
    this.firewalledTcp,
    this.users,
    this.files,
  });

  final KadConnectionState state;
  final bool? firewalledTcp;
  final int? users;
  final int? files;

  bool get isConnected => state == KadConnectionState.connected;
  bool get isConnecting => state == KadConnectionState.connecting;
}

/// A snapshot of the P2P engine's state (`amuled` through `amuleapi`).
class EngineStatus {
  const EngineStatus({
    required this.ecConnected,
    required this.searchAllSupported,
    required this.ed2k,
    required this.kad,
    required this.downloadSpeedBytesPerSecond,
    required this.uploadSpeedBytesPerSecond,
    this.tempFreeBytes,
  });

  final bool ecConnected;
  final bool searchAllSupported;
  final Ed2kConnectionStatus ed2k;
  final KadConnectionStatus kad;
  final int downloadSpeedBytesPerSecond;
  final int uploadSpeedBytesPerSecond;

  /// Free space where the files are created; `null` if the daemon has no
  /// measure, which does not mean a full disk.
  final int? tempFreeBytes;

  /// Users on the connected networks; `null` if no network reports it: a
  /// missing number is not written as zero.
  int? get totalUsers => _sumKnown(ed2k.users, kad.users);

  /// Files on the connected networks; `null` if no network reports it.
  int? get totalFiles => _sumKnown(ed2k.files, kad.files);

  /// The overall quality of the connection.
  ///
  /// A connected Kad that does not say whether it is firewalled
  /// (`firewalledTcp` `null`) counts as open: a missing datum proves no
  /// problem, and calling "limited" a connection nothing bad is known about
  /// would be a made-up alarm.
  ConnectionQuality get quality {
    if (!ecConnected) {
      return ConnectionQuality.disconnected;
    }
    final ed2kOpen = ed2k.isConnected && ed2k.highId;
    final kadOpen = kad.isConnected && kad.firewalledTcp != true;
    if (ed2kOpen || kadOpen) {
      return ConnectionQuality.optimal;
    }
    if (ed2k.isConnected || kad.isConnected) {
      return ConnectionQuality.limited;
    }
    if (ed2k.isConnecting || kad.isConnecting) {
      return ConnectionQuality.connecting;
    }
    return ConnectionQuality.disconnected;
  }
}

int? _sumKnown(int? first, int? second) {
  if (first == null && second == null) return null;
  return (first ?? 0) + (second ?? 0);
}
