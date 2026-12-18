import '../models/pairing_offer.dart';
import '../models/pairing_offer_decision.dart';
import '../models/pairing_offer_facts.dart';
import 'pairing_link.dart';

/// Which screen the phone shows for [offer] (protocol, §6.3). A `null`
/// [offer] means the link was rejected. The rows are read from the top, and
/// the first that applies wins.
PairingOfferDecision decidePairingOffer(
  PairingOffer? offer,
  PairingOfferFacts facts,
) {
  if (offer == null) {
    return const PairingOfferDecision(PairingOfferOutcome.invalid);
  }
  if (!facts.available) {
    return const PairingOfferDecision(PairingOfferOutcome.unavailable);
  }
  if (!facts.enabled) {
    return const PairingOfferDecision(PairingOfferOutcome.sharingOff);
  }
  switch (facts.blocking) {
    case PairingBlocking.serviceStopped:
      return const PairingOfferDecision(PairingOfferOutcome.serviceStopped);
    case PairingBlocking.bindFailed:
      return const PairingOfferDecision(PairingOfferOutcome.bindFailed);
    case null:
      break;
  }
  final prefix = facts.wifiPrefix;
  if (prefix == null) {
    return const PairingOfferDecision(PairingOfferOutcome.noWifi);
  }
  for (final host in offer.hosts) {
    if (_insidePrefix(host, prefix)) {
      return PairingOfferDecision(
        PairingOfferOutcome.ready,
        host: host,
        unknownNetworkWarning: !facts.onKnownNetwork,
      );
    }
  }
  return const PairingOfferDecision(PairingOfferOutcome.notSameNetwork);
}

// True if [host] lies in [prefix], `"a.b.c.d/n"`. A malformed prefix contains
// nothing: better «not on your network» than contacting at random.
bool _insidePrefix(String host, String prefix) {
  final slash = prefix.indexOf('/');
  if (slash < 0) return false;
  final network = parseIpv4(prefix.substring(0, slash));
  final bits = int.tryParse(prefix.substring(slash + 1));
  final address = parseIpv4(host);
  if (network == null || bits == null || bits < 0 || bits > 32) return false;
  if (address == null) return false;
  final mask = bits == 0 ? 0 : (0xFFFFFFFF << (32 - bits)) & 0xFFFFFFFF;
  return (_toInt(address) & mask) == (_toInt(network) & mask);
}

int _toInt(List<int> octets) =>
    (octets[0] << 24) | (octets[1] << 16) | (octets[2] << 8) | octets[3];
