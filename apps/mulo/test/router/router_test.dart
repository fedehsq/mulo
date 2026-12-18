import 'package:amule_lan/models.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:mule/router/router.dart';
import 'package:mule/router/routes.dart';
import 'package:mule/screens/home/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:mule/providers/phone_pairing_session_factory.dart';
import 'package:mule/providers/retry_policy.dart';

import '../support/harness.dart';
import '../support/lan.dart';
import '../support/localization.dart';
import '../support/navigation.dart';
import '../support/pump.dart';

void main() {
  testWidgets('a stub destination takes the place of the screen, not of '
      'the route', (WidgetTester tester) async {
    // The shape a screen test takes: the graph is the real one, the
    // destination is a placeholder, and the assertion is on the route
    // reached. Here the stub goes on the home, the initial route: the router
    // gets there, and draws the placeholder instead of the `HomeScreen`.
    final router = createRouter(
      stubs: {Routes.home: (context, state) => const Placeholder()},
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(localizedRouterApp(router));
    await pumpFrames(tester);

    expect(currentLocation(router), Routes.home);
    expect(find.byType(Placeholder), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);
  });

  group('the pairing link', () {
    Future<(GoRouter, List<PairingOffer?>)> pumpRouter(
      WidgetTester tester,
    ) async {
      final received = <PairingOffer?>[];
      final router = createRouter(
        stubs: {
          Routes.home: (context, state) => const Text('stub home'),
          Routes.pairConfirm: (context, state) => const Text('stub confirm'),
        },
        onPairingLink: received.add,
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(localizedRouterApp(router));
      await pumpFrames(tester);
      return (router, received);
    }

    testWidgets('hands over the offer and goes to the confirmation, without '
        'the secret in the location', (tester) async {
      final (router, received) = await pumpRouter(tester);

      // As the platform delivers it: the navigation channel's message, which
      // go_router receives as a `go`.
      await tester.binding.handlePushRoute(
        '${Routes.pairLink}?${pairingQuery()}',
      );
      await pumpFrames(tester);

      expect(currentLocation(router), Routes.pairConfirm);
      expect(find.text('stub confirm'), findsOneWidget);
      final offer = received.single!;
      expect(offer.hosts, ['192.168.1.20']);
      expect(offer.port, 40000);
      expect(offer.secret, testSecret);
      expect(offer.name, 'Mac di casa');
      // Neither in the location nor in the stack: going back does not find
      // it again.
      expect(
        router.routerDelegate.currentConfiguration.uri.toString(),
        isNot(contains(testSecret)),
      );
      expect(router.canPop(), isFalse);
    });

    testWidgets('a refused link arrives as `null`, on the same '
        'confirmation', (tester) async {
      final (router, received) = await pumpRouter(tester);

      router.go('${Routes.pairLink}?${pairingQuery(secret: 'corto')}');
      await pumpFrames(tester);

      expect(currentLocation(router), Routes.pairConfirm);
      expect(received, [null]);
    });

    testWidgets('the confirmation does not re-read the query: one gets there '
        'without handing over anything', (tester) async {
      final (router, received) = await pumpRouter(tester);

      router.go(Routes.pairConfirm);
      await pumpFrames(tester);

      expect(currentLocation(router), Routes.pairConfirm);
      expect(received, isEmpty);
    });
  });

  group('the home sharing client routes', () {
    // On the phone the activity is exported: an explicit intent from another
    // app reaches any route. Without the client, `/phones/pair` would open a
    // real listener on the LAN, and the others would throw.
    testWidgets('where this device is not a client, they go back home '
        'and open no listener', (tester) async {
      var sessions = 0;
      final router = createRouter(
        stubs: {Routes.home: (context, state) => const Text('stub home')},
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...engineOverrides(),
            phonePairingSessionFactoryProvider.overrideWithValue(() {
              sessions += 1;
              throw StateError('no client');
            }),
          ],
          retry: noAutomaticRetry,
          child: localizedRouterApp(router),
        ),
      );
      await pumpFrames(tester);

      for (final location in [
        Routes.phonePairing,
        Routes.phoneFilesOf('x'),
        Routes.phonePlayOf('x', 'y'),
      ]) {
        await tester.binding.handlePushRoute(location);
        await pumpFrames(tester);

        expect(currentLocation(router), Routes.home, reason: location);
        expect(find.text('stub home'), findsOneWidget, reason: location);
      }
      expect(sessions, 0);
    });

    testWidgets('where it is a client, they are reachable', (tester) async {
      final router = createRouter(
        phoneClient: true,
        stubs: {
          Routes.home: (context, state) => const Text('stub home'),
          Routes.phonePairing: (context, state) => const Text('stub QR'),
        },
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(localizedRouterApp(router));
      router.go(Routes.phonePairing);
      await pumpFrames(tester);

      expect(currentLocation(router), Routes.phonePairing);
      expect(find.text('stub QR'), findsOneWidget);
    });
  });
}
