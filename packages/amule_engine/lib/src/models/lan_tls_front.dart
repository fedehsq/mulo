/// What the native TLS front of home sharing hands to the Dart server behind
/// it (iOS, docs/plans/ios.md, phase 6): who the phone is, and where its
/// files are.
class LanTlsFrontInfo {
  const LanTlsFrontInfo({
    required this.fingerprint,
    required this.dataDir,
    required this.incomingDir,
    required this.deviceName,
  });

  /// SHA-256 of the certificate's DER, 64 lowercase hex.
  final String fingerprint;

  /// The server's own folder: created, and excluded from backups.
  final String dataDir;

  /// The engine's finished files.
  final String incomingDir;

  /// The name the phone gives itself, as the system says it.
  final String deviceName;
}

/// The Wi-Fi as the front sees it, and whether the app can serve now.
class LanTlsFrontFacts {
  const LanTlsFrontFacts({
    required this.held,
    required this.wifiUp,
    this.address,
    this.prefixLength,
    this.gateway,
    this.dnsServers = const [],
  });

  /// Nothing to serve from: before the native side has said anything.
  const LanTlsFrontFacts.none() : this(held: false, wifiUp: false);

  /// The app is in the foreground, or the background keep-alive holds it.
  final bool held;
  final bool wifiUp;

  /// The Wi-Fi's IPv4; null without one.
  final String? address;
  final int? prefixLength;

  /// The default route's IPv4 gateway; null without one.
  final String? gateway;
  final List<String> dnsServers;
}

/// How opening the front went.
enum LanTlsFrontOpen { listening, bindFailed }
