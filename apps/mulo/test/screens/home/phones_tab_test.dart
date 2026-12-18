import 'dart:async';

import 'package:amule_api/amule_api.dart';
import 'package:amule_api/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mule/providers/amule_providers.dart';
import 'package:mule/providers/retry_policy.dart';
import 'package:mule/router/router.dart';
import 'package:mule/router/routes.dart';
import 'package:mule/screens/home/phones_tab.dart';
import 'package:mule/screens/home/settings_tab.dart';
import 'package:mulo_shared/models/paired_phones.dart';
import 'package:mulo_shared/testing.dart';

import '../../support/harness.dart';
import '../../support/localization.dart';
import '../../support/navigation.dart';
import '../../support/pump.dart';

class _NoPreferences extends EnginePreferencesController {
  @override
  Future<Never> build() => Completer<Never>().future;
}

void main() {
  late FakeEngineRepository repository;

  setUp(() => repository = FakeEngineRepository());

  /// The home with the real router; the phones' screens are stubs, because
  /// here what is tested is that they are reached.
  Future<GoRouter> pumpHome(
    WidgetTester tester, {
    FakePairedPhonesService? phones,
  }) async {
    final router = createRouter(
      phoneClient: true,
      stubs: {
        Routes.phoneFiles: (context, state) =>
            Text('stub file ${state.pathParameters['pin']}'),
        Routes.phonePairing: (context, state) => const Text('stub QR'),
      },
    );
    addTearDown(router.dispose);
    final sync = EngineSyncService(repository: repository);
    addTearDown(sync.dispose);
    final search = SearchService(repository: repository);
    addTearDown(search.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...engineOverrides(sync: sync, search: search, pairedPhones: phones),
          enginePreferencesControllerProvider.overrideWith(_NoPreferences.new),
        ],
        retry: noAutomaticRetry,
        child: localizedRouterApp(router),
      ),
    );
    await pumpFrames(tester);
    return router;
  }

  Future<void> openTab(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await pumpFrames(tester);
  }

  testWidgets('where this device is not a client, the tab is not there', (
    tester,
  ) async {
    await pumpHome(tester);

    expect(find.text('Sul telefono'), findsNothing);
    expect(find.byType(PhonesTabView, skipOffstage: false), findsNothing);
  });

  testWidgets('the tab sits before the settings, which stay reachable', (
    tester,
  ) async {
    await pumpHome(tester, phones: FakePairedPhonesService());

    await openTab(tester, 'Sul telefono');
    expect(find.byType(PhonesTabView), findsOneWidget);
    expect(find.text('Non hai ancora abbinato un telefono.'), findsOneWidget);

    await openTab(tester, 'Impostazioni');
    expect(find.byType(SettingsTabView), findsOneWidget);
    expect(find.byType(PhonesTabView), findsNothing);
  });

  testWidgets('a phone opens its files, and «Abbina un telefono» the QR', (
    tester,
  ) async {
    final router = await pumpHome(
      tester,
      phones: FakePairedPhonesService(phones: [testPhone()]),
    );
    await openTab(tester, 'Sul telefono');

    expect(find.text('Galaxy di casa'), findsOneWidget);
    await tester.tap(find.text('Galaxy di casa'));
    await pumpFrames(tester);
    expect(currentLocation(router), Routes.phoneFilesOf(testPhonePin));

    router.pop();
    await pumpFrames(tester);
    await tester.tap(find.text('Abbina un telefono'));
    await pumpFrames(tester);
    expect(currentLocation(router), Routes.phonePairing);
  });

  testWidgets(
    'a keychain that does not answer says so, and «Riprova» re-reads',
    (tester) async {
      final phones = FakePairedPhonesService(status: PairedPhonesStatus.failed);
      await pumpHome(tester, phones: phones);
      await openTab(tester, 'Sul telefono');

      expect(
        find.text('Non riesco a leggere i telefoni abbinati dal portachiavi.'),
        findsOneWidget,
      );
      expect(find.text('Non hai ancora abbinato un telefono.'), findsNothing);

      await tester.tap(find.text('Riprova'));
      await pumpFrames(tester);
      expect(phones.reloads, 1);
    },
  );
}
