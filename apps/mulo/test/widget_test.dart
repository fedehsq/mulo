import 'package:amule_api/amule_api.dart';
import 'package:amule_api/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mule/main.dart';
import 'package:mule/providers/amule_providers.dart';
import 'package:mule/providers/app_router.dart';
import 'package:mule/providers/retry_policy.dart';
import 'package:mule/router/router.dart';
import 'package:mule/router/routes.dart';
import 'package:mule/screens/home/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'support/localization.dart';
import 'support/navigation.dart';
import 'support/pump.dart';
import 'support/harness.dart';

class _FakeEngineStatusNotifier extends EngineStatusNotifier {
  @override
  SyncedValue<EngineStatus> build() => const SyncedData(
    EngineStatus(
      ecConnected: true,
      searchAllSupported: true,
      ed2k: Ed2kConnectionStatus(
        state: Ed2kConnectionState.connected,
        highId: false,
        serverName: 'ed2k-rust',
        serverAddress: '85.17.116.222:6082',
        users: 45600,
        files: 12000000,
      ),
      kad: KadConnectionStatus(
        state: KadConnectionState.connected,
        firewalledTcp: true,
        users: 105000,
        files: 33700000,
      ),
      downloadSpeedBytesPerSecond: 2516582,
      uploadSpeedBytesPerSecond: 460800,
    ),
  );
}

class _FakeDownloadsController extends DownloadsController {
  @override
  SyncedValue<List<DownloadItem>> build() => const SyncedData(<DownloadItem>[
    DownloadItem(
      hash: '0123456789ABCDEF0123456789ABCDEF',
      name: 'ubuntu-24.04.1-desktop-amd64.iso',
      sizeBytes: 2791728742,
      completedBytes: 1395864371,
      speedBytesPerSecond: 1048576,
      status: DownloadStatus.downloading,
      progressPercent: 50,
      totalSources: 39,
      transferringSources: 4,
    ),
  ]);
}

class _FakePreferencesController extends EnginePreferencesController {
  @override
  Future<EnginePreferences> build() async => anEnginePreferences(
    incomingPath: '/data/user/0/app/files/amule/Incoming',
    tempPath: '/data/user/0/app/files/amule/Temp',
  );
}

void main() {
  testWidgets('the app shows the 3 tabs (Cerca, Download, Impostazioni) '
      'and reaches the technical details from the header pill', (
    WidgetTester tester,
  ) async {
    tester.binding.platformDispatcher.localesTestValue = const [testLocale];
    addTearDown(tester.binding.platformDispatcher.clearLocalesTestValue);

    final router = createRouter();
    addTearDown(router.dispose);
    final engineSync = EngineSyncService(repository: FakeEngineRepository());
    addTearDown(engineSync.dispose);
    final search = SearchService(repository: FakeEngineRepository());
    addTearDown(search.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appRouterProvider.overrideWithValue(router),
          ...engineOverrides(
            sync: engineSync,
            search: search,
            repository: FakeEngineRepository(),
          ),
          engineStatusProvider.overrideWith(_FakeEngineStatusNotifier.new),
          downloadsControllerProvider.overrideWith(
            _FakeDownloadsController.new,
          ),
          enginePreferencesControllerProvider.overrideWith(
            _FakePreferencesController.new,
          ),
        ],
        retry: noAutomaticRetry,
        child: const App(),
      ),
    );
    await pumpFrames(tester);

    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('Mulo.'), findsOneWidget);
    expect(find.text('Connesso'), findsOneWidget);

    // Tab 2: Download
    await tester.tap(find.byIcon(Icons.download_outlined));
    await pumpFrames(tester);
    expect(find.text('ubuntu-24.04.1-desktop-amd64.iso'), findsOneWidget);
    // The network worldwide, at the bottom of the Download tab.
    final world = find.text('La rete nel mondo', skipOffstage: false);
    await tester.dragUntilVisible(
      world,
      find.byType(ListView).hitTestable().first,
      const Offset(0, -200),
    );
    await tester.pump();
    expect(find.text('45,7\u00A0Mln', skipOffstage: false), findsOneWidget);
    expect(find.textContaining('151', skipOffstage: false), findsOneWidget);

    // Tab 3: Impostazioni
    await tester.tap(find.byIcon(Icons.tune).last);
    await pumpFrames(tester);
    expect(find.text('Automatico', skipOffstage: false), findsOneWidget);
    expect(find.textContaining('5 GB', skipOffstage: false), findsOneWidget);

    // The status pill leads to the technical details.
    expect(find.textContaining('ed2k-rust'), findsNothing);
    await tester.tap(find.text('Connesso').first);
    await pumpFrames(tester);
    expect(currentLocation(router), Routes.technicalDetails);
    // At the bottom, below servers and Kad.

    final ed2k = find.textContaining('ed2k-rust', skipOffstage: false);
    await tester.dragUntilVisible(
      ed2k,
      find.byType(ListView).hitTestable().first,
      const Offset(0, -200),
    );
    expect(ed2k, findsOneWidget);
  });
}
