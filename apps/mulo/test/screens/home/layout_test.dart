import 'dart:async';

import 'package:amule_api/amule_api.dart';
import 'package:amule_api/testing.dart';
import 'package:amule_engine/models.dart';
import 'package:amule_engine/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:mule/l10n/l10n.dart';
import 'package:mule/providers/retry_policy.dart';
import 'package:mule/screens/home/home_screen.dart';
import 'package:mule/screens/technical_details/technical_details_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../support/pump.dart';
import '../../support/harness.dart';

void main() {
  // The sentences changed and one translation is longer than the other: a text
  // overflowing on a narrow phone fails the test here, and reading a diff does not
  // show it. The width is that of small phones.
  for (final locale in appLocales) {
    testWidgets('no tab overflows at 360dp in ${locale.languageCode}', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(360, 800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final repository = FakeEngineRepository()
        ..statusAnswer = anEngineStatus(
          ed2kState: Ed2kConnectionState.disconnected,
          kadState: KadConnectionState.disabled,
          tempFreeBytes: 1024 * 1024 * 1024 * 40,
        )
        ..sharedAnswer = [
          aDownload(hash: 'c' * 32, status: DownloadStatus.completed),
          ..._completedOfEveryType,
        ]
        ..downloadsAnswer = [
          for (final (index, status) in DownloadStatus.values.indexed)
            aDownload(
              hash: '$index'.padLeft(32, 'a'),
              status: status,
              speedBytesPerSecond: 2048,
              averageSpeedBytesPerSecond: 2048,
            ),
        ]
        ..searchResults = [
          aSearchResult(),
          aSearchResult(hash: 'b' * 32, totalSources: 0, completeSources: 0),
        ];
      final sync = EngineSyncService(repository: repository);
      addTearDown(sync.dispose);
      final search = SearchService(repository: repository);
      addTearDown(search.dispose);
      await sync.refreshStatus();
      await sync.refreshDownloads();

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
          child: MaterialApp(
            locale: locale,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: appLocales,
            home: const HomeScreen(),
          ),
        ),
      );
      await pumpFrames(tester);
      await tester.enterText(find.byType(TextField), 'ubuntu');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await pumpFrames(tester);

      for (final icon in [Icons.download_outlined, Icons.tune, Icons.search]) {
        await tester.tap(find.byIcon(icon).last);
        await pumpFrames(tester);
        expect(tester.takeException(), isNull, reason: '$icon');
      }
      // Networks down: the card to reconnect is there too.
      await _visitTechnicalDetails(tester);

      await tester.tap(find.byIcon(Icons.download_outlined).last);
      await pumpFrames(tester);
      await tester.tap(
        find.text(lookupAppLocalizations(locale).downloadsTabCompleted),
      );
      await pumpFrames(tester);
      expect(tester.takeException(), isNull);
      await _scrollCompletedGroups(tester, locale);
    });
  }

  // An older person enlarges the text: 1.3 is common, 2.0 is Android's maximum.
  // A sentence that overflows does not show in a diff, and a clipped line says
  // less than it should precisely to whoever needs it most.
  const states = <String, EngineLifecycle>{
    'running': EngineLifecycle(phase: EngineRunPhase.running),
    'starting': EngineLifecycle(phase: EngineRunPhase.starting),
    'waiting for Wi-Fi': EngineLifecycle(phase: EngineRunPhase.waitingForWifi),
    'metered Wi-Fi': EngineLifecycle(
      phase: EngineRunPhase.waitingForWifi,
      onMeteredWifi: true,
      notifications: NotificationAccess.denied,
    ),
    'stopped': EngineLifecycle(phase: EngineRunPhase.stopped),
    'failed': EngineLifecycle(
      phase: EngineRunPhase.failed,
      failure: EngineFailure.storageUnavailable,
    ),
  };

  for (final locale in appLocales) {
    for (final scale in [1.3, 2.0]) {
      for (final entry in states.entries) {
        testWidgets(
          '${entry.key} at scale $scale in ${locale.languageCode}: nothing overflows',
          (tester) async {
            tester.view
              ..physicalSize = const Size(360, 800)
              ..devicePixelRatio = 1;
            tester.platformDispatcher.textScaleFactorTestValue = scale;
            addTearDown(tester.view.reset);
            addTearDown(
              tester.platformDispatcher.clearTextScaleFactorTestValue,
            );

            final finished = aDownload(
              status: DownloadStatus.completed,
              progressPercent: 100,
            );
            final repository = FakeEngineRepository()
              ..sharedAnswer = [finished, ..._completedOfEveryType]
              ..downloadsAnswer = [
                finished,
                aDownload(hash: 'c' * 32, speedBytesPerSecond: 2048),
              ];
            final sync = EngineSyncService(repository: repository);
            addTearDown(sync.dispose);
            final search = SearchService(repository: repository);
            addTearDown(search.dispose);
            await sync.refreshStatus();
            await sync.refreshDownloads();

            await tester.pumpWidget(
              ProviderScope(
                overrides: [
                  ...engineOverrides(
                    sync: sync,
                    gateway: FakeEngineGateway(
                      lifecycle: entry.value,
                      exports: FileExports(
                        tracked: true,
                        files: [
                          FileExport(
                            fileName: finished.name,
                            sizeBytes: finished.sizeBytes,
                            phase: FileExportPhase.exported,
                            canOpen: true,
                          ),
                        ],
                      ),
                    ),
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
                child: MaterialApp(
                  locale: locale,
                  localizationsDelegates: appLocalizationsDelegates,
                  supportedLocales: appLocales,
                  home: const HomeScreen(),
                ),
              ),
            );
            await pumpFrames(tester);
            expect(tester.takeException(), isNull, reason: 'header');

            // «Connessioni Mobili» sits at the bottom of the Impostazioni: the
            // lazy `ListView` does not build it until it is reached.
            if (entry.value.nativeControlAvailable) {
              await tester.tap(find.byIcon(Icons.tune).last);
              await pumpFrames(tester);
              await tester.dragUntilVisible(
                find.text(
                  lookupAppLocalizations(locale).settingsMobileDataSectionTitle,
                ),
                find.byType(ListView).hitTestable().first,
                const Offset(0, -200),
              );
              await tester.pump();
              expect(tester.takeException(), isNull, reason: 'connections');
            }

            for (final icon in [
              Icons.download_outlined,
              Icons.tune,
              Icons.search,
            ]) {
              await tester.tap(find.byIcon(icon).last);
              await pumpFrames(tester);
              expect(tester.takeException(), isNull, reason: '$icon');
            }
            await _visitTechnicalDetails(tester);

            // The privacy note at the bottom of Cerca: it was a `RichText`, which
            // does not see the text scale, and stayed tiny precisely here.
            final l10n = lookupAppLocalizations(locale);
            final privacy = find.textContaining(
              l10n.privacyFooterLead,
              findRichText: true,
            );
            await tester.dragUntilVisible(
              privacy,
              find.byType(ListView).hitTestable().first,
              const Offset(0, -200),
            );
            await tester.pump();
            expect(tester.takeException(), isNull, reason: 'privacy note');
            expect(
              tester
                  .renderObject<RenderParagraph>(privacy.first)
                  .textScaler
                  .scale(10),
              10 * scale,
            );

            // The dialogs, which at large text are the first not to fit.
            await tester.tap(find.byIcon(Icons.download_outlined));
            await pumpFrames(tester);
            // The banner at large text pushes the selector off the screen.
            await tester.dragUntilVisible(
              find.text(l10n.downloadsTabCompleted),
              find.byType(ListView).hitTestable().first,
              const Offset(0, -200),
            );
            await tester.ensureVisible(find.text(l10n.downloadsTabCompleted));
            await tester.pump();
            await tester.tap(find.text(l10n.downloadsTabCompleted));
            await pumpFrames(tester);
            expect(tester.takeException(), isNull, reason: 'completed');
            final close = find.byIcon(Icons.close);
            if (!entry.value.isHeld) {
              // Without `.first`: with the groups in front the X is not built
              // yet, and `.first` on an empty set throws.
              await tester.dragUntilVisible(
                close,
                find.byType(ListView).hitTestable().first,
                const Offset(0, -200),
              );
              await tester.ensureVisible(close.first);
              await tester.pump();
              await tester.tap(close.first);
              await pumpFrames(tester);
              expect(find.text(l10n.removeCompletedTitle), findsOneWidget);
              expect(tester.takeException(), isNull, reason: 'dialog');
              await tester.tap(find.text(l10n.removeCompletedKeep));
              await pumpFrames(tester);
            }
            await _scrollCompletedGroups(tester, locale);
          },
        );
      }
    }
  }
}

/// One completed file per type: every group title appears among the completed,
/// and the longest in the two languages is precisely the one at risk of not fitting.
final _completedOfEveryType = [
  for (final (index, name) in [
    'film.mkv',
    'canzone.mp3',
    'foto.jpg',
    'libro.epub',
    'setup.exe',
    'archivio.rar',
    'disco.iso',
    'senza-estensione',
  ].indexed)
    aDownload(
      hash: '$index'.padLeft(32, 'f'),
      name: name,
      status: DownloadStatus.completed,
      progressPercent: 100,
    ),
];

/// Scrolls the completed list to the last group: the list is lazy, and a title
/// never built cannot overflow.
Future<void> _scrollCompletedGroups(WidgetTester tester, Locale locale) async {
  await tester.dragUntilVisible(
    find.text(lookupAppLocalizations(locale).completedGroupOther),
    find.byType(ListView).hitTestable().first,
    const Offset(0, -200),
  );
  await tester.pump();
  expect(tester.takeException(), isNull, reason: 'completed groups');
}

/// Opens the technical details above the home, scrolls them to the bottom and
/// goes back.
///
/// With `Navigator` and not with the router: here the home is mounted without
/// one, and the screen under test is the layout, not the route.
Future<void> _visitTechnicalDetails(WidgetTester tester) async {
  unawaited(
    Navigator.of(tester.element(find.byType(HomeScreen))).push(
      MaterialPageRoute<void>(builder: (_) => const TechnicalDetailsScreen()),
    ),
  );
  await pumpFrames(tester);
  expect(find.byType(TechnicalDetailsScreen), findsOneWidget);
  expect(tester.takeException(), isNull, reason: 'technical details');
  await tester.drag(
    find.descendant(
      of: find.byType(TechnicalDetailsScreen),
      matching: find.byType(ListView),
    ),
    const Offset(0, -2000),
  );
  await pumpFrames(tester);
  expect(
    tester.takeException(),
    isNull,
    reason: 'technical details, at the bottom',
  );
  Navigator.of(tester.element(find.byType(TechnicalDetailsScreen))).pop();
  await pumpFrames(tester);
}
