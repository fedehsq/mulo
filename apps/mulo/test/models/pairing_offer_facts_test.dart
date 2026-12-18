import 'package:amule_engine/models.dart';
import 'package:amule_lan/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mule/models/pairing_offer_facts.dart';

void main() {
  LanSharing sharing({LanSharingReason? reason}) => LanSharing(
    available: true,
    enabled: true,
    listening: reason == null,
    reason: reason,
    wifiPrefix: '192.168.1.0/24',
    onKnownNetwork: true,
  );

  test(
    'carries availability, choice, network and known network as they are',
    () {
      const source = LanSharing(
        available: true,
        enabled: false,
        listening: false,
        reason: LanSharingReason.off,
        wifiPrefix: '10.0.0.0/8',
      );

      final facts = pairingOfferFactsOf(source);

      expect(facts.available, isTrue);
      expect(facts.enabled, isFalse);
      expect(facts.wifiPrefix, '10.0.0.0/8');
      expect(facts.onKnownNetwork, isFalse);
    },
  );

  test('only the stopped service and the port in use block pairing', () {
    expect(
      pairingOfferFactsOf(
        sharing(reason: LanSharingReason.serviceStopped),
      ).blocking,
      PairingBlocking.serviceStopped,
    );
    expect(
      pairingOfferFactsOf(
        sharing(reason: LanSharingReason.bindFailed),
      ).blocking,
      PairingBlocking.bindFailed,
    );
    // An unknown network does not block: pairing is what makes it known.
    // Without Wi-Fi the prefix already says so.

    for (final reason in [
      null,
      LanSharingReason.off,
      LanSharingReason.noWifi,
      LanSharingReason.noIpv4,
      LanSharingReason.unknownNetwork,
    ]) {
      expect(
        pairingOfferFactsOf(sharing(reason: reason)).blocking,
        isNull,
        reason: '$reason',
      );
    }
  });
}
