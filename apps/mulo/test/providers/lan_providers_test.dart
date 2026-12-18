import 'package:amule_engine/models.dart';
import 'package:amule_lan/amule_lan.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:mule/providers/amule_providers.dart';

import '../support/container.dart';
import '../support/harness.dart';
import '../support/lan.dart';

void main() {
  late LanFakeEngineGateway gateway;
  late PairingOfferService offers;

  setUp(() {
    gateway = LanFakeEngineGateway(lanSharing: listeningSharing);
    offers = PairingOfferService(cancelPairing: gateway.cancelPairing);
    addTearDown(offers.dispose);
  });

  ProviderContainer createLanContainer() => createContainer(
    overrides: engineOverrides(gateway: gateway, pairingOffers: offers),
  );

  test('sharing mirrors the gateway, and the switch asks it to change '
      'it', () async {
    final container = createLanContainer();
    container.listen(lanSharingProvider, (_, _) {});

    expect(container.read(lanSharingProvider).enabled, isTrue);

    await container.read(lanSharingProvider.notifier).setEnabled(false);

    expect(gateway.sharingCalls, [false]);
    expect(container.read(lanSharingProvider).enabled, isFalse);
  });

  test('the paired devices mirror the gateway, and removing one goes '
      'through it', () async {
    gateway.lanClientsNotifier.value = const [
      LanClient(id: 'a', name: 'Mac', pairedAtMs: 1),
      LanClient(id: 'b', name: 'PC', pairedAtMs: 2),
    ];
    final container = createLanContainer();
    container.listen(lanClientsProvider, (_, _) {});

    await container.read(lanClientsProvider.notifier).revoke('a');

    expect(gateway.revoked, ['a']);
    expect(container.read(lanClientsProvider).map((client) => client.id), [
      'b',
    ]);
  });

  test(
    'who is playing mirrors the gateway, and «Interrompi» goes through it',
    () async {
      gateway.lanPlaybacksNotifier.value = const [
        LanPlayback(clientId: 'a', clientName: 'Mac', fileName: 'Film.mkv'),
      ];
      final container = createLanContainer();
      container.listen(lanPlaybacksProvider, (_, _) {});

      expect(container.read(lanPlaybacksProvider).single.fileName, 'Film.mkv');

      await container.read(lanPlaybacksProvider.notifier).stop('a');

      expect(gateway.stoppedPlaybacks, ['a']);
      expect(container.read(lanPlaybacksProvider), isEmpty);
    },
  );

  test('the offer mirrors the service, and the decision re-reads it with '
      'the current sharing', () {
    final container = createLanContainer();
    container.listen(pairingOfferDecisionProvider, (_, _) {});

    expect(
      container.read(pairingOfferDecisionProvider).outcome,
      PairingOfferOutcome.invalid,
      reason: 'without an offer there is nothing to pair',
    );

    offers.receive(parsePairingQuery(pairingQuery()));

    expect(
      container.read(pairingOfferProvider).status,
      PairingOfferStatus.active,
    );
    final ready = container.read(pairingOfferDecisionProvider);
    expect(ready.outcome, PairingOfferOutcome.ready);
    expect(ready.host, '192.168.1.20');

    // The Wi-Fi goes away: the same offer can no longer be paired.
    gateway.lanSharingNotifier.value = const LanSharing(
      available: true,
      enabled: true,
      listening: false,
      reason: LanSharingReason.noWifi,
    );

    expect(
      container.read(pairingOfferDecisionProvider).outcome,
      PairingOfferOutcome.noWifi,
    );
  });

  test(
    '«Abbina» hands the gateway the chosen address and the offer fields',
    () async {
      final container = createLanContainer();
      final offer = parsePairingQuery(pairingQuery())!;

      final pairing = container
          .read(pairingOfferProvider.notifier)
          .pair(offer, '192.168.1.20');
      gateway.pairingAnswer.complete(PairingOutcome.paired);
      final outcome = await pairing;

      expect(outcome, PairingOutcome.paired);
      expect(gateway.pairings.single, (
        host: '192.168.1.20',
        port: 40000,
        secret: testSecret,
        name: 'Mac di casa',
      ));
    },
  );

  test('leaving the offer cancels the pairing in progress', () {
    final container = createLanContainer();
    container.listen(pairingOfferProvider, (_, _) {});
    offers.receive(parsePairingQuery(pairingQuery()));

    container.read(pairingOfferProvider.notifier).dismiss();

    expect(
      container.read(pairingOfferProvider).status,
      PairingOfferStatus.none,
    );
    expect(gateway.cancelCalls, 1);
  });
}
