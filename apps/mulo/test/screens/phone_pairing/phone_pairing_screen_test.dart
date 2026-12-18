import 'dart:async';

import 'package:amule_lan/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mule/providers/phone_pairing_session_factory.dart';
import 'package:mule/providers/retry_policy.dart';
import 'package:mule/router/router.dart';
import 'package:mule/router/routes.dart';
import 'package:mule/screens/phone_pairing/widgets/pairing_qr.dart';
import 'package:mulo_shared/services/phone_pairing_session.dart';
import 'package:mulo_shared/testing.dart';

import '../../support/harness.dart';
import '../../support/localization.dart';
import '../../support/navigation.dart';
import '../../support/pump.dart';

void main() {
  late FakePairingListener listener;

  setUp(() => listener = FakePairingListener());

  /// The QR opened from the home (a stub), with the real router; the listener
  /// is fake, the session's clock is the test's fake one.
  Future<GoRouter> pumpPairing(WidgetTester tester) async {
    final router = createRouter(
      phoneClient: true,
      stubs: {
        Routes.home: (context, state) => const Text('stub casa'),
        Routes.phoneFiles: (context, state) =>
            Text('stub file ${state.pathParameters['pin']}'),
      },
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...engineOverrides(),
          phonePairingSessionFactoryProvider.overrideWithValue(
            () => PhonePairingSession(
              listener: listener,
              onPaired: () {},
              now: tester.binding.clock.now,
            ),
          ),
        ],
        retry: noAutomaticRetry,
        child: localizedRouterApp(router),
      ),
    );
    await pumpFrames(tester);
    unawaited(router.push<void>(Routes.phonePairing));
    await pumpFrames(tester);
    return router;
  }

  testWidgets('the QR, how to pair it and the countdown', (tester) async {
    await pumpPairing(tester);

    expect(find.byType(PairingQr), findsOneWidget);
    expect(find.textContaining('inquadra questo codice'), findsOneWidget);
    expect(find.textContaining('come una password'), findsOneWidget);
    expect(find.text('Il codice scade fra 2:00'), findsOneWidget);

    await tester.pump(const Duration(seconds: 15));

    expect(find.text('Il codice scade fra 1:45'), findsOneWidget);
  });

  testWidgets('expired: the firewall advice, and a new code', (tester) async {
    await pumpPairing(tester);
    listener.emit(const PairingExpired());
    await pumpFrames(tester);

    expect(find.byType(PairingQr), findsNothing);
    expect(find.textContaining('Il codice è scaduto'), findsOneWidget);
    expect(find.textContaining('firewall'), findsOneWidget);
    expect(find.textContaining('«pubblica»'), findsOneWidget);

    await tester.tap(find.text('Mostra un nuovo codice'));
    await pumpFrames(tester);

    expect(listener.opens, 2);
    expect(find.byType(PairingQr), findsOneWidget);
  });

  testWidgets('a rejected claim says to check the phone', (tester) async {
    await pumpPairing(tester);
    listener.emit(const PairingClaiming('Galaxy di casa'));
    await pumpFrames(tester);
    expect(find.textContaining('«Galaxy di casa» ha risposto'), findsOneWidget);

    listener.emit(const PairingFailed(PairingFailure.claimRejected));
    await pumpFrames(tester);

    expect(find.textContaining('ha rifiutato l\'abbinamento'), findsOneWidget);
    expect(find.text('Mostra un nuovo codice'), findsOneWidget);
  });

  testWidgets('paired: «Vedi i file» opens the phone instead of the QR', (
    tester,
  ) async {
    final router = await pumpPairing(tester);
    listener.emit(PairingSucceeded(testPhone()));
    await pumpFrames(tester);

    expect(find.text('Abbinato con «Galaxy di casa».'), findsOneWidget);
    await tester.tap(find.text('Vedi i file'));
    await pumpFrames(tester);

    expect(currentLocation(router), Routes.phoneFilesOf(testPhonePin));
    router.pop();
    await pumpFrames(tester);
    expect(currentLocation(router), Routes.home);
  });

  testWidgets('leaving the screen closes the listener', (tester) async {
    final router = await pumpPairing(tester);
    expect(listener.closes, 0);

    router.pop();
    await pumpFrames(tester);

    expect(listener.closes, 1, reason: 'the LAN listener lives with the QR');
  });
}
