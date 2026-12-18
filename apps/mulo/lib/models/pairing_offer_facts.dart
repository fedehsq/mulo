import 'package:amule_engine/models.dart';
import 'package:amule_lan/models.dart';

/// The phone's sharing, as `decidePairingOffer` reads it
/// (docs/plans/home_streaming_protocol.md, §6.3).
///
/// The translation lives in the app because the two packages do not know each
/// other: `amule_lan` does not import the engine plugin, and the plugin does
/// not depend on `amule_lan`.
PairingOfferFacts pairingOfferFactsOf(LanSharing sharing) => PairingOfferFacts(
  available: sharing.available,
  enabled: sharing.enabled,
  wifiPrefix: sharing.wifiPrefix,
  onKnownNetwork: sharing.onKnownNetwork,
  // Only the two reasons that stop a pairing too: an unknown network does not
  // (pairing is exactly what makes it known), and the lack of Wi-Fi is already
  // told by `wifiPrefix`.
  blocking: switch (sharing.reason) {
    LanSharingReason.serviceStopped => PairingBlocking.serviceStopped,
    LanSharingReason.bindFailed => PairingBlocking.bindFailed,
    LanSharingReason.off ||
    LanSharingReason.noWifi ||
    LanSharingReason.noIpv4 ||
    LanSharingReason.unknownNetwork ||
    null => null,
  },
);
