import 'package:amule_lan/src/models/pairing_offer_decision.dart';
import 'package:amule_lan/src/models/pairing_offer_facts.dart';
import 'package:amule_lan/src/services/pairing_link.dart';
import 'package:amule_lan/src/services/pairing_offer_decision.dart';
import 'package:amule_lan/testing.dart';
import 'package:test/test.dart';

void main() {
  final cases =
      (readProtocolFixtureObject('pairing/offer_vectors.json')['cases']!
              as List)
          .cast<Map<String, Object?>>();

  test('the fixture is not empty', () => expect(cases, isNotEmpty));

  for (final entry in cases) {
    test(entry['description'], () {
      final facts = entry['facts']! as Map<String, Object?>;
      final expected = entry['expected']! as Map<String, Object?>;
      final decision = decidePairingOffer(
        parsePairingLink(entry['link']! as String, 'example'),
        PairingOfferFacts(
          available: facts['available']! as bool,
          enabled: facts['enabled']! as bool,
          wifiPrefix: facts['wifiPrefix'] as String?,
          onKnownNetwork: facts['onKnownNetwork']! as bool,
          blocking: switch (facts['blocking']) {
            'bindFailed' => PairingBlocking.bindFailed,
            'serviceStopped' => PairingBlocking.serviceStopped,
            _ => null,
          },
        ),
      );
      expect(decision.outcome.name, expected['outcome']);
      if (decision.outcome == PairingOfferOutcome.ready) {
        expect(decision.host, expected['host']);
        expect(
          decision.unknownNetworkWarning,
          expected['unknownNetworkWarning'],
        );
      }
    });
  }
}
