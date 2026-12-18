import 'dart:async';

import 'package:amule_api/amule_api.dart';
import 'package:amule_api/testing.dart';
import 'package:amule_engine/models.dart';
import 'package:amule_engine/testing.dart';
import 'package:amule_engine/amule_engine.dart' show PreviewService;
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:mule/providers/amule_providers.dart';
import 'package:mule/providers/retry_policy.dart';
import 'package:mule/router/router.dart';
import 'package:mule/router/routes.dart';
import 'package:mule/screens/home/downloads_tab.dart';
import 'package:mule/theme/app_metrics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../support/localization.dart';
import '../../support/navigation.dart';
import '../../support/pump.dart';
import '../../support/harness.dart';

class _KnownPreferences extends EnginePreferencesController {
  _KnownPreferences(this.mib);

  final int mib;

  @override
  Future<EnginePreferences> build() async =>
      anEnginePreferences(minFreeSpaceMib: mib);
}

/// The preferences read once, then every re-read fails.
class _PreferencesThenFailure extends _KnownPreferences {
  _PreferencesThenFailure(super.mib);

  var _reads = 0;

  @override
  Future<EnginePreferences> build() {
    _reads++;
    if (_reads > 1) return Future.error(const UnexpectedException('re-read'));
    return super.build();
  }
}

void main() {
  late FakeEngineRepository repository;
  late FakeEngineGateway gateway;

  setUp(() {
    repository = FakeEngineRepository();
    gateway = FakeEngineGateway();
  });

  Future<void> pumpTab(
    WidgetTester tester, {
    int minFreeSpaceMib = 5120,
    bool read = true,
  }) async {
    final service = EngineSyncService(
      repository: repository,
      confirmExported: gateway.confirmExported,
    );
    addTearDown(service.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...engineOverrides(sync: service, gateway: gateway),
          enginePreferencesControllerProvider.overrideWith(
            () => _KnownPreferences(minFreeSpaceMib),
          ),
        ],
        retry: noAutomaticRetry,
        child: localizedApp(const Scaffold(body: DownloadsTabView())),
      ),
    );
    if (read) {
      await service.refreshStatus();
      await service.refreshDownloads();
    }
    await pumpFrames(tester);
  }

  group('list state', () {
    testWidgets('before the first read it does not say «nessun download»', (
      tester,
    ) async {
      await pumpTab(tester, read: false);

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.textContaining('Non sto scaricando niente'), findsNothing);
    });

    testWidgets('an error does not pass for an empty list, and is retried', (
      tester,
    ) async {
      repository.downloadsAnswer = const NetworkException('down');
      await pumpTab(tester);

      expect(find.textContaining('Non sto scaricando niente'), findsNothing);
      expect(
        find.text('Non riesco a leggere l\'elenco dei download.'),
        findsOneWidget,
      );
      // «0» next to the error would say there are no downloads.
      expect(find.text('—'), findsNWidgets(2));
      expect(find.text('0'), findsNothing);

      repository.downloadsAnswer = [aDownload(name: 'tornato.iso')];
      await tester.ensureVisible(find.text('Riprova'));
      await tester.pump();
      await tester.tap(find.text('Riprova'));
      await pumpFrames(tester);

      expect(find.text('tornato.iso'), findsOneWidget);
    });
  });

  group('the sentence of each download', () {
    Future<void> expectStatusText(
      WidgetTester tester,
      DownloadStatus status,
      String text,
    ) async {
      repository.downloadsAnswer = [aDownload(status: status)];
      await pumpTab(tester);
      expect(find.textContaining(text), findsOneWidget, reason: '$status');
    }

    const cases = {
      DownloadStatus.hashing: 'Sto controllando il file',
      DownloadStatus.allocating: 'Sto preparando lo spazio',
      DownloadStatus.paused: 'In pausa',
      DownloadStatus.stopped: 'In pausa',
      DownloadStatus.completing: 'sto salvando il file',
      DownloadStatus.erroneous: 'si è bloccato per un errore',
      DownloadStatus.insufficientDisk: 'Spazio quasi finito',
      DownloadStatus.unknown: 'Non riesco a capire',
    };
    cases.forEach((status, text) {
      testWidgets('$status', (tester) async {
        await expectStatusText(tester, status, text);
      });
    });

    // The explaining sentences («in fila», «nessuno lo ha», «sto scaricando»)
    // are gone: without a measured time the row stays empty.
    testWidgets('waiting, with or without sources: no sentence', (
      tester,
    ) async {
      repository.downloadsAnswer = [
        aDownload(status: DownloadStatus.waiting),
        aDownload(
          hash: 'b' * 32,
          status: DownloadStatus.waiting,
          totalSources: 0,
          unavailableSources: 0,
        ),
      ];
      await pumpTab(tester);

      expect(find.textContaining('Sei in fila'), findsNothing);
      expect(find.textContaining('nessuno ha questo file'), findsNothing);
    });

    testWidgets('without a measured average there is no time', (tester) async {
      repository.downloadsAnswer = [aDownload(speedBytesPerSecond: 2048)];
      await pumpTab(tester);

      expect(find.text('Sto scaricando'), findsNothing);
      expect(find.textContaining('Manca'), findsNothing);
    });

    testWidgets('with a measured average: the time left', (tester) async {
      // 30 MiB left at 1 MiB/s: half a minute.
      repository.downloadsAnswer = [
        aDownload(
          sizeBytes: 40 * 1024 * 1024,
          completedBytes: 10 * 1024 * 1024,
          speedBytesPerSecond: 1024 * 1024,
          averageSpeedBytesPerSecond: 1024 * 1024,
        ),
      ];
      await pumpTab(tester);

      expect(find.text('Manca meno di un minuto'), findsOneWidget);
    });

    testWidgets('no jargon: neither sources nor ratios', (tester) async {
      repository.downloadsAnswer = [aDownload(speedBytesPerSecond: 2048)];
      await pumpTab(tester);

      expect(find.textContaining('Fonti'), findsNothing);
      expect(find.textContaining('8/217'), findsNothing);
    });

    testWidgets('no unmeasured sentences under the bar', (tester) async {
      repository.downloadsAnswer = [
        aDownload(progressPercent: 60),
        aDownload(hash: 'b' * 32, speedBytesPerSecond: 2048),
      ];
      await pumpTab(tester);

      for (final claim in [
        'Quasi pronto',
        'Download rapido',
        'Inizio programmato a breve',
        'Disponibilità massima',
        'Rete Attiva',
      ]) {
        expect(
          find.text(claim, skipOffstage: false),
          findsNothing,
          reason: claim,
        );
      }
    });
  });

  group('actions specific to the problem states', () {
    testWidgets('disk full: Riprendi sends resume', (tester) async {
      repository.downloadsAnswer = [
        aDownload(status: DownloadStatus.insufficientDisk),
      ];
      await pumpTab(tester);

      await tester.tap(find.text('Riprendi'));
      await pumpFrames(tester);

      expect(repository.commands.single, startsWith('resume:'));
    });

    testWidgets('unknown state: Aggiorna re-reads', (tester) async {
      repository.downloadsAnswer = [aDownload(status: DownloadStatus.unknown)];
      await pumpTab(tester);
      final reads = repository.downloadsReads;

      await tester.tap(find.text('Aggiorna'));
      await pumpFrames(tester);

      expect(repository.downloadsReads, reads + 1);
    });

    testWidgets('corrupted file: no Pausa button', (tester) async {
      repository.downloadsAnswer = [
        aDownload(status: DownloadStatus.erroneous),
      ];
      await pumpTab(tester);

      expect(find.byTooltip('Pausa'), findsNothing);
      expect(find.text('Annulla il download'), findsOneWidget);
    });

    // Two controls for the same action on the same card: the one with the
    // text stays, the round one is gone.
    testWidgets('disk full: a single control that resumes', (tester) async {
      repository.downloadsAnswer = [
        aDownload(status: DownloadStatus.insufficientDisk),
      ];
      await pumpTab(tester);

      expect(find.text('Riprendi'), findsOneWidget);
      expect(find.byTooltip('Riprendi'), findsNothing);
    });

    testWidgets('corrupted file: a single control that cancels', (
      tester,
    ) async {
      repository.downloadsAnswer = [
        aDownload(status: DownloadStatus.erroneous),
      ];
      await pumpTab(tester);

      expect(find.text('Annulla il download'), findsOneWidget);
      expect(find.byTooltip('Annulla il download'), findsNothing);
    });
  });

  group('the X', () {
    testWidgets('on a download in progress asks for confirmation', (
      tester,
    ) async {
      repository.downloadsAnswer = [aDownload()];
      await pumpTab(tester);

      await tester.tap(find.byTooltip('Annulla il download'));
      await pumpFrames(tester);

      expect(find.text('Annullare questo download?'), findsOneWidget);
      expect(repository.commands, isEmpty);

      await tester.tap(find.text('No, continua'));
      await pumpFrames(tester);
      expect(repository.commands, isEmpty);

      await tester.tap(find.byTooltip('Annulla il download'));
      await pumpFrames(tester);
      await tester.tap(find.text('Sì, annulla'));
      await pumpFrames(tester);
      // Between the pause and the cancellation the service waits for amuled to
      // finish writing (cancelWriteDrainWait, 2 s).
      await tester.pump(const Duration(seconds: 2));

      expect(repository.commands, [
        startsWith('pause:'),
        startsWith('cancel:'),
      ]);
    });

    testWidgets('while cancelling the pause cannot be touched', (tester) async {
      repository.downloadsAnswer = [aDownload()];
      await pumpTab(tester);

      await tester.tap(find.byTooltip('Annulla il download'));
      await pumpFrames(tester);
      await tester.tap(find.text('Sì, annulla'));
      await pumpFrames(tester);
      expect(repository.commands, [startsWith('pause:')]);

      // Inside the wait between the pause and the DELETE: a resume here would
      // reopen the data flow right before the cancellation.
      await tester.tap(find.byTooltip('Pausa'), warnIfMissed: false);
      await pumpFrames(tester);
      expect(repository.commands, [startsWith('pause:')]);

      await tester.pump(const Duration(seconds: 2));
      expect(repository.commands, [
        startsWith('pause:'),
        startsWith('cancel:'),
      ]);
    });

    for (final status in [DownloadStatus.completing, DownloadStatus.hashing]) {
      testWidgets('no X in $status: the engine would answer 409', (
        tester,
      ) async {
        repository.downloadsAnswer = [aDownload(status: status)];
        await pumpTab(tester);

        expect(find.byIcon(Icons.close), findsNothing);
      });
    }

    const clearTooltip = 'Togli dall\'elenco';

    Future<void> openCompleted(WidgetTester tester) async {
      await tester.tap(find.text('Finiti'));
      await pumpFrames(tester);
    }

    testWidgets(
      'on a completed file the engine really removes: removes that one',
      (tester) async {
        repository.downloadsAnswer = [
          aDownload(status: DownloadStatus.completed, progressPercent: 100),
        ];
        await pumpTab(tester);

        await openCompleted(tester);
        await tester.tap(find.byTooltip(clearTooltip));
        await pumpFrames(tester);

        expect(find.text('Annullare questo download?'), findsNothing);
        expect(
          repository.commands.single,
          'clear:551520eb1d4c2b09462c20ac911b0e9e',
        );
      },
    );

    testWidgets('on a file `/shared` would show again it is not there', (
      tester,
    ) async {
      final finished = aDownload(
        status: DownloadStatus.completed,
        progressPercent: 100,
      );
      repository.downloadsAnswer = [finished];
      repository.sharedAnswer = [finished];
      await pumpTab(tester);

      await openCompleted(tester);

      expect(find.byTooltip(clearTooltip), findsNothing);
      expect(find.byIcon(Icons.close), findsNothing);
    });

    testWidgets('during the wait it cannot be tapped twice', (tester) async {
      final gated = _GatedClear()
        ..downloadsAnswer = [
          aDownload(status: DownloadStatus.completed, progressPercent: 100),
        ];
      repository = gated;
      await pumpTab(tester);
      await openCompleted(tester);

      await tester.tap(find.byTooltip(clearTooltip));
      await tester.pump();
      // The second tap, while the first is still waiting for the answer.
      await tester.tap(find.byTooltip(clearTooltip), warnIfMissed: false);
      await tester.pump();

      gated.gate.complete();
      await pumpFrames(tester);
      expect(gated.commands, hasLength(1));
    });
  });

  testWidgets('a pause error appears in a SnackBar', (tester) async {
    repository.downloadsAnswer = [aDownload()];
    await pumpTab(tester);
    repository.commandFailure = const NetworkException('down');

    await tester.tap(find.byTooltip('Pausa'));
    await pumpFrames(tester);

    expect(find.textContaining('Non ci sono riuscito'), findsOneWidget);
  });

  testWidgets(
    'an explainable 409 says what to do, not «non ci sono riuscito»',
    (tester) async {
      repository.downloadsAnswer = [aDownload()];
      await pumpTab(tester);
      repository.commandFailure = const ConflictException(
        'x',
        code: 'download_hashing',
      );

      await tester.tap(find.byTooltip('Pausa'));
      await pumpFrames(tester);

      expect(find.textContaining('Sto ancora controllando'), findsOneWidget);
      expect(find.textContaining('Non ci sono riuscito'), findsNothing);
    },
  );

  group('space', () {
    testWidgets('without a measurement says nothing about space', (
      tester,
    ) async {
      await pumpTab(tester);

      expect(find.textContaining('Spazio libero'), findsNothing);
      expect(find.textContaining('si fermano'), findsNothing);
    });

    testWidgets(
      'with the measurement: the real space and the daemon\'s threshold',
      (tester) async {
        repository.statusAnswer = anEngineStatus(
          tempFreeBytes: 8 * 1024 * 1024 * 1024,
        );
        await pumpTab(tester, minFreeSpaceMib: 1);

        expect(find.textContaining('8,00 GB'), findsOneWidget);
        // Under a gigabyte «1 GB» would be false.
        expect(find.textContaining('meno di 1 MB'), findsOneWidget);
      },
    );

    testWidgets('a failed re-read does not remove the previous threshold', (
      tester,
    ) async {
      // Settings re-reads the preferences at every entry: a passing error
      // removed the threshold from here, in the space row and in the
      // sentence of a download stopped for the disk.
      repository.statusAnswer = anEngineStatus(
        tempFreeBytes: 8 * 1024 * 1024 * 1024,
      );
      repository.downloadsAnswer = [
        aDownload(status: DownloadStatus.insufficientDisk),
      ];
      final service = EngineSyncService(repository: repository);
      addTearDown(service.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...engineOverrides(sync: service, gateway: gateway),
            enginePreferencesControllerProvider.overrideWith(
              () => _PreferencesThenFailure(5120),
            ),
          ],
          retry: noAutomaticRetry,
          child: localizedApp(const Scaffold(body: DownloadsTabView())),
        ),
      );
      await service.refreshStatus();
      await service.refreshDownloads();
      await pumpFrames(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(DownloadsTabView)),
      );
      container.read(enginePreferencesControllerProvider.notifier).retry();
      await pumpFrames(tester);

      // The re-read really failed: without this, the test would pass even if
      // it had never started.
      expect(
        container.read(enginePreferencesControllerProvider).hasError,
        isTrue,
      );
      // The space row and the sentence of the stopped download.
      expect(find.textContaining('meno di 5 GB'), findsNWidgets(2));
    });

    testWidgets('nothing to manage: no Gestisci button', (tester) async {
      repository.statusAnswer = anEngineStatus(tempFreeBytes: 1024);
      await pumpTab(tester);

      expect(find.text('Gestisci'), findsNothing);
    });
  });

  testWidgets('what is being sent shows the real measurement', (tester) async {
    await pumpTab(tester);

    expect(find.text('Ora stai inviando a 1 KB/s'), findsOneWidget);
    expect(find.textContaining('sincronizzato'), findsNothing);
  });

  group('The network in the world', () {
    /// The texts inside the card, and only those.
    Finder inWorldCard(Finder matching) => find.descendant(
      of: find
          .ancestor(
            of: find.text('La rete nel mondo', skipOffstage: false),
            matching: find.byType(Container),
          )
          .first,
      matching: matching,
      skipOffstage: false,
    );

    testWidgets('sits right under the uploads card', (tester) async {
      await pumpTab(tester);

      final world = find.text('La rete nel mondo', skipOffstage: false);
      await tester.ensureVisible(world);
      await tester.pump();
      final uploads = find.text('File che invii agli altri');
      expect(
        tester.getTopLeft(world).dy,
        greaterThan(tester.getTopLeft(uploads).dy),
      );
    });

    // At 600 «File disponibili» fits on one line and the other label wraps:
    // it is the width that tells them apart.
    for (final width in [360.0, 600.0, 1400.0]) {
      testWidgets('the two boxes are the same height, at width $width', (
        tester,
      ) async {
        tester.view
          ..physicalSize = Size(width, 2400)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await pumpTab(tester);

        Finder tileOf(String label) => find
            .ancestor(
              of: find.text(label, skipOffstage: false),
              matching: find.byType(DecoratedBox),
            )
            .first;
        final files = tileOf('File disponibili');
        final people = tileOf('Persone collegate alla rete');

        expect(tester.getSize(files).height, tester.getSize(people).height);
        expect(tester.getTopLeft(files).dy, tester.getTopLeft(people).dy);
      });
    }

    testWidgets('missing counters: a dash, not an invented number', (
      tester,
    ) async {
      await pumpTab(tester);

      expect(inWorldCard(find.text('—')), findsNWidgets(2));
    });

    testWidgets(
      'with the measurements: files and people summed over the two networks',
      (tester) async {
        final base = anEngineStatus();
        repository.statusAnswer = EngineStatus(
          ecConnected: true,
          searchAllSupported: true,
          ed2k: const Ed2kConnectionStatus(
            state: Ed2kConnectionState.connected,
            highId: true,
            users: 1000000,
            files: 2000000,
          ),
          kad: const KadConnectionStatus(
            state: KadConnectionState.connected,
            firewalledTcp: false,
            users: 500000,
            files: 3000000,
          ),
          downloadSpeedBytesPerSecond: base.downloadSpeedBytesPerSecond,
          uploadSpeedBytesPerSecond: base.uploadSpeedBytesPerSecond,
        );
        await pumpTab(tester);

        expect(inWorldCard(find.text('—')), findsNothing);
        expect(inWorldCard(find.text('5\u00A0Mln')), findsOneWidget);
        expect(inWorldCard(find.text('1,5\u00A0Mln')), findsOneWidget);
      },
    );
  });

  group('a finished file', () {
    FileExports exportedAs(
      DownloadItem item, {
      FileExportPhase phase = FileExportPhase.exported,
      bool canOpen = true,
    }) => FileExports(
      tracked: true,
      files: [
        FileExport(
          fileName: item.name,
          sizeBytes: item.sizeBytes,
          phase: phase,
          canOpen: canOpen,
        ),
      ],
    );

    final finished = aDownload(
      status: DownloadStatus.completed,
      progressPercent: 100,
    );

    Future<void> showCompleted(WidgetTester tester) async {
      repository.downloadsAnswer = [finished];
      repository.sharedAnswer = [finished];
      await pumpTab(tester);
      await tester.tap(find.text('Finiti'));
      await pumpFrames(tester);
    }

    testWidgets('not copied yet: says so, and does not offer to open it', (
      tester,
    ) async {
      await showCompleted(tester);

      expect(find.text('Sto preparando il file'), findsOneWidget);
      expect(find.text('Apri'), findsNothing);
      expect(find.byIcon(Icons.close), findsNothing);
    });

    testWidgets('copied: Apri reaches the native side', (tester) async {
      gateway.exportsNotifier.value = exportedAs(finished);
      await showCompleted(tester);

      expect(find.textContaining('Pronto'), findsOneWidget);
      await tester.tap(find.text('Apri'));
      await pumpFrames(tester);

      expect(gateway.openedFiles, [finished.name]);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('no app can open it: says so plainly', (tester) async {
      gateway.exportsNotifier.value = exportedAs(finished);
      gateway.openAnswer = OpenFileResult.noApp;
      await showCompleted(tester);

      await tester.tap(find.text('Apri'));
      await pumpFrames(tester);

      expect(
        find.text('Non trovo un\'app che apra questo file'),
        findsOneWidget,
      );
    });

    testWidgets('an installer never has the Apri button', (tester) async {
      gateway.exportsNotifier.value = exportedAs(finished, canOpen: false);
      await showCompleted(tester);

      expect(find.text('Apri'), findsNothing);
      expect(find.textContaining('non lo apro da qui'), findsOneWidget);
      // On Android the copy is opened: the folder is not shown.
      expect(find.text('Mostra nella cartella'), findsNothing);
    });

    testWidgets('desktop: Apri and Mostra nella cartella reach the gateway', (
      tester,
    ) async {
      gateway.exportsNotifier.value = FileExports.inPlace(canOpen: (_) => true);
      await showCompleted(tester);

      await tester.tap(find.text('Apri'));
      await pumpFrames(tester);
      await tester.tap(find.text('Mostra nella cartella'));
      await pumpFrames(tester);

      expect(gateway.openedFiles, [finished.name]);
      expect(gateway.shownFiles, [finished.name]);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('desktop: Apri and Mostra nella cartella side by side, narrow', (
      tester,
    ) async {
      // Stretched across the whole tab they were huge in a wide window: now they
      // are as wide as their text, one next to the other, starting from the left.
      tester.view
        ..physicalSize = const Size(1400, 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      gateway.exportsNotifier.value = FileExports.inPlace(canOpen: (_) => true);
      await showCompleted(tester);

      final open = find.ancestor(
        of: find.text('Apri'),
        matching: find.byWidgetPredicate((w) => w is FilledButton),
      );
      final show = find.ancestor(
        of: find.text('Mostra nella cartella'),
        matching: find.byWidgetPredicate((w) => w is TextButton),
      );
      expect(tester.getCenter(open).dy, tester.getCenter(show).dy);
      expect(tester.getTopRight(open).dx, lessThan(tester.getTopLeft(show).dx));
      expect(tester.getSize(open).width, lessThan(1400 / 4));
    });

    testWidgets('desktop: a program is shown, but not opened', (tester) async {
      gateway.exportsNotifier.value = FileExports.inPlace(
        canOpen: (_) => false,
      );
      await showCompleted(tester);

      expect(find.text('Apri'), findsNothing);
      expect(find.textContaining('non lo apro da qui'), findsOneWidget);
      expect(find.text('Mostra nella cartella'), findsOneWidget);
    });

    testWidgets('desktop: a file gone from the folder says so', (tester) async {
      gateway.exportsNotifier.value = FileExports.inPlace(canOpen: (_) => true);
      gateway.openAnswer = OpenFileResult.missing;
      await showCompleted(tester);

      await tester.tap(find.text('Mostra nella cartella'));
      await pumpFrames(tester);

      expect(
        find.text('Il file non è più nella cartella di salvataggio'),
        findsOneWidget,
      );
    });

    testWidgets('without space says so, and cannot be removed', (tester) async {
      gateway.exportsNotifier.value = exportedAs(
        finished,
        phase: FileExportPhase.failedNoSpace,
        canOpen: false,
      );
      await showCompleted(tester);

      expect(
        find.text(
          'Non c\'è spazio per copiarlo. Libera qualcosa sul telefono: poi riprovo da solo.',
        ),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.close), findsNothing);
    });

    testWidgets(
      'removing asks for confirmation, and without it touches nothing',
      (tester) async {
        gateway.exportsNotifier.value = exportedAs(finished);
        await showCompleted(tester);

        await tester.tap(find.byIcon(Icons.close));
        await pumpFrames(tester);
        expect(find.text('Togliere dalla lista?'), findsOneWidget);
        expect(
          find.textContaining('resta nella cartella di salvataggio'),
          findsOneWidget,
        );

        await tester.tap(find.text('No, lascia'));
        await pumpFrames(tester);

        expect(repository.commands, isEmpty);
      },
    );

    testWidgets(
      'confirmed, it is deleted with the identity read from the engine',
      (tester) async {
        gateway.exportsNotifier.value = exportedAs(finished);
        repository.sharedTargetAnswer = SharedFileTarget(
          ecid: 9,
          name: finished.name,
          directory: '/in',
          incomplete: false,
        );
        await showCompleted(tester);

        await tester.tap(find.byIcon(Icons.close));
        await pumpFrames(tester);
        await tester.tap(find.text('Sì, togli'));
        await pumpFrames(tester);

        expect(repository.deletedTarget?.ecid, 9);
      },
    );

    group('desktop: the X', () {
      setUp(() {
        gateway.exportsNotifier.value = FileExports.inPlace(
          canOpen: (_) => true,
        );
        repository.sharedTargetAnswer = SharedFileTarget(
          ecid: 9,
          name: finished.name,
          directory: '/in',
          incomplete: false,
        );
      });

      testWidgets(
        'with the copy: the file stays in the folder, it is removed',
        (tester) async {
          await showCompleted(tester);

          await tester.tap(find.byIcon(Icons.close));
          await pumpFrames(tester);
          expect(find.text('Togliere dalla lista?'), findsOneWidget);
          expect(
            find.textContaining('resta nella cartella di salvataggio'),
            findsOneWidget,
          );
          await tester.tap(find.text('Sì, togli'));
          await pumpFrames(tester);

          expect(repository.deletedTarget?.ecid, 9);
        },
      );

      testWidgets(
        'without a copy: says it deletes the file, and only if you accept',
        (tester) async {
          gateway.exportCheck = const ExportCheck(
            ExportCheckStatus.noCopy,
            directory: '/in',
          );
          await showCompleted(tester);

          await tester.tap(find.byIcon(Icons.close));
          await pumpFrames(tester);
          expect(find.text('Cancellare il file?'), findsOneWidget);
          expect(
            find.textContaining('lo cancello anche dal disco'),
            findsOneWidget,
          );
          expect(
            find.textContaining('resta nella cartella di salvataggio'),
            findsNothing,
          );
          await tester.tap(find.text('No, lascia'));
          await pumpFrames(tester);
          expect(repository.commands, isEmpty);

          await tester.tap(find.byIcon(Icons.close));
          await pumpFrames(tester);
          await tester.tap(find.text('Sì, cancella'));
          await pumpFrames(tester);

          expect(repository.deletedTarget?.ecid, 9);
        },
      );
    });

    testWidgets('the copy is gone: does not delete and says so', (
      tester,
    ) async {
      gateway.exportsNotifier.value = exportedAs(finished);
      gateway.exportCheck = const ExportCheck(ExportCheckStatus.copyMissing);
      await showCompleted(tester);

      await tester.tap(find.byIcon(Icons.close));
      await pumpFrames(tester);
      await tester.tap(find.text('Sì, togli'));
      await pumpFrames(tester);

      expect(repository.deletedTarget, isNull);
      expect(find.textContaining('la sto rifacendo'), findsOneWidget);
    });
  });

  group('after the review', () {
    final finished = aDownload(
      status: DownloadStatus.completed,
      progressPercent: 100,
    );

    FileExports exported({bool canOpen = true}) => FileExports(
      tracked: true,
      files: [
        FileExport(
          fileName: finished.name,
          sizeBytes: finished.sizeBytes,
          phase: FileExportPhase.exported,
          canOpen: canOpen,
        ),
      ],
    );

    Future<void> showCompleted(WidgetTester tester) async {
      repository.downloadsAnswer = [finished];
      repository.sharedAnswer = [finished];
      await pumpTab(tester);
      await tester.tap(find.text('Finiti'));
      await pumpFrames(tester);
    }

    testWidgets('the copy deleted by hand: says so, and is making it again', (
      tester,
    ) async {
      gateway.exportsNotifier.value = exported();
      gateway.openAnswer = OpenFileResult.recopying;
      await showCompleted(tester);

      await tester.tap(find.text('Apri'));
      await pumpFrames(tester);

      expect(find.textContaining('la sto rifacendo'), findsOneWidget);
    });

    testWidgets(
      'row withdrawn by the native side: «Sto preparando», no false Pronto',
      (tester) async {
        gateway.exportsNotifier.value = exported();
        await showCompleted(tester);
        expect(find.textContaining('Pronto'), findsOneWidget);

        gateway.exportsNotifier.value = FileExports(
          tracked: true,
          files: [
            FileExport(
              fileName: finished.name,
              sizeBytes: finished.sizeBytes,
              phase: FileExportPhase.pending,
              canOpen: false,
            ),
          ],
        );
        await pumpFrames(tester);

        expect(find.text('Sto preparando il file'), findsOneWidget);
        expect(find.textContaining('Pronto'), findsNothing);
        expect(find.text('Apri'), findsNothing);
      },
    );

    testWidgets('with the engine stopped it does not say it is preparing', (
      tester,
    ) async {
      gateway.lifecycleNotifier.value = const EngineLifecycle(
        phase: EngineRunPhase.stopped,
      );
      repository.downloadsAnswer = [finished];
      repository.sharedAnswer = [finished];
      final service = EngineSyncService(repository: repository);
      addTearDown(service.dispose);
      await service.refreshDownloads();
      service.setHeld(true);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...engineOverrides(sync: service, gateway: gateway),
            enginePreferencesControllerProvider.overrideWith(
              () => _KnownPreferences(5120),
            ),
          ],
          retry: noAutomaticRetry,
          child: localizedApp(const Scaffold(body: DownloadsTabView())),
        ),
      );
      await pumpFrames(tester);
      await tester.tap(find.text('Finiti'));
      await pumpFrames(tester);

      expect(find.textContaining('quando riavvii il motore'), findsOneWidget);
      expect(find.text('Sto preparando il file'), findsNothing);
    });

    testWidgets('stopped for space: cites the threshold and says what to do', (
      tester,
    ) async {
      repository.downloadsAnswer = [
        aDownload(status: DownloadStatus.insufficientDisk),
      ];
      await pumpTab(tester, minFreeSpaceMib: 5120);

      expect(find.textContaining('meno di 5 GB'), findsWidgets);
      // The hint names the X but promises nothing about the file: on the
      // desktop without a copy, removing it deletes the file.
      expect(
        find.textContaining('togliere dalla lista i file finiti con la X'),
        findsOneWidget,
      );
      expect(
        find.textContaining('resta nella cartella di salvataggio'),
        findsNothing,
      );
    });

    testWidgets(
      'a file different from the copied one is not removed, and says so',
      (tester) async {
        gateway.exportsNotifier.value = exported();
        gateway.exportCheck = const ExportCheck(
          ExportCheckStatus.contentDiffers,
        );
        await showCompleted(tester);

        await tester.tap(find.byIcon(Icons.close));
        await pumpFrames(tester);
        await tester.tap(find.text('Sì, togli'));
        await pumpFrames(tester);

        expect(
          find.textContaining('non è quello che ho copiato'),
          findsOneWidget,
        );
        expect(repository.deletedTarget, isNull);
      },
    );
  });

  group('engine stopped on purpose', () {
    testWidgets('waiting for Wi-Fi: no error, no spinner, no buttons', (
      tester,
    ) async {
      repository.downloadsAnswer = [aDownload(speedBytesPerSecond: 2048)];
      final service = EngineSyncService(repository: repository);
      addTearDown(service.dispose);
      await service.refreshDownloads();
      service.setHeld(true);
      gateway.lifecycleNotifier.value = const EngineLifecycle(
        phase: EngineRunPhase.waitingForWifi,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...engineOverrides(sync: service, gateway: gateway),
            enginePreferencesControllerProvider.overrideWith(
              () => _KnownPreferences(5120),
            ),
          ],
          retry: noAutomaticRetry,
          child: localizedApp(const Scaffold(body: DownloadsTabView())),
        ),
      );
      await pumpFrames(tester);

      expect(find.textContaining('riparto da solo'), findsOneWidget);
      expect(find.textContaining('hotspot'), findsOneWidget);
      expect(find.text('Aspetto il Wi-Fi'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.textContaining('Non riesco'), findsNothing);
      // The last speed is old, and pause and cancel would speak to nobody.
      expect(find.textContaining('2 KB/s'), findsNothing);
      expect(find.byIcon(Icons.pause), findsNothing);
      expect(find.byIcon(Icons.close), findsNothing);
    });

    testWidgets('start error: says so in plain words and offers to retry', (
      tester,
    ) async {
      gateway.lifecycleNotifier.value = const EngineLifecycle(
        phase: EngineRunPhase.failed,
        failure: EngineFailure.missingBinaries,
      );
      await pumpTab(tester, read: false);

      expect(find.textContaining('non riesce a partire'), findsOneWidget);
      expect(find.textContaining('reinstallarla'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      await tester.tap(find.text('Riavvia'));
      await pumpFrames(tester);

      expect(gateway.startEngineCalls, 1);
    });

    testWidgets(
      'desktop, port taken by another program: says so, no «Riavvia»',
      (tester) async {
        // On the desktop `startEngine` does nothing: the button was a dead
        // end.
        gateway.lifecycleNotifier.value = const EngineLifecycle(
          phase: EngineRunPhase.failed,
          failure: EngineFailure.portInUse,
          nativeControlAvailable: false,
        );
        await pumpTab(tester, read: false);

        expect(find.textContaining('non riesce a partire'), findsOneWidget);
        expect(find.textContaining('altro programma'), findsOneWidget);
        expect(find.text('Riavvia'), findsNothing);
      },
    );

    testWidgets('iOS, a failure only a new launch undoes: no «Riavvia»', (
      tester,
    ) async {
      // The native side takes commands there, but a failed engine runs in
      // the app's process: `startEngine` cannot bring it back.
      gateway.lifecycleNotifier.value = const EngineLifecycle(
        phase: EngineRunPhase.failed,
        failure: EngineFailure.gaveUp,
        restartable: false,
      );
      await pumpTab(tester, read: false);

      expect(find.textContaining('non riesce a partire'), findsOneWidget);
      expect(find.text('Riavvia'), findsNothing);
    });
  });

  group('the list in progress', () {
    testWidgets('the furthest along first, the paused ones at the bottom', (
      tester,
    ) async {
      repository.downloadsAnswer = [
        aDownload(hash: 'a' * 32, name: 'poco.iso', progressPercent: 5),
        aDownload(
          hash: 'b' * 32,
          name: 'in-pausa.iso',
          status: DownloadStatus.paused,
          progressPercent: 99,
        ),
        aDownload(hash: 'c' * 32, name: 'quasi.iso', progressPercent: 90),
      ];
      tester.view
        ..physicalSize = const Size(400, 2400)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpTab(tester);

      double top(String name) => tester.getTopLeft(find.text(name)).dy;
      expect(top('quasi.iso'), lessThan(top('poco.iso')));
      expect(top('poco.iso'), lessThan(top('in-pausa.iso')));
    });

    for (final width in [360.0, 1400.0]) {
      testWidgets('the last download stands apart from the uploads card, '
          'at width $width', (tester) async {
        repository.downloadsAnswer = [
          aDownload(hash: 'a' * 32, name: 'primo.iso'),
          aDownload(hash: 'b' * 32, name: 'ultimo.iso', progressPercent: 1),
        ];
        tester.view
          ..physicalSize = Size(width, 2400)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await pumpTab(tester);

        Rect cardOf(String text) => tester.getRect(
          find
              .ancestor(
                of: find.text(text),
                matching: find.byWidgetPredicate(
                  (widget) =>
                      widget is Container && widget.decoration != null ||
                      widget is Ink,
                ),
              )
              .first,
        );
        final first = cardOf('primo.iso');
        final last = cardOf('ultimo.iso');
        final uploads = cardOf('File che invii agli altri');
        final betweenCards = last.top - first.bottom;
        final beforeFooter = uploads.top - last.bottom;

        expect(beforeFooter, AppMetrics.spaceXl);
        expect(
          beforeFooter,
          greaterThanOrEqualTo(2 * betweenCards),
          reason: 'with the same spacing it looked like one more download',
        );
      });
    }
  });

  group('the type of each file', () {
    DownloadItem completed(String hash, String name) => aDownload(
      hash: hash,
      name: name,
      status: DownloadStatus.completed,
      progressPercent: 100,
    );

    testWidgets('a download in progress has its type\'s icon', (tester) async {
      repository.downloadsAnswer = [
        aDownload(hash: 'a' * 32, name: 'film.mkv'),
        aDownload(hash: 'b' * 32, name: 'senza-estensione'),
      ];
      await pumpTab(tester);

      expect(find.byIcon(Icons.movie_outlined), findsOneWidget);
      expect(find.byIcon(Icons.insert_drive_file_outlined), findsOneWidget);
      // The active ones are not split by type.
      expect(find.text('Video'), findsNothing);
    });

    testWidgets('the selector\'s count follows the language: 1.000', (
      tester,
    ) async {
      // Written as `'${…length}'` it came out «1000», without the thousands
      // separator `intl` puts in Italian.
      repository.downloadsAnswer = [
        for (var i = 0; i < 1000; i++)
          aDownload(hash: i.toRadixString(16).padLeft(32, '0')),
      ];
      await pumpTab(tester);

      expect(find.text('1.000'), findsOneWidget);
    });

    testWidgets('the completed are split by type, with no empty groups', (
      tester,
    ) async {
      final items = [
        completed('a' * 32, 'canzone.mp3'),
        completed('b' * 32, 'film.mkv'),
        completed('c' * 32, 'altro-film.avi'),
        completed('d' * 32, 'libro.epub'),
      ];
      repository.downloadsAnswer = items;
      repository.sharedAnswer = items;
      // Tall enough to build the whole list, which is lazy.
      tester.view.physicalSize = const Size(800, 4000);
      addTearDown(tester.view.reset);
      await pumpTab(tester);
      await tester.tap(find.text('Finiti'));
      await pumpFrames(tester);

      final video = find.text('Video');
      final audio = find.text('Musica e audio');
      final text = find.text('Testi e libri');
      expect(video, findsOneWidget);
      expect(audio, findsOneWidget);
      expect(text, findsOneWidget);
      for (final empty in [
        'Immagini',
        'Programmi',
        'Archivi compressi',
        'Immagini di dischi',
        'Altri file',
      ]) {
        expect(find.text(empty), findsNothing, reason: empty);
      }
      // The order is the types', and each file sits under its title.
      double top(Finder finder) => tester.getTopLeft(finder).dy;
      expect(top(video), lessThan(top(find.text('film.mkv'))));
      expect(top(find.text('altro-film.avi')), lessThan(top(audio)));
      expect(top(audio), lessThan(top(find.text('canzone.mp3'))));
      expect(top(find.text('canzone.mp3')), lessThan(top(text)));
    });
  });

  group('preview', () {
    const hash = '00112233445566778899aabbccddeeff';

    /// The tab inside the real router, with the preview stubbed: what is
    /// checked is where the button leads, not that a mock was called.
    Future<GoRouter> pumpWithPreview(
      WidgetTester tester, {
      required String parts,
      DownloadStatus status = DownloadStatus.downloading,
      bool finishesAfterReady = false,
    }) async {
      repository.downloadsAnswer = [
        aDownload(hash: hash, name: 'film.mkv', status: status),
      ];
      repository.detailAnswers[hash] = DownloadDetail(
        hash: hash,
        name: 'film.mkv',
        sizeBytes: aDownload().sizeBytes,
        status: status,
        parts: [
          for (var i = 0; i < 394; i++)
            i < parts.length && parts[i] == '#'
                ? DownloadPartState.complete
                : DownloadPartState.pending,
        ],
        directory: '/tmp',
        partFileName: '001.part',
      );
      final service = EngineSyncService(repository: repository);
      addTearDown(service.dispose);
      final preview = PreviewService(repository: repository);
      final router = createRouter(
        stubs: {
          Routes.home: (context, state) =>
              const Scaffold(body: DownloadsTabView()),
          Routes.preview: (context, state) =>
              Text('anteprima ${state.pathParameters['hash']}'),
        },
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...engineOverrides(
              sync: service,
              gateway: gateway,
              preview: preview,
            ),
            enginePreferencesControllerProvider.overrideWith(
              () => _KnownPreferences(5120),
            ),
          ],
          retry: noAutomaticRetry,
          child: localizedRouterApp(router),
        ),
      );
      await service.refreshDownloads();
      // As `AmuleEngine.start` wires it: the preview receives every list.
      preview.onDownloads(service.downloads.value.valueOrNull ?? const []);
      await pumpFrames(tester);
      if (finishesAfterReady) {
        // Ready while downloading, and then finished: the preview keeps it
        // among the ready ones as long as it stays in the list.
        repository.downloadsAnswer = [
          aDownload(
            hash: hash,
            name: 'film.mkv',
            status: DownloadStatus.completed,
          ),
        ];
        await service.refreshDownloads();
        preview.onDownloads(service.downloads.value.valueOrNull ?? const []);
        await pumpFrames(tester);
        expect(preview.previewable.value, contains(hash));
      }
      return router;
    }

    testWidgets('ready: the button leads to that file\'s preview', (
      tester,
    ) async {
      final router = await pumpWithPreview(tester, parts: '#');

      await tester.ensureVisible(find.text('Anteprima'));
      await tester.tap(find.text('Anteprima'));
      await pumpFrames(tester);

      expect(currentLocation(router), Routes.previewOf(hash));
      expect(find.text('anteprima $hash'), findsOneWidget);
    });

    testWidgets('without the first part of an MKV there is no button', (
      tester,
    ) async {
      await pumpWithPreview(tester, parts: '.##');

      expect(find.text('film.mkv'), findsOneWidget);
      expect(find.text('Anteprima'), findsNothing);
    });

    testWidgets('a finished file has no button: it is just opened', (
      tester,
    ) async {
      await pumpWithPreview(tester, parts: '#', finishesAfterReady: true);

      await tester.tap(find.text('Finiti'));
      await pumpFrames(tester);

      expect(find.text('film.mkv'), findsOneWidget);
      expect(find.text('Anteprima'), findsNothing);
    });

    testWidgets('with the engine stopped there is no button', (tester) async {
      gateway.lifecycleNotifier.value = const EngineLifecycle(
        phase: EngineRunPhase.stopped,
      );
      await pumpWithPreview(tester, parts: '#');

      expect(find.text('film.mkv'), findsOneWidget);
      expect(find.text('Anteprima'), findsNothing);
    });
  });
}

class _GatedClear extends FakeEngineRepository {
  final Completer<void> gate = Completer<void>();

  @override
  Future<void> clearCompletedDownload(String hash) async {
    await gate.future;
    await super.clearCompletedDownload(hash);
  }
}
