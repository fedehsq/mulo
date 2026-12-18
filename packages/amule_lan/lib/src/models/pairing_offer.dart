/// A pairing link, parsed and validated (protocol, §6.2).
///
/// Produced by `parsePairingLink`/`parsePairingQuery`: whoever holds one knows
/// every field follows the grammar.
class PairingOffer {
  const PairingOffer({
    required this.version,
    required this.hosts,
    required this.port,
    required this.secret,
    required this.name,
  });

  /// The protocol version, always `1` today.
  final int version;

  /// The client's private IPv4 addresses, in the link's order.
  final List<String> hosts;

  /// The port the client waits for the announce on.
  final int port;

  /// The secret `S`: 32 lowercase hex characters.
  final String secret;

  /// The client's name, already cleaned by `sanitizeDeviceName`.
  final String name;
}
