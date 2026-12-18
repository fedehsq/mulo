import 'package:amule_api/amule_api.dart';
import 'package:amule_api/testing.dart';
import 'package:flutter/widgets.dart' as widgets show debugOnRebuildDirtyWidget;
import 'package:mule/providers/retry_policy.dart';
import 'package:mule/screens/home/downloads_tab.dart';
import 'package:mule/screens/home/home_screen.dart';
import 'package:mule/screens/home/search_tab.dart';
import 'package:mule/screens/home/settings_tab.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../support/localization.dart';
import '../../support/pump.dart';
import '../../support/harness.dart';

/// The engine state with only the speeds changed: what arrives once or
/// more a second while downloading.
EngineStatus _withSpeeds(int down, int up) {
  final base = anEngineStatus();
  return EngineStatus(
    ecConnected: base.ecConnected,
    searchAllSupported: base.searchAllSupported,
    ed2k: base.ed2k,
    kad: base.kad,
    downloadSpeedBytesPerSecond: down,
    uploadSpeedBytesPerSecond: up,
    tempFreeBytes: base.tempFreeBytes,
  );
}

void main() {
  // The tabs all sit in an IndexedStack: watching the whole state rebuilt
  // all of them at every speed read, even the ones not visible. The speeds
  // are read only by the widgets that write them.
  testWidgets('a change of speeds alone does not rebuild the tabs', (
    tester,
  ) async {
    final repository = FakeEngineRepository()
      ..statusAnswer = _withSpeeds(1024, 512);
    final sync = EngineSyncService(repository: repository);
    addTearDown(sync.dispose);
    final search = SearchService(repository: repository);
    addTearDown(search.dispose);
    await sync.refreshStatus();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...engineOverrides(
            sync: sync,
            search: search,
            repository: AmuleRepository(
              apiClient: AmuleApiClient(
                dioWith(FakeTransport.json(preferencesPayload())),
              ),
              dio: dioWith(FakeTransport.json(preferencesPayload())),
            ),
          ),
        ],
        retry: noAutomaticRetry,
        child: localizedApp(const HomeScreen()),
      ),
    );
    await pumpFrames(tester);
    expect(find.textContaining('3 KB/s'), findsNothing);

    final rebuilt = <Type>{};
    widgets.debugOnRebuildDirtyWidget = (element, _) =>
        rebuilt.add(element.widget.runtimeType);
    try {
      repository.statusAnswer = _withSpeeds(3 * 1024, 2 * 1024);
      await sync.refreshStatus();
      await tester.pump();
    } finally {
      widgets.debugOnRebuildDirtyWidget = null;
    }

    // The change really reached the screen...
    expect(find.textContaining('3 KB/s'), findsWidgets);
    // ...without going through the shell or the tabs.
    expect(
      rebuilt.intersection({
        HomeScreen,
        SearchTabView,
        DownloadsTabView,
        SettingsTabView,
      }),
      isEmpty,
    );
  });
}
