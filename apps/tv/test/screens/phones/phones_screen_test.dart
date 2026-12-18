import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mulo_shared/models/paired_phones.dart';
import 'package:mulo_shared/testing.dart';
import 'package:mulo_tv/router/routes.dart';
import 'package:mulo_tv/widgets/common/tv_focus_card.dart';
import '../../support/focus.dart';
import '../../support/harness.dart';
import '../../support/navigation.dart';
import '../../support/pump.dart';

void main() {
  final stubs = <String, GoRouterWidgetBuilder>{
    Routes.pairing: (_, _) => const Text('stub QR'),
    Routes.phoneFiles: (_, state) =>
        Text('stub file ${state.pathParameters['pin']}'),
  };

  testWidgets('the paired phones, the first focused; OK opens it', (
    tester,
  ) async {
    final router = await pumpTv(
      tester,
      overrides: tvOverrides(
        phones: FakePairedPhonesService(
          phones: [
            testPhone(),
            testPhone(pin: 'b' * 64, name: 'Pixel'),
          ],
        ),
      ),
      stubs: stubs,
    );

    expect(find.text('Mulo. TV'), findsOneWidget);
    expect(find.text('Galaxy di casa'), findsOneWidget);
    expect(find.text('Pixel'), findsOneWidget);
    expect(find.text('Abbina un telefono'), findsOneWidget);
    expect(focusedText(), 'Galaxy di casa');

    // The down arrow moves to the next card, and OK opens it.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await pumpFrames(tester);
    expect(focusedText(), 'Pixel');
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await pumpFrames(tester);

    expect(currentLocation(router), Routes.phoneFilesOf('b' * 64));
  });

  testWidgets('no phones: only the card that pairs one, focused', (
    tester,
  ) async {
    final router = await pumpTv(
      tester,
      overrides: tvOverrides(phones: FakePairedPhonesService()),
      stubs: stubs,
    );

    expect(find.byType(TvFocusCard), findsOneWidget);
    expect(find.textContaining('abbinane uno'), findsOneWidget);
    expect(focusedText(), 'Abbina un telefono');

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await pumpFrames(tester);
    expect(currentLocation(router), Routes.pairing);
  });

  testWidgets('the keychain not answering: says so, and «Riprova»', (
    tester,
  ) async {
    final phones = FakePairedPhonesService(status: PairedPhonesStatus.failed);
    await pumpTv(
      tester,
      overrides: tvOverrides(phones: phones),
      stubs: stubs,
    );

    expect(
      find.text('Non riesco a leggere i telefoni abbinati.'),
      findsOneWidget,
    );
    // The button has the focus: OK is enough.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await pumpFrames(tester);
    expect(phones.reloads, 1);
  });
}
