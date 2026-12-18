/// Which screen the phone shows for a link (protocol, §6.3).
enum PairingOfferOutcome {
  invalid,
  unavailable,
  sharingOff,
  serviceStopped,
  bindFailed,
  noWifi,
  notSameNetwork,
  ready,
}

/// The outcome of `decidePairingOffer`.
class PairingOfferDecision {
  const PairingOfferDecision(
    this.outcome, {
    this.host,
    this.unknownNetworkWarning = false,
  });

  final PairingOfferOutcome outcome;

  /// With [PairingOfferOutcome.ready]: the client's address to contact.
  final String? host;

  /// With [PairingOfferOutcome.ready] on a new network: the screen says so
  /// prominently.
  final bool unknownNetworkWarning;
}
