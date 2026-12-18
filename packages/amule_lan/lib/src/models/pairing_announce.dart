/// The announce the phone sends the client (protocol, §6.4), validated.
class PairingAnnounce {
  const PairingAnnounce({
    required this.host,
    required this.port,
    required this.fingerprint,
    required this.name,
    required this.mac,
  });

  final String host;
  final int port;

  /// The SHA-256 of the phone's certificate: the pin.
  final String fingerprint;
  final String name;
  final String mac;
}
