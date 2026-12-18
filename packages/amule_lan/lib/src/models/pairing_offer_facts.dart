/// What blocks pairing on the phone even with sharing on.
enum PairingBlocking { bindFailed, serviceStopped }

/// The phone's sharing state, as `decidePairingOffer` reads it (protocol,
/// §6.3).
///
/// Defined here rather than taken from the engine plugin: the app maps its
/// `LanSharing` onto it, and this package does not import `amule_engine`.
class PairingOfferFacts {
  const PairingOfferFacts({
    required this.available,
    required this.enabled,
    required this.wifiPrefix,
    required this.onKnownNetwork,
    required this.blocking,
  });

  final bool available;
  final bool enabled;

  /// The Wi-Fi's prefix, `"a.b.c.d/n"` with the host bits zeroed; `null`
  /// without a Wi-Fi with IPv4.
  final String? wifiPrefix;

  final bool onKnownNetwork;
  final PairingBlocking? blocking;
}
