import 'dart:async';

import 'package:amule_lan/models.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mulo_shared/testing.dart';
import 'package:mulo_tv/router/routes.dart';
import 'package:mulo_tv/screens/pairing/widgets/pairing_qr.dart';

import '../../support/focus.dart';
import '../../support/harness.dart';
import '../../support/pump.dart';

void main() {
  late FakePairingListener listener;

  setUp(() => listener = FakePairingListener());

  /// The QR opened from the (real) list, with the fake listener and the
  /// test's fake clock.
  Future<void> pumpPairing(WidgetTester tester) async {
    final router = await pumpTv(
      tester,
      overrides: tvOverrides(
        phones: FakePairedPhonesService(phones: [testPhone()]),
        listener: listener,
        now: tester.binding.clock.now,
      ),
      stubs: {
        Routes.phoneFiles: (_, state) =>
            Text('stub file ${state.pathParameters['pin']}'),
      },
    );
    unawaited(router.push<void>(Routes.pairing));
    await pumpFrames(tester);
  }

  testWidgets('the QR, the instructions and the countdown; the focus on '
      '«Annulla», which goes back to the list', (tester) async {
    await pumpPairing(tester);

    expect(find.byType(PairingQr), findsOneWidget);
    expect(find.textContaining('inquadra questo codice'), findsOneWidget);
    expect(find.text('Il codice scade fra 2:00'), findsOneWidget);
    expect(focusedText(), 'Annulla');

    await tester.pump(const Duration(seconds: 15));
    expect(find.text('Il codice scade fra 1:45'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await pumpFrames(tester);
    expect(find.byType(PairingQr), findsNothing);
    expect(find.text('Galaxy di casa'), findsOneWidget);
    // The LAN listener closes with the screen.
    expect(listener.closes, greaterThan(0));
  });

  testWidgets('expired: a new code, focused', (tester) async {
    await pumpPairing(tester);
    listener.emit(const PairingExpired());
    await pumpFrames(tester);

    expect(find.byType(PairingQr), findsNothing);
    expect(focusedText(), 'Mostra un nuovo codice');

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await pumpFrames(tester);
    expect(listener.opens, 2);
    expect(find.byType(PairingQr), findsOneWidget);
  });

  testWidgets('paired: «Vedi i file» in place of the QR', (tester) async {
    await pumpPairing(tester);
    listener.emit(PairingSucceeded(testPhone()));
    await pumpFrames(tester);

    expect(find.text('Abbinato con «Galaxy di casa».'), findsOneWidget);
    expect(focusedText(), 'Vedi i file');

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await pumpFrames(tester);
    expect(find.text('stub file $testPhonePin'), findsOneWidget);
  });

  testWidgets('a failure says so, in the TV\'s text', (tester) async {
    await pumpPairing(tester);
    listener.emit(const PairingFailed(PairingFailure.noAddress));
    await pumpFrames(tester);

    expect(
      find.textContaining('La TV non ha un indirizzo sulla rete di casa'),
      findsOneWidget,
    );
    expect(focusedText(), 'Mostra un nuovo codice');
  });
}
