import 'package:amule_api/amule_api.dart';
import 'package:amule_api/testing.dart';
import 'package:amule_engine/models.dart';
import 'package:amule_engine/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:mule/l10n/l10n.dart';
import 'package:mule/providers/retry_policy.dart';
import 'package:mule/screens/technical_details/technical_details_screen.dart';

import '../../support/pump.dart';
import '../../support/harness.dart';

/// A list with the cases that widen a card: a long name, a missing one,
/// unknown numbers, the connected server.
final _servers = [
  anEd2kServer(
    ecid: 1,
    name: 'eMule Security No1 — server principale europeo',
    address: '85.17.116.222:6082',
    priority: ServerPriority.high,
  ),
  anEd2kServer(ecid: 2, name: '', userCount: null, fileCount: null, pingMs: 0),
  anEd2kServer(ecid: 3, priority: ServerPriority.low, pingMs: 999),
];

void main() {
  // The server cards have three buttons and a row of numbers: on a narrow
  // phone, with enlarged text and in the longest language, they are the first
  // to overflow. And the dialogs with their fields, which do not fit at large text.
  const states = <String, EngineLifecycle>{
    'running': EngineLifecycle(phase: EngineRunPhase.running),
    'metered Wi-Fi': EngineLifecycle(
      phase: EngineRunPhase.waitingForWifi,
      onMeteredWifi: true,
    ),
    'stopped': EngineLifecycle(phase: EngineRunPhase.stopped),
  };

  for (final locale in appLocales) {
    for (final scale in [1.0, 1.3, 2.0]) {
      for (final entry in states.entries) {
        testWidgets(
          '${entry.key} at 360dp, scale $scale, in ${locale.languageCode}: '
          'nothing overflows',
          (tester) async {
            tester.view
              ..physicalSize = const Size(360, 800)
              ..devicePixelRatio = 1;
            tester.platformDispatcher.textScaleFactorTestValue = scale;
            addTearDown(tester.view.reset);
            addTearDown(
              tester.platformDispatcher.clearTextScaleFactorTestValue,
            );
            final l10n = lookupAppLocalizations(locale);

            final repository = FakeEngineRepository()
              ..statusAnswer = anEngineStatus(
                serverAddress: '85.17.116.222:6082',
              )
              ..serversAnswer = _servers;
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
                    gateway: FakeEngineGateway(lifecycle: entry.value),
                    search: search,
                    repository: repository,
                  ),
                ],
                retry: noAutomaticRetry,
                child: MaterialApp(
                  locale: locale,
                  localizationsDelegates: appLocalizationsDelegates,
                  supportedLocales: appLocales,
                  home: const TechnicalDetailsScreen(),
                ),
              ),
            );
            await pumpFrames(tester);
            expect(tester.takeException(), isNull, reason: 'at the top');

            // Down in steps, looking at each one: the `ListView` builds only
            // what is visible, and a single drag would skip the cards in the
            // middle.
            final list = find.byType(ListView);
            for (var step = 0; step < 12; step++) {
              await tester.drag(list, const Offset(0, -300));
              await pumpFrames(tester);
              expect(tester.takeException(), isNull, reason: 'step $step');
            }

            if (entry.value.isHeld) return;

            // The dialogs, with the screen at the bottom: the buttons are there.
            for (final open in [
              l10n.actionAddServer,
              l10n.actionUpdateServerList,
              l10n.actionUpdateKadNodes,
              l10n.actionBootstrapKad,
            ]) {
              await tester.dragUntilVisible(
                find.text(open),
                list,
                const Offset(0, 200),
              );
              await tester.tap(find.text(open));
              await pumpFrames(tester);
              expect(tester.takeException(), isNull, reason: open);
              await tester.tap(find.text(l10n.actionCancel));
              await pumpFrames(tester);
            }
          },
        );
      }
    }
  }
}
