import 'package:amule_engine/models.dart';
import 'package:amule_lan/amule_lan.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mule/providers/retry_policy.dart';
import 'package:mule/router/router.dart';
import 'package:mule/router/routes.dart';

import '../../support/harness.dart';
import '../../support/lan.dart';
import '../../support/localization.dart';
import '../../support/navigation.dart';
import '../../support/pump.dart';

const String _otherSecret = 'ffeeddccbbaa99887766554433221100';

void main() {
  late LanFakeEngineGateway gateway;
  late PairingOfferService offers;

  setUp(() {
    gateway = LanFakeEngineGateway(lanSharing: listeningSharing);
  });

  /// The real app from the platform to the confirmation: the home is a stub,
  /// the offer service is the real one, wired to the router as in
  /// `bootstrap()`.
  Future<GoRouter> pumpApp(WidgetTester tester) async {
    offers = PairingOfferService(cancelPairing: gateway.cancelPairing);
    addTearDown(offers.dispose);
    final router = createRouter(
      stubs: {Routes.home: (context, state) => const Text('stub casa')},
      onPairingLink: offers.receive,
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: engineOverrides(gateway: gateway, pairingOffers: offers),
        retry: noAutomaticRetry,
        child: localizedRouterApp(router),
      ),
    );
    await pumpFrames(tester);
    return router;
  }

  /// The link as the system camera delivers it.
  Future<void> openLink(WidgetTester tester, String query) async {
    await tester.binding.handlePushRoute('${Routes.pairLink}?$query');
    await pumpFrames(tester);
  }

  testWidgets('shows name and address, and «Abbina» goes through the wait to '
      'the outcome', (tester) async {
    await pumpApp(tester);
    await openLink(tester, pairingQuery());

    expect(find.text('Mac di casa'), findsOneWidget);
    expect(find.text('Indirizzo: 192.168.1.20'), findsOneWidget);
    expect(find.textContaining('Questa rete è nuova'), findsNothing);

    await tester.tap(find.text('Abbina'));
    await pumpFrames(tester);

    expect(find.text('Sto abbinando…'), findsOneWidget);
    expect(gateway.pairings.single.host, '192.168.1.20');
    expect(gateway.pairings.single.secret, testSecret);

    gateway.pairingAnswer.complete(PairingOutcome.paired);
    await pumpFrames(tester);

    expect(find.textContaining('Abbinato!'), findsOneWidget);
    expect(find.textContaining('«Mac di casa»'), findsOneWidget);

    // The offer's clock expires later: the successful outcome stays on screen,
    // asking to check the computer.
    await tester.pump(const Duration(seconds: 121));
    await pumpFrames(tester);

    expect(find.textContaining('Abbinato!'), findsOneWidget);
  });

  testWidgets('on a new network the warning is there, prominent', (
    tester,
  ) async {
    gateway.lanSharingNotifier.value = const LanSharing(
      available: true,
      enabled: true,
      listening: false,
      reason: LanSharingReason.unknownNetwork,
      wifiPrefix: '192.168.1.0/24',
    );
    await pumpApp(tester);
    await openLink(tester, pairingQuery());

    expect(
      find.text(
        'Questa rete è nuova: abbina solo se il codice è sul tuo schermo, '
        'adesso.',
      ),
      findsOneWidget,
    );
    expect(find.text('Abbina'), findsOneWidget);
  });

  testWidgets('with sharing off it is turned on from here, and the '
      'confirmation is decided again', (tester) async {
    gateway.lanSharingNotifier.value = const LanSharing(
      available: true,
      enabled: false,
      listening: false,
      reason: LanSharingReason.off,
      wifiPrefix: '192.168.1.0/24',
      onKnownNetwork: true,
    );
    await pumpApp(tester);
    await openLink(tester, pairingQuery());

    expect(find.text('Abbina'), findsNothing);
    await tester.tap(find.text('Accendi la condivisione'));
    await pumpFrames(tester);

    expect(gateway.sharingCalls, [true]);
    expect(find.text('Abbina'), findsOneWidget);
  });

  testWidgets('a computer outside the phone\'s network is not paired', (
    tester,
  ) async {
    await pumpApp(tester);
    await openLink(tester, pairingQuery(hosts: '10.0.0.5'));

    expect(
      find.text('Questo dispositivo non è sulla tua rete di casa.'),
      findsOneWidget,
    );
    expect(find.text('Abbina'), findsNothing);
  });

  testWidgets('where sharing does not exist it says so', (tester) async {
    gateway.lanSharingNotifier.value = const LanSharing.unavailable();
    await pumpApp(tester);
    await openLink(tester, pairingQuery());

    expect(
      find.text(
        'Su questo dispositivo la condivisione in casa non è disponibile.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a rejected link shows the invalid code', (tester) async {
    await pumpApp(tester);
    await openLink(tester, pairingQuery(secret: 'nonesadecimale'));

    expect(
      find.text('Questo codice non funziona: inquadralo di nuovo.'),
      findsOneWidget,
    );
  });

  testWidgets('a failed announce says to look at the computer\'s firewall', (
    tester,
  ) async {
    await pumpApp(tester);
    await openLink(tester, pairingQuery());
    await tester.tap(find.text('Abbina'));
    await pumpFrames(tester);

    gateway.pairingAnswer.complete(PairingOutcome.announceFailed);
    await pumpFrames(tester);

    expect(find.textContaining('firewall'), findsOneWidget);
  });

  testWidgets(
    'with the code expired the confirmation says so, and no longer pairs',
    (tester) async {
      await pumpApp(tester);
      await openLink(tester, pairingQuery());

      await tester.pump(const Duration(seconds: 121));
      await pumpFrames(tester);

      expect(
        find.text(
          'Il codice è scaduto: fanne mostrare uno nuovo sull\'altro schermo.',
        ),
        findsOneWidget,
      );
      expect(find.text('Abbina'), findsNothing);
    },
  );

  testWidgets('«Annulla» drops the offer, cancels the pairing and goes back '
      'home', (tester) async {
    final router = await pumpApp(tester);
    await openLink(tester, pairingQuery());
    await tester.tap(find.text('Abbina'));
    await pumpFrames(tester);

    await tester.tap(find.text('Annulla'));
    await pumpFrames(tester);

    expect(currentLocation(router), Routes.home);
    expect(offers.state.value.status, PairingOfferStatus.none);
    expect(gateway.cancelCalls, greaterThanOrEqualTo(1));
  });

  testWidgets('a new QR, with the screen open, takes the old one\'s place '
      'without inheriting its wait', (tester) async {
    await pumpApp(tester);
    await openLink(tester, pairingQuery());
    await tester.tap(find.text('Abbina'));
    await pumpFrames(tester);
    expect(find.text('Sto abbinando…'), findsOneWidget);

    await openLink(
      tester,
      pairingQuery(secret: _otherSecret, name: 'PC%20studio'),
    );

    // The same page: had the router rebuilt it, unmounting the old one would
    // have dropped the new offer.
    expect(offers.state.value.status, PairingOfferStatus.active);
    expect(offers.state.value.offer!.secret, _otherSecret);
    expect(find.text('PC studio'), findsOneWidget);
    expect(find.text('Abbina'), findsOneWidget);
    expect(find.text('Sto abbinando…'), findsNothing);
    // The old QR's pairing was cancelled by the service.
    expect(gateway.cancelCalls, 1);
  });
}
