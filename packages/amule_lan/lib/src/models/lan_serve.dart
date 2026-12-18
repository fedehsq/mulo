/// The models of the phone's side of home sharing, where the server is this
/// package's Dart behind a native TLS front (iOS: docs/plans/ios.md, phase
/// 6). The Android phone's server is Kotlin, in the engine plugin.
library;

/// The phone's TLS identity and folders, as the native front gives them.
class LanFrontIdentity {
  const LanFrontIdentity({
    required this.fingerprint,
    required this.dataDir,
    required this.incomingDir,
    required this.deviceName,
  });

  /// SHA-256 of the certificate's DER, 64 lowercase hex: what clients pin.
  final String fingerprint;

  /// Where the server keeps its files: created by the front, outside backups.
  final String dataDir;

  /// The engine's finished files: the only folder the server lists.
  final String incomingDir;

  /// The name the phone gives itself, raw: sanitized before the announce.
  final String deviceName;
}

/// The facts the server decides on: the Wi-Fi as the front sees it, and
/// whether the app can serve right now.
class LanFrontFacts {
  const LanFrontFacts({
    required this.held,
    required this.wifiUp,
    this.address,
    this.prefixLength,
    this.gateway,
    this.dnsServers = const [],
  });

  /// The app is in the foreground, or the background keep-alive holds it.
  final bool held;
  final bool wifiUp;

  /// The Wi-Fi's IPv4 address; null without one.
  final String? address;
  final int? prefixLength;

  /// The default route's IPv4 gateway; null without one.
  final String? gateway;

  /// The resolver's servers, as configured.
  final List<String> dnsServers;

  @override
  bool operator ==(Object other) =>
      other is LanFrontFacts &&
      other.held == held &&
      other.wifiUp == wifiUp &&
      other.address == address &&
      other.prefixLength == prefixLength &&
      other.gateway == gateway &&
      _sameList(other.dnsServers, dnsServers);

  @override
  int get hashCode => Object.hash(
    held,
    wifiUp,
    address,
    prefixLength,
    gateway,
    Object.hashAll(dnsServers),
  );
}

/// How opening the front went.
enum LanFrontOpenResult { listening, bindFailed }

/// amuled's bandwidth limits, in KiB/s (`0` is unlimited).
class LanBandwidthLimits {
  const LanBandwidthLimits({required this.down, required this.up});

  final int down;
  final int up;

  @override
  bool operator ==(Object other) =>
      other is LanBandwidthLimits && other.down == down && other.up == up;

  @override
  int get hashCode => Object.hash(down, up);
}

/// Why the phone is not listening (protocol, §5.1).
enum LanServePauseReason {
  off,

  /// The app cannot serve right now: hidden, and not held by the keep-alive.
  serviceStopped,
  noWifi,
  noIpv4,
  unknownNetwork,
  bindFailed,
}

/// The phone's sharing, as the app shows it.
class LanServeState {
  const LanServeState({
    required this.enabled,
    required this.listening,
    this.reason,
    this.wifiPrefix,
    this.onKnownNetwork = false,
    required this.port,
    this.uploadLowered = false,
  });

  final bool enabled;
  final bool listening;

  /// Null while it listens.
  final LanServePauseReason? reason;

  /// `"a.b.c.d/n"`, host bits zeroed; null without a Wi-Fi with IPv4.
  final String? wifiPrefix;
  final bool onKnownNetwork;
  final int port;
  final bool uploadLowered;

  @override
  bool operator ==(Object other) =>
      other is LanServeState &&
      other.enabled == enabled &&
      other.listening == listening &&
      other.reason == reason &&
      other.wifiPrefix == wifiPrefix &&
      other.onKnownNetwork == onKnownNetwork &&
      other.port == port &&
      other.uploadLowered == uploadLowered;

  @override
  int get hashCode => Object.hash(
    enabled,
    listening,
    reason,
    wifiPrefix,
    onKnownNetwork,
    port,
    uploadLowered,
  );
}

/// A paired device, as the phone keeps it: the token is not there.
class LanServedClient {
  const LanServedClient({
    required this.id,
    required this.name,
    required this.pairedAtMs,
  });

  final String id;
  final String name;
  final int pairedAtMs;

  @override
  bool operator ==(Object other) =>
      other is LanServedClient &&
      other.id == id &&
      other.name == name &&
      other.pairedAtMs == pairedAtMs;

  @override
  int get hashCode => Object.hash(id, name, pairedAtMs);
}

/// A paired device playing one of the phone's files (protocol, §9).
class LanServedPlayback {
  const LanServedPlayback({
    required this.clientId,
    required this.clientName,
    required this.fileName,
  });

  final String clientId;
  final String clientName;
  final String fileName;

  @override
  bool operator ==(Object other) =>
      other is LanServedPlayback &&
      other.clientId == clientId &&
      other.clientName == clientName &&
      other.fileName == fileName;

  @override
  int get hashCode => Object.hash(clientId, clientName, fileName);
}

/// How a pairing the phone started ended (protocol, §6.3).
enum LanServePairingOutcome {
  paired,
  unavailable,
  sharingOff,
  serviceStopped,
  bindFailed,
  noWifi,
  noIpv4,
  notSameNetwork,
  announceFailed,
  expired,
  cancelled,
}

bool _sameList<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
