import 'dart:async';

import 'package:amule_lan/models.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mulo_shared/models/paired_phones.dart';
import 'package:mulo_shared/testing.dart';
import 'package:mulo_tv/router/routes.dart';

import '../../support/focus.dart';
import '../../support/harness.dart';
import '../../support/pump.dart';

void main() {
  late FakePairedPhonesService phones;

  setUp(() => phones = FakePairedPhonesService(phones: [testPhone()]));

  final stubs = <String, GoRouterWidgetBuilder>{
    Routes.phonePlay: (_, state) =>
        Text('stub player ${state.pathParameters['fileId']}'),
    Routes.pairing: (_, _) => const Text('stub QR'),
  };

  /// The phone's files opened from the (real) list, with `push` as it does.
  Future<void> pumpFiles(WidgetTester tester) async {
    final router = await pumpTv(
      tester,
      overrides: tvOverrides(phones: phones),
      stubs: stubs,
    );
    unawaited(router.push<void>(Routes.phoneFilesOf(testPhonePin)));
    await pumpFrames(tester);
  }

  testWidgets('the list: name, kind and size; the first focused, OK opens it '
      'in the player', (tester) async {
    phones.filesAnswer = PhoneFilesLoaded([
      testPhoneFile(),
      testPhoneFile(
        id: 'b' * 32,
        name: 'Canzone.mp3',
        sizeBytes: 2048,
        kind: PhoneFileKind.audio,
      ),
    ]);
    await pumpFiles(tester);

    expect(find.text('Galaxy di casa'), findsOneWidget);
    expect(find.text('Video · 1,0 MB'), findsOneWidget);
    expect(find.text('Audio · 2 KB'), findsOneWidget);
    expect(focusedText(), 'Film.mkv');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await pumpFrames(tester);
    expect(focusedText(), 'Canzone.mp3');
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await pumpFrames(tester);
    expect(find.text('stub player ${'b' * 32}'), findsOneWidget);
  });

  testWidgets('with files, «Dimentica» is one step above the first', (
    tester,
  ) async {
    phones.filesAnswer = PhoneFilesLoaded([testPhoneFile()]);
    await pumpFiles(tester);
    expect(focusedText(), 'Film.mkv');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await pumpFrames(tester);
    expect(focusedText(), 'Dimentica');

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await pumpFrames(tester);
    expect(find.text('Dimenticare «Galaxy di casa»?'), findsOneWidget);
  });

  testWidgets('not found: the hint, and «Riprova» focused', (tester) async {
    phones.filesAnswer = const PhoneFilesNotFound();
    await pumpFiles(tester);

    expect(find.text('Non trovo il telefono.'), findsOneWidget);
    expect(find.textContaining('stessa rete di casa della TV'), findsOneWidget);
    expect(focusedText(), 'Riprova');

    phones.filesAnswer = PhoneFilesLoaded([testPhoneFile()]);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await pumpFrames(tester);
    expect(phones.filesCalls, 2);
    expect(find.text('Film.mkv'), findsOneWidget);
  });

  testWidgets('revoked: «Dimentica» asks first, starting on «Annulla»', (
    tester,
  ) async {
    phones.filesAnswer = const PhoneFilesRevoked();
    await pumpFiles(tester);

    expect(find.textContaining('ha tolto la TV'), findsOneWidget);
    expect(focusedText(), 'Abbina di nuovo');

    await tester.tap(find.widgetWithText(OutlinedButton, 'Dimentica'));
    await pumpFrames(tester);
    expect(find.text('Dimenticare «Galaxy di casa»?'), findsOneWidget);
    expect(focusedText(), 'Annulla');

    // One OK too many forgets nothing.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await pumpFrames(tester);
    expect(phones.forgotten, isEmpty);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Dimentica'));
    await pumpFrames(tester);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Dimentica').last);
    await pumpFrames(tester);
    expect(phones.forgotten, [testPhonePin]);
    // Back at the list, which is now empty.
    expect(find.textContaining('abbinane uno'), findsOneWidget);
  });

  testWidgets('«Dimentica» refused by the keychain: says so and stays', (
    tester,
  ) async {
    phones.filesAnswer = const PhoneFilesRevoked();
    phones.forgetError = Exception('denied');
    await pumpFiles(tester);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Dimentica'));
    await pumpFrames(tester);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Dimentica').last);
    await pumpFrames(tester);

    expect(tester.takeException(), isNull);
    expect(
      find.textContaining('Non sono riuscito a dimenticare il telefono'),
      findsOneWidget,
    );
    // Still on the phone's files, not back at the list.
    expect(find.textContaining('ha tolto la TV'), findsOneWidget);
  });
}
