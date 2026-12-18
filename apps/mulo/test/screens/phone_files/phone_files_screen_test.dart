import 'dart:async';

import 'package:amule_lan/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mule/providers/retry_policy.dart';
import 'package:mule/router/router.dart';
import 'package:mule/router/routes.dart';
import 'package:mulo_shared/models/paired_phones.dart';
import 'package:mulo_shared/testing.dart';

import '../../support/harness.dart';
import '../../support/localization.dart';
import '../../support/navigation.dart';
import '../../support/pump.dart';

void main() {
  late FakePairedPhonesService phones;

  setUp(() => phones = FakePairedPhonesService(phones: [testPhone()]));

  /// The phone's files opened from the home (a stub), with the real router.
  Future<GoRouter> pumpFiles(WidgetTester tester) async {
    final router = createRouter(
      phoneClient: true,
      stubs: {
        Routes.home: (context, state) => const Text('stub casa'),
        Routes.phonePlay: (context, state) =>
            Text('stub player ${state.pathParameters['fileId']}'),
        Routes.phonePairing: (context, state) => const Text('stub QR'),
      },
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: engineOverrides(pairedPhones: phones),
        retry: noAutomaticRetry,
        child: localizedRouterApp(router),
      ),
    );
    await pumpFrames(tester);
    // With `push`, as from the tab: «Dimentica» must be able to go back.
    unawaited(router.push<void>(Routes.phoneFilesOf(testPhonePin)));
    await pumpFrames(tester);
    return router;
  }

  testWidgets('the list: name, type and size; a tap opens the player', (
    tester,
  ) async {
    phones.filesAnswer = PhoneFilesLoaded([
      testPhoneFile(),
      testPhoneFile(
        id: 'b' * 32,
        name: 'Canzone.mp3',
        sizeBytes: 2048,
        kind: PhoneFileKind.audio,
      ),
    ]);
    final router = await pumpFiles(tester);

    expect(find.text('Galaxy di casa'), findsOneWidget);
    expect(find.text('Film.mkv'), findsOneWidget);
    expect(find.text('Video · 1,0 MB'), findsOneWidget);
    expect(find.text('Audio · 2 KB'), findsOneWidget);

    await tester.tap(find.text('Film.mkv'));
    await pumpFrames(tester);
    expect(
      currentLocation(router),
      Routes.phonePlayOf(testPhonePin, testPhoneFile().id),
    );
  });

  testWidgets('not found: the advice, «Riprova» and «Abbina di nuovo»', (
    tester,
  ) async {
    phones.filesAnswer = const PhoneFilesNotFound();
    final router = await pumpFiles(tester);

    expect(find.text('Non trovo il telefono.'), findsOneWidget);
    expect(find.textContaining('abbinalo di nuovo'), findsOneWidget);

    // While it searches again, the previous outcome and its buttons disappear.
    phones
      ..filesAnswer = PhoneFilesLoaded([testPhoneFile()])
      ..filesHold = Completer();
    await tester.tap(find.widgetWithText(FilledButton, 'Riprova'));
    await pumpFrames(tester);
    expect(find.text('Cerco il telefono…'), findsOneWidget);
    expect(find.text('Non trovo il telefono.'), findsNothing);
    expect(find.text('Abbina di nuovo'), findsNothing);

    phones.filesHold!.complete();
    phones.filesHold = null;
    await pumpFrames(tester);
    expect(find.text('Film.mkv'), findsOneWidget);
    expect(phones.filesCalls, 2);

    phones.filesAnswer = const PhoneFilesNotFound();
    await tester.tap(find.byTooltip('Riprova'));
    await pumpFrames(tester);
    await tester.tap(find.text('Abbina di nuovo'));
    await pumpFrames(tester);
    expect(currentLocation(router), Routes.phonePairing);
  });

  testWidgets('revoked: says so, and does not re-pair by itself', (
    tester,
  ) async {
    phones.filesAnswer = const PhoneFilesRevoked();
    await pumpFiles(tester);

    expect(find.textContaining('ha tolto questo computer'), findsOneWidget);
    expect(find.text('Abbina di nuovo'), findsOneWidget);
    expect(phones.forgotten, isEmpty);
  });

  testWidgets('«Dimentica» asks, then removes it and goes back', (
    tester,
  ) async {
    final router = await pumpFiles(tester);

    await tester.tap(find.byTooltip('Dimentica'));
    await pumpFrames(tester);
    expect(find.text('Dimenticare «Galaxy di casa»?'), findsOneWidget);

    await tester.tap(find.text('Annulla'));
    await pumpFrames(tester);
    expect(phones.forgotten, isEmpty);

    await tester.tap(find.byTooltip('Dimentica'));
    await pumpFrames(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Dimentica'));
    await pumpFrames(tester);

    expect(phones.forgotten, [testPhonePin]);
    expect(currentLocation(router), Routes.home);
  });

  testWidgets('«Dimentica» refused by the keychain: says so and stays', (
    tester,
  ) async {
    phones.forgetError = Exception('denied');
    final router = await pumpFiles(tester);

    await tester.tap(find.byTooltip('Dimentica'));
    await pumpFrames(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Dimentica'));
    await pumpFrames(tester);

    expect(tester.takeException(), isNull);
    expect(
      find.textContaining('Non sono riuscito a dimenticare il telefono'),
      findsOneWidget,
    );
    expect(currentLocation(router), Routes.phoneFilesOf(testPhonePin));
  });
}
