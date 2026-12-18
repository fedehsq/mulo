import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:amule_api/amule_api.dart';
import 'package:amule_api/testing.dart';
import 'package:amule_engine/models.dart';
import 'package:amule_engine/testing.dart';
import 'package:material_ui/material_ui.dart' hide SearchController;
import 'package:mule/l10n/l10n.dart';
import 'package:mule/models/download_button_state.dart';
import 'package:mule/providers/retry_policy.dart';
import 'package:mule/screens/home/search_tab.dart';
import 'package:mule/screens/home/widgets/download_action_button.dart';
import 'package:mule/screens/home/widgets/series_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../support/localization.dart';
import '../../support/pump.dart';
import '../../support/harness.dart';

class _GatedRepository extends FakeEngineRepository {
  final Completer<void> gate = Completer<void>();

  @override
  Future<void> startSearchResultDownload(String hash) async {
    await gate.future;
    await super.startSearchResultDownload(hash);
  }
}

/// Like the daemon: a requested file becomes `queued` among the results and
/// appears among the downloads.
class _QueueingRepository extends FakeEngineRepository {
  @override
  Future<void> startSearchResultDownload(String hash) async {
    await super.startSearchResultDownload(hash);
    searchResults = [
      for (final item in searchResults)
        item.hash == hash
            ? aSearchResult(
                hash: item.hash,
                name: item.name,
                fileType: 'video',
                sizeBytes: item.sizeBytes,
                totalSources: item.totalSources,
                completeSources: item.completeSources,
                status: SearchResultStatus.queued,
              )
            : item,
    ];
    downloadsAnswer = [
      ...downloadsAnswer as List<DownloadItem>,
      aDownload(hash: hash),
    ];
  }
}

// Real services on the fake engine: a fake controller used to replace exactly
// the part that had to be tested.
class _Tab {
  _Tab(this.repository, this.sync, this.search);

  final FakeEngineRepository repository;
  final EngineSyncService sync;
  final SearchService search;
}

void main() {
  const hash = '0123456789abcdef0123456789abcdef';
  const otherHash = 'aaaa456789abcdef0123456789abcdef';

  Future<_Tab> pumpTab(
    WidgetTester tester,
    FakeEngineRepository repository, {
    EngineLifecycle lifecycle = const EngineLifecycle(
      phase: EngineRunPhase.running,
    ),
  }) async {
    // Two copies as for the app, which exports the finished files to Downloads:
    // it is what `AmuleEngine.start` passes it.
    final sync = EngineSyncService(
      repository: repository,
      diskCopiesPerDownload: 2,
    );
    addTearDown(sync.dispose);
    final search = SearchService(repository: repository);
    addTearDown(search.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...engineOverrides(
            sync: sync,
            gateway: FakeEngineGateway(lifecycle: lifecycle),
            search: search,
          ),
        ],
        retry: noAutomaticRetry,
        child: localizedApp(const Scaffold(body: SearchTabView())),
      ),
    );
    await pumpFrames(tester);
    return _Tab(repository, sync, search);
  }

  Future<void> submit(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await pumpFrames(tester);
  }

  Future<_Tab> pumpWithResults(
    WidgetTester tester,
    FakeEngineRepository repository, {
    List<SearchResultItem>? results,
  }) async {
    repository.searchResults = results ?? [aSearchResult(hash: hash)];
    final tab = await pumpTab(tester, repository);
    await submit(tester, 'ubuntu');
    return tab;
  }

  Future<void> tapDownload(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Scarica').first);
    await tester.pump();
    await tester.tap(find.text('Scarica').first);
    await tester.pump();
  }

  group('search', () {
    testWidgets('from the field to the engine, up to the cards', (
      tester,
    ) async {
      final repository = FakeEngineRepository();
      await pumpWithResults(
        tester,
        repository,
        results: [aSearchResult(hash: hash, name: 'ubuntu-24.04.iso')],
      );

      expect(repository.startedSearches, ['ubuntu']);
      expect(find.text('ubuntu 24.04'), findsOneWidget);
      // The full name adds nothing to the title, and is not repeated.
      expect(find.text('ubuntu-24.04.iso'), findsNothing);
    });

    testWidgets('the full name under the title when it says more', (
      tester,
    ) async {
      const name = 'Big.Buck.Bunny.2008.720p.BluRay.x264-GRUPPO.mkv';
      await pumpWithResults(
        tester,
        FakeEngineRepository(),
        results: [aSearchResult(hash: hash, name: name)],
      );

      expect(find.text('Big Buck Bunny 2008'), findsOneWidget);
      expect(find.text(name), findsOneWidget);
    });

    testWidgets('Riprova restarts the search that failed', (tester) async {
      final repository = FakeEngineRepository()
        ..searchStartFailure = const NetworkException('down');
      await pumpTab(tester, repository);
      await submit(tester, 'ubuntu');

      expect(find.textContaining('non risponde'), findsOneWidget);

      repository
        ..searchStartFailure = null
        ..searchResults = [aSearchResult(hash: hash)];
      await tester.tap(find.text('Riprova'));
      await pumpFrames(tester);

      expect(repository.startedSearches, ['ubuntu', 'ubuntu']);
      expect(find.text('Scarica'), findsOneWidget);
    });

    testWidgets('while searching with no results it spins, with the spinner', (
      tester,
    ) async {
      final repository = FakeEngineRepository()
        ..onReadSearch = (id) async =>
            aSearchSession(searchId: id, isRunning: true);
      final tab = await pumpTab(tester, repository);
      await submit(tester, 'ubuntu');

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.textContaining('Cerco «ubuntu»'), findsOneWidget);

      repository.onReadSearch = (id) async => aSearchSession(searchId: id);
      await tester.pump(searchPollInterval);
      await tester.pump(searchPollInterval);
      await tester.pump(searchPollInterval);
      await pumpFrames(tester);

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(tab.search.state.value, isNotNull);
    });

    testWidgets('with the first results says it is still searching', (
      tester,
    ) async {
      final repository = FakeEngineRepository()
        ..onReadSearch = (id) async => aSearchSession(
          searchId: id,
          isRunning: true,
          results: [aSearchResult(hash: hash)],
        );
      await pumpTab(tester, repository);
      await submit(tester, 'ubuntu');

      expect(find.text('Sto ancora cercando…'), findsOneWidget);

      repository.onReadSearch = (id) async => aSearchSession(
        searchId: id,
        results: [aSearchResult(hash: hash)],
      );
      await tester.pump(searchPollInterval);
      await pumpFrames(tester);

      expect(find.text('Sto ancora cercando…'), findsNothing);
    });

    testWidgets('closed: says so, the results stay and are not downloaded', (
      tester,
    ) async {
      final repository = FakeEngineRepository();
      final tab = await pumpWithResults(tester, repository);

      tab.search.onEngineEvent(const EngineSearchClosedEvent(searchId: 7));
      await pumpFrames(tester);

      expect(find.textContaining('è scaduta'), findsOneWidget);
      expect(find.text('Scarica'), findsOneWidget);

      await tester.ensureVisible(find.text('Scarica'));
      await tester.pump();
      await tester.tap(find.text('Scarica'));
      await pumpFrames(tester);
      expect(repository.commands, isEmpty);

      repository.searchResults = [aSearchResult(hash: otherHash)];
      await tester.ensureVisible(find.text('Cerca di nuovo'));
      await tester.pump();
      await tester.tap(find.text('Cerca di nuovo'));
      await pumpFrames(tester);

      expect(repository.startedSearches, ['ubuntu', 'ubuntu']);
      expect(find.textContaining('è scaduta'), findsNothing);
    });

    testWidgets('the Programmi filter searches for programs', (tester) async {
      final repository = _TypeRecording()
        ..searchResults = [aSearchResult(hash: hash)];
      await pumpTab(tester, repository);
      await tester.enterText(find.byType(TextField), 'gimp');
      await tester.pump();

      await tester.ensureVisible(find.text('Programmi'));
      await tester.pump();
      await tester.tap(find.text('Programmi'));
      await pumpFrames(tester);

      expect(repository.types.single, SearchFileType.program);
    });
  });

  group('Scarica button', () {
    testWidgets('during the request it declares no outcome', (tester) async {
      final repository = _GatedRepository();
      await pumpWithResults(tester, repository);

      await tapDownload(tester);

      // It stays «Scarica», disabled: no spinner nor «Un attimo…» flashing
      // for an instant and changing the button's width.
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Scarica'), findsOneWidget);
      expect(find.text('In coda'), findsNothing);
      await tester.tap(find.text('Scarica'));
      await tester.pump();
      expect(
        repository.commands.where((command) => command == 'search:$hash'),
        isEmpty,
        reason:
            'the first request is still at the gate, and the second '
            'does not start',
      );

      repository.gate.complete();
      await tester.pump(const Duration(seconds: 10));
      await tester.pump(const Duration(minutes: 3));
    });

    testWidgets('success: the state comes from the server, no SnackBar', (
      tester,
    ) async {
      final repository = FakeEngineRepository();
      await pumpWithResults(tester, repository);
      repository.downloadsAnswer = [aDownload(hash: hash)];

      await tapDownload(tester);
      await pumpFrames(tester);

      expect(find.text('In coda'), findsOneWidget);
      expect(find.text('Scarica'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });

    // It used to say «Richiesto» and then «In coda»: two changes of word, and of
    // width, for a single tap (Galaxy, 2026-11-17).
    testWidgets(
      'accepted says «In coda» at once, and expires if the file does not '
      'appear',
      (tester) async {
        await pumpWithResults(tester, FakeEngineRepository());

        await tapDownload(tester);
        await tester.pump(const Duration(seconds: 10));
        await tester.pump();

        expect(find.text('In coda'), findsOneWidget);

        // That was the defect: it stayed like this forever, with the button disabled.
        await tester.pump(const Duration(minutes: 2));
        await pumpFrames(tester);

        expect(find.text('In coda'), findsNothing);
        expect(find.text('Scarica'), findsOneWidget);
      },
    );

    testWidgets('when the file appears it stays «In coda», the same '
        'width as «Scarica»', (tester) async {
      final repository = FakeEngineRepository();
      final tab = await pumpWithResults(tester, repository);
      Size buttonSize() => tester.getSize(find.byType(DownloadActionButton));
      final before = buttonSize();

      await tapDownload(tester);
      await tester.pump(const Duration(seconds: 10));
      await tester.pump();
      expect(find.text('In coda'), findsOneWidget);

      repository.downloadsAnswer = [aDownload(hash: hash)];
      await tab.sync.refreshDownloads();
      await pumpFrames(tester);

      expect(find.text('In coda'), findsOneWidget);
      expect(buttonSize(), before);
    });

    // In English «Download» is wider than «Queued», in Italian «Scarica»
    // and «In coda» almost equal: the width is tested in both.
    for (final locale in appLocales) {
      testWidgets('«Scarica» and «In coda» have the same width '
          '(${locale.languageCode})', (tester) async {
        Future<Size> sizeOf(DownloadButtonState state) async {
          await tester.pumpWidget(
            MaterialApp(
              locale: locale,
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: appLocales,
              home: Scaffold(
                body: Center(
                  child: DownloadActionButton(
                    serverState: state,
                    onDownload: () async {},
                  ),
                ),
              ),
            ),
          );
          await pumpFrames(tester);
          return tester.getSize(find.byType(DownloadActionButton));
        }

        final available = await sizeOf(DownloadButtonState.available);
        for (final state in [
          DownloadButtonState.requested,
          DownloadButtonState.queued,
        ]) {
          expect(await sizeOf(state), available, reason: state.name);
        }
      });
    }

    testWidgets('a cancelled download goes back to «Scarica»', (tester) async {
      // The result still says `queued`, but the list read no longer has the file.
      final repository = FakeEngineRepository()
        ..downloadsAnswer = [aDownload(hash: hash)];
      final tab = await pumpWithResults(
        tester,
        repository,
        results: [aSearchResult(hash: hash, status: SearchResultStatus.queued)],
      );
      await tab.sync.refreshDownloads();
      await pumpFrames(tester);
      expect(find.text('In coda'), findsOneWidget);

      repository.downloadsAnswer = const <DownloadItem>[];
      await tab.sync.refreshDownloads();
      await pumpFrames(tester);

      expect(find.text('In coda'), findsNothing);
      expect(find.text('Scarica'), findsOneWidget);
    });

    testWidgets('generic error: back to Scarica and the SnackBar appears', (
      tester,
    ) async {
      final repository = FakeEngineRepository()
        ..commandFailure = const UnexpectedException('dunno');
      await pumpWithResults(tester, repository);

      await tapDownload(tester);
      await pumpFrames(tester);

      expect(find.text('Scarica'), findsOneWidget);
      expect(
        find.text('Qualcosa è andato storto. Riprova tra poco.'),
        findsOneWidget,
      );
    });

    testWidgets('the engine\'s refusal has its own sentence', (tester) async {
      final repository = FakeEngineRepository()
        ..commandFailure = const EngineRejectedException(
          'no',
          code: 'amuled_rejected',
        );
      await pumpWithResults(tester, repository);

      await tapDownload(tester);
      await pumpFrames(tester);

      expect(
        find.textContaining('Non sono riuscito ad avviare'),
        findsOneWidget,
      );
    });

    testWidgets('a file too large says so, and does not start', (tester) async {
      final repository = FakeEngineRepository()
        ..statusAnswer = anEngineStatus(tempFreeBytes: 1024 * 1024 * 1024);
      final tab = await pumpWithResults(
        tester,
        repository,
        results: [aSearchResult(hash: hash, sizeBytes: 1024 * 1024 * 1024)],
      );
      await tab.sync.refreshStatus();
      await pumpFrames(tester);

      await tapDownload(tester);
      await pumpFrames(tester);

      expect(
        find.textContaining(
          'Questo file non ci sta: servono circa 2,00 GB liberi.',
        ),
        findsOneWidget,
      );
      expect(repository.commands, isEmpty);
      expect(find.text('Scarica'), findsOneWidget);
    });

    testWidgets('the server status reaches the button', (tester) async {
      await pumpWithResults(
        tester,
        FakeEngineRepository(),
        results: [
          aSearchResult(hash: hash, status: SearchResultStatus.queued),
          aSearchResult(hash: otherHash, status: SearchResultStatus.downloaded),
        ],
      );

      expect(find.text('In coda', skipOffstage: false), findsOneWidget);
      expect(find.text('Già scaricato', skipOffstage: false), findsOneWidget);
      expect(find.text('Scarica', skipOffstage: false), findsNothing);
    });

    testWidgets(
      'a file already among the completed downloads is «Già scaricato»',
      (tester) async {
        final repository = FakeEngineRepository()
          ..downloadsAnswer = [
            aDownload(hash: hash, status: DownloadStatus.completed),
          ];
        final tab = await pumpWithResults(tester, repository);

        await tab.sync.refreshDownloads();
        await pumpFrames(tester);

        expect(find.text('Già scaricato', skipOffstage: false), findsOneWidget);
      },
    );

    testWidgets('the button state follows the file, not the position', (
      tester,
    ) async {
      // If the list reorders while a request is in progress, the wait must
      // stay on the tapped file and not move to whoever now holds that
      // place.
      final first = aSearchResult(hash: hash, name: 'primo.iso');
      final second = aSearchResult(hash: otherHash, name: 'secondo.iso');
      final repository = _GatedRepository();
      final tab = await pumpWithResults(
        tester,
        repository,
        results: [first, second],
      );

      final firstButton = find.text('Scarica', skipOffstage: false).first;
      await tester.ensureVisible(firstButton);
      await tester.pump();
      await tester.tap(firstButton);
      await tester.pump();

      repository.searchResults = [second, first];
      await tab.search.refresh();
      await tester.pump();

      Finder buttonOf(String key) => find.descendant(
        of: find.byKey(ValueKey<String>(key), skipOffstage: false),
        matching: find.text('Scarica', skipOffstage: false),
        skipOffstage: false,
      );
      // Both tapped: the first, which was already starting, does not start
      // twice; the second, now in its place, starts.
      for (final key in [hash, otherHash]) {
        await tester.ensureVisible(buttonOf(key));
        await tester.pump();
        await tester.tap(buttonOf(key));
        await tester.pump();
      }

      repository.gate.complete();
      await tester.pump();
      for (final key in [hash, otherHash]) {
        expect(
          repository.commands.where((command) => command == 'search:$key'),
          hasLength(1),
          reason: key,
        );
      }

      await tester.pump(const Duration(seconds: 10));
      await tester.pump(const Duration(minutes: 3));
    });
  });

  group('pasted link', () {
    const link = 'ed2k://|file|a.zip|493|0123456789ABCDEF0123456789ABCDEF|/';

    testWidgets('accepted: says so and empties the field', (tester) async {
      final repository = FakeEngineRepository()
        ..downloadsAnswer = [aDownload(hash: hash)];
      await pumpTab(tester, repository);

      await submit(tester, link);

      expect(
        find.textContaining('trovi il file nella scheda Download'),
        findsOneWidget,
      );
      expect(find.textContaining('Download avviato'), findsNothing);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, isEmpty);
      expect(repository.startedSearches, isEmpty);
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('rejected: says so and the link stays in the field', (
      tester,
    ) async {
      final repository = FakeEngineRepository()
        ..commandFailure = const EngineRejectedException(
          'malformed',
          code: 'amuled_rejected',
        );
      await pumpTab(tester, repository);

      await submit(tester, link);

      expect(
        find.textContaining('Non riesco a usare questo link'),
        findsOneWidget,
      );
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, link);
    });

    testWidgets('the placeholder does not cite the format', (tester) async {
      await pumpTab(tester, FakeEngineRepository());

      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.decoration?.hintText, isNot(contains('ed2k')));
    });
  });

  group('sentences', () {
    // Case-insensitive: it looked for a capitalised «Verificato», and the offending
    // sentence was «risultati verificati automaticamente».
    final verified = RegExp('verificat', caseSensitive: false);

    testWidgets('the filter does not present itself as a verification', (
      tester,
    ) async {
      await pumpTab(tester, FakeEngineRepository());

      expect(find.textContaining('Nascondo i file'), findsOneWidget);
      expect(find.textContaining(verified), findsNothing);
    });

    testWidgets('not even under the results', (tester) async {
      await pumpWithResults(tester, FakeEngineRepository());

      final banner = find.textContaining(
        'non posso garantire',
        skipOffstage: false,
      );
      await tester.ensureVisible(banner);
      await tester.pump();
      expect(banner, findsOneWidget);
      expect(find.textContaining(verified), findsNothing);
    });

    testWidgets('says what P2P entails, before using it', (tester) async {
      await pumpTab(tester, FakeEngineRepository());

      final note = find.byWidgetPredicate(
        (widget) =>
            widget is RichText &&
            widget.text.toPlainText().contains('indirizzo Internet'),
      );
      expect(note, findsOneWidget);
      expect(find.textContaining('privati'), findsNothing);
    });

    test('no text promises privacy or a verification', () {
      for (final name in ['app_it.arb', 'app_en.arb']) {
        final texts =
            (jsonDecode(File('lib/l10n/$name').readAsStringSync())
                    as Map<String, dynamic>)
                .entries
                .where((entry) => !entry.key.startsWith('@'))
                .map((entry) => entry.value.toString());
        for (final claim in [
          'privat',
          'verificat',
          'verified',
          'Massima privacy',
          'Maximum privacy',
          'No Noob',
          'no-noob',
        ]) {
          expect(
            texts.where(
              (text) => text.toLowerCase().contains(claim.toLowerCase()),
            ),
            isEmpty,
            reason: '$name: $claim',
          );
        }
      }
    });

    testWidgets('no «Consigliato» on the first result', (tester) async {
      await pumpWithResults(tester, FakeEngineRepository());

      expect(find.textContaining('Consigliato'), findsNothing);
    });

    testWidgets('the declared order is the real one', (tester) async {
      await pumpWithResults(tester, FakeEngineRepository());

      expect(find.textContaining('veloci'), findsNothing);
      expect(find.text('Prima i più facili da scaricare'), findsOneWidget);
    });
  });

  group('how a result looks', () {
    Future<void> showOne(WidgetTester tester, SearchResultItem item) =>
        pumpWithResults(tester, FakeEngineRepository(), results: [item]);

    testWidgets('without sources it is not «media al 50%»', (tester) async {
      await showOne(tester, aSearchResult(totalSources: 0, completeSources: 0));

      expect(find.text('Per ora non lo ha nessuno'), findsOneWidget);
      expect(find.textContaining('%'), findsNothing);
    });

    testWidgets('availability is a label, not a measurement', (tester) async {
      await showOne(tester, aSearchResult(totalSources: 2, completeSources: 1));

      expect(find.text('Lo hanno in pochi'), findsOneWidget);
      expect(find.textContaining('%'), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.textContaining('fonti'), findsNothing);
    });

    const labels = {
      'disc_image': 'Immagine di un disco',
      'text': 'Testo o libro',
      'video': 'Video',
      'audio': 'Musica o audio',
      'program': 'Programma',
      'archive': 'Archivio compresso',
      'picture': 'Immagine',
      'unknown': 'File',
      'qualcosa_di_nuovo': 'File',
    };
    labels.forEach((token, label) {
      testWidgets('the type $token reads «$label»', (tester) async {
        await showOne(tester, aSearchResult(fileType: token));

        // Inside the card: «Video» is also the name of a filter.
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>(hash)),
            matching: find.text(label),
          ),
          findsOneWidget,
        );
        expect(find.textContaining('DISC_IMAGE'), findsNothing);
        expect(find.textContaining('PDF'), findsNothing);
      });
    });

    testWidgets('an eMule collection says it contains only the links', (
      tester,
    ) async {
      // The engine calls it «File», it weighs 8 KB and is highly available:
      // without the row it would look like the best deal.
      await showOne(
        tester,
        aSearchResult(
          name: 'Il Trono di Spade emulecollection',
          fileType: 'other',
        ),
      );

      expect(find.text('Elenco di link'), findsOneWidget);
      expect(find.text('File'), findsNothing);
      expect(
        find.text('Contiene solo i link ai file, non i file.'),
        findsOneWidget,
      );
    });
  });

  group('after the review', () {
    testWidgets('the Cerca key starts the search', (tester) async {
      final repository = FakeEngineRepository()
        ..searchResults = [aSearchResult(hash: hash)];
      await pumpTab(tester, repository);

      await tester.enterText(find.byType(TextField), 'ubuntu');
      await tester.tap(find.widgetWithText(FilledButton, 'Cerca'));
      await pumpFrames(tester);

      expect(repository.startedSearches, ['ubuntu']);
    });

    testWidgets('the first search while connecting says so', (tester) async {
      final repository = FakeEngineRepository()
        ..searchStartFailure = const EngineRejectedException(
          'no',
          code: 'amuled_rejected',
        );
      await pumpTab(tester, repository);

      await submit(tester, 'ubuntu');
      await pumpFrames(tester);

      expect(find.textContaining('Mi sto ancora collegando'), findsOneWidget);
    });

    testWidgets('a silent engine does not promise to retry by itself', (
      tester,
    ) async {
      final repository = FakeEngineRepository()
        ..searchStartFailure = const NetworkException('down');
      await pumpTab(tester, repository);

      await submit(tester, 'ubuntu');
      await pumpFrames(tester);

      expect(find.textContaining('Riprova tra poco'), findsOneWidget);
      expect(find.textContaining('Sto riprovando'), findsNothing);
    });
  });

  group('the notifications offer', () {
    late FakeEngineGateway gateway;

    Future<FakeEngineRepository> pumpAndDownload(WidgetTester tester) async {
      final repository = FakeEngineRepository()
        ..searchResults = [aSearchResult(hash: hash)]
        ..downloadsAnswer = [aDownload(hash: hash)];
      final sync = EngineSyncService(repository: repository);
      addTearDown(sync.dispose);
      final search = SearchService(repository: repository);
      addTearDown(search.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...engineOverrides(sync: sync, gateway: gateway, search: search),
          ],
          retry: noAutomaticRetry,
          child: localizedApp(const Scaffold(body: SearchTabView())),
        ),
      );
      await pumpFrames(tester);
      await submit(tester, 'ubuntu');
      await pumpFrames(tester);
      await tester.ensureVisible(find.text('Scarica'));
      await tester.pump();
      await tester.tap(find.text('Scarica'));
      // The service re-reads the list at intervals until the file appears.
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      return repository;
    }

    testWidgets('first a sentence, then the system dialog', (tester) async {
      gateway = FakeEngineGateway(
        lifecycle: const EngineLifecycle(
          phase: EngineRunPhase.running,
          notifications: NotificationAccess.canAsk,
        ),
      );
      await pumpAndDownload(tester);

      expect(find.textContaining('un avviso quando'), findsOneWidget);
      expect(gateway.notificationPermissionRequests, 0);

      await tester.tap(find.text('Sì, avvisami'));
      await pumpFrames(tester);

      expect(gateway.notificationPermissionRequests, 1);
    });

    testWidgets('«no» no longer asks and does not open the dialog', (
      tester,
    ) async {
      gateway = FakeEngineGateway(
        lifecycle: const EngineLifecycle(
          phase: EngineRunPhase.running,
          notifications: NotificationAccess.canAsk,
        ),
      );
      await pumpAndDownload(tester);

      await tester.tap(find.text('No, grazie'));
      await pumpFrames(tester);

      expect(gateway.notificationPermissionRequests, 0);
      expect(gateway.notificationDeclines, 1);
    });

    testWidgets('already granted: no question', (tester) async {
      gateway = FakeEngineGateway();
      await pumpAndDownload(tester);

      expect(find.textContaining('un avviso quando'), findsNothing);
    });
  });

  group('waiting for Wi-Fi', () {
    const waiting = EngineLifecycle(phase: EngineRunPhase.waitingForWifi);

    testWidgets(
      'on a metered Wi-Fi it promises nothing, and leads to the switch',
      (tester) async {
        var opened = 0;
        final sync = EngineSyncService(repository: FakeEngineRepository());
        addTearDown(sync.dispose);
        final search = SearchService(repository: FakeEngineRepository());
        addTearDown(search.dispose);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              ...engineOverrides(
                sync: sync,
                gateway: FakeEngineGateway(
                  lifecycle: const EngineLifecycle(
                    phase: EngineRunPhase.waitingForWifi,
                    onMeteredWifi: true,
                  ),
                ),
                search: search,
              ),
            ],
            retry: noAutomaticRetry,
            child: localizedApp(
              Scaffold(body: SearchTabView(onOpenSettings: () => opened += 1)),
            ),
          ),
        );
        await pumpFrames(tester);

        expect(find.text('Questo Wi-Fi conta i dati'), findsOneWidget);
        expect(find.textContaining('riparto da solo'), findsNothing);
        expect(find.textContaining('devi fare niente'), findsNothing);

        await tester.tap(find.text('Vai all\'interruttore'));
        expect(opened, 1);
      },
    );

    testWidgets('says so without errors, and a search does not start', (
      tester,
    ) async {
      final repository = FakeEngineRepository();
      await pumpTab(tester, repository, lifecycle: waiting);

      expect(find.textContaining('riparto da solo'), findsOneWidget);
      await submit(tester, 'ubuntu');
      await pumpFrames(tester);

      expect(repository.startedSearches, isEmpty);
      expect(find.textContaining('Riprova'), findsNothing);
    });

    testWidgets('a search left failed is not shown as an error', (
      tester,
    ) async {
      final repository = FakeEngineRepository()
        ..searchStartFailure = const NetworkException('down');
      final tab = await pumpTab(tester, repository, lifecycle: waiting);
      await tab.search.submit(const SearchRequest(query: 'ubuntu'));
      await pumpFrames(tester);

      expect(tab.search.state.value, isA<SearchFailed>());
      expect(find.text('Riprova'), findsNothing);
      expect(find.textContaining('riparto da solo'), findsOneWidget);
    });
  });

  group('series among the results', () {
    String hashOf(String digit) => '${digit * 31}a';
    SearchResultItem episode(String digit, String name, {int sources = 42}) =>
        aSearchResult(
          hash: hashOf(digit),
          name: name,
          fileType: 'video',
          totalSources: sources,
          completeSources: sources,
        );
    // Three versions of the first episode, a second episode, a second
    // season; and a disc image that belongs to nothing.
    final seriesResults = [
      episode('1', 'Some.Show.S01E01.720p.ITA.mkv'),
      aSearchResult(hash: hash),
      episode('2', 'Some.Show.S01E01.1080p.ITA.mkv', sources: 30),
      episode('3', 'Some.Show.S01E01.WEB.ITA.mkv', sources: 20),
      episode('4', 'Some.Show.S01E02.ITA.mkv'),
      episode('5', 'Some.Show.S02E01.ITA.mkv'),
    ];

    // The same series in English: three episodes of the first season. In the
    // same card, with no language rules.
    final englishResults = [
      episode('7', 'Some.Show.S01E01.ENG.mkv'),
      episode('8', 'Some.Show.S01E02.ENG.mkv'),
      episode('9', 'Some.Show.S01E03.ENG.mkv'),
    ];

    // The fake engine answers with a search for «ubuntu»: here the series is
    // searched for, or it would drop under «Altri risultati» and off the screen.
    Future<_Tab> pumpSeries(
      WidgetTester tester,
      FakeEngineRepository repository, {
      required List<SearchResultItem> results,
      bool running = false,
    }) {
      repository.onReadSearch = (id) async => aSearchSession(
        searchId: id,
        query: 'some show',
        isRunning: running,
        results: repository.searchResults,
      );
      return pumpWithResults(tester, repository, results: results);
    }

    Finder anywhere(String text) => find.text(text, skipOffstage: false);

    Future<void> tapText(WidgetTester tester, String text) async {
      await tester.ensureVisible(anywhere(text).first);
      await tester.pump();
      await tester.tap(anywhere(text).first);
      await tester.pump();
    }

    testWidgets('a series arrives closed, and opens and closes', (
      tester,
    ) async {
      await pumpSeries(tester, FakeEngineRepository(), results: seriesResults);

      expect(anywhere('Some Show'), findsOneWidget);
      expect(anywhere('3 episodi · 2 stagioni'), findsOneWidget);
      expect(anywhere('Stagione 1'), findsNothing);
      expect(
        anywhere('Scarica'),
        findsOneWidget,
        reason: 'closed, the series does not show its episodes\' buttons',
      );
      expect(
        find.byKey(const ValueKey<String>(hash), skipOffstage: false),
        findsOneWidget,
        reason: 'the result on its own stays the usual card',
      );
      expect(
        anywhere('6 file pronti'),
        findsOneWidget,
        reason: 'the count at the top stays that of the files',
      );

      await tapText(tester, 'Some Show');

      expect(anywhere('Stagione 1'), findsOneWidget);
      expect(anywhere('Stagione 2'), findsOneWidget);
      expect(anywhere('Episodio 1'), findsNWidgets(2));
      expect(anywhere('Episodio 2'), findsOneWidget);
      expect(anywhere('Altre 2 versioni'), findsOneWidget);
      expect(anywhere('Scarica'), findsNWidgets(4));

      await tapText(tester, 'Some Show');

      expect(anywhere('Stagione 1'), findsNothing);
    });

    testWidgets('the other versions open under the episode', (tester) async {
      await pumpSeries(tester, FakeEngineRepository(), results: seriesResults);
      await tapText(tester, 'Some Show');
      await tapText(tester, 'Altre 2 versioni');

      expect(anywhere('Nascondi le altre versioni'), findsOneWidget);
      // Episode 1's box, as below: the versions sit inside it, each with
      // its name and its button, and are not cards with icon, type and
      // title, which looked like other results (Galaxy,
      // 2026-11-17).
      final episodeTile = find
          .ancestor(
            of: find.byKey(ValueKey<String>(hashOf('1')), skipOffstage: false),
            matching: find.byType(Container, skipOffstage: false),
          )
          .first;
      for (final (digit, name) in [
        ('2', 'Some.Show.S01E01.1080p.ITA.mkv'),
        ('3', 'Some.Show.S01E01.WEB.ITA.mkv'),
      ]) {
        for (final part in [
          find.byKey(ValueKey<String>(hashOf(digit)), skipOffstage: false),
          anywhere(name),
        ]) {
          expect(
            find.descendant(
              of: episodeTile,
              matching: part,
              skipOffstage: false,
            ),
            findsOneWidget,
            reason: digit,
          );
        }
      }
      expect(anywhere('Video'), findsNothing);
      expect(anywhere('Scarica'), findsNWidgets(6));
    });

    // «Scarica» on a version made it become the representative at the
    // re-read, and the episode's row and the version's swapped under the
    // finger (Galaxy, 2026-11-17).
    testWidgets('Scarica on a version or on an episode moves nothing', (
      tester,
    ) async {
      final repository = _QueueingRepository();
      final tab = await pumpSeries(tester, repository, results: seriesResults);
      await tapText(tester, 'Some Show');
      await tapText(tester, 'Altre 2 versioni');

      // The cards and the buttons, top to bottom.
      final keys = [
        'some show|',
        hash,
        for (final digit in ['1', '2', '3', '4', '5']) hashOf(digit),
      ];
      List<String> layout() {
        Finder of(String key) =>
            find.byKey(ValueKey<String>(key), skipOffstage: false);
        return [...keys]..sort(
          (a, b) => tester
              .getTopLeft(of(a))
              .dy
              .compareTo(tester.getTopLeft(of(b)).dy),
        );
      }

      final before = layout();
      expect(before.first, 'some show|');
      for (final digit in ['3', '4']) {
        final button = find.descendant(
          of: find.byKey(ValueKey<String>(hashOf(digit)), skipOffstage: false),
          matching: find.text('Scarica', skipOffstage: false),
          skipOffstage: false,
        );
        await tester.ensureVisible(button);
        await tester.pump();
        await tester.tap(button);
        await pumpFrames(tester);
        // The re-reads that follow a download, as in the app.
        await tab.search.refresh();
        await tab.sync.refreshDownloads();
        await pumpFrames(tester);

        expect(repository.commands, contains('search:${hashOf(digit)}'));
        expect(layout(), before, reason: digit);
        expect(
          find.descendant(
            of: find.byKey(
              ValueKey<String>(hashOf(digit)),
              skipOffstage: false,
            ),
            matching: find.text('In coda', skipOffstage: false),
            skipOffstage: false,
          ),
          findsOneWidget,
          reason: 'queued in its place',
        );
      }
      await tester.pump(const Duration(seconds: 10));
      await tester.pump(const Duration(minutes: 3));
    });

    // The representative still says «Scarica»: without the note, «Scarica 2
    // episodi» skipping episode 1 looked wrong.
    testWidgets('another version already taken says so on the episode\'s '
        'row, without opening anything', (tester) async {
      final repository = FakeEngineRepository();
      final tab = await pumpSeries(tester, repository, results: seriesResults);
      await tapText(tester, 'Some Show');
      expect(anywhere('Hai già un\'altra versione'), findsNothing);

      repository.downloadsAnswer = [aDownload(hash: hashOf('3'))];
      await tab.sync.refreshDownloads();
      await pumpFrames(tester);

      expect(anywhere('Hai già un\'altra versione'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(ValueKey<String>(hashOf('1')), skipOffstage: false),
          matching: anywhere('Scarica'),
          skipOffstage: false,
        ),
        findsOneWidget,
        reason: 'the representative does not say «In coda»: it is not',
      );
      expect(
        anywhere('Altre 2 versioni'),
        findsOneWidget,
        reason: 'the versions stay closed',
      );
    });

    testWidgets('«Altre versioni» sits inside its episode\'s row', (
      tester,
    ) async {
      await pumpSeries(tester, FakeEngineRepository(), results: seriesResults);
      await tapText(tester, 'Some Show');

      // The box of episode 1's row: the first container above its
      // Scarica button.
      final episodeTile = find
          .ancestor(
            of: find.byKey(ValueKey<String>(hashOf('1')), skipOffstage: false),
            matching: find.byType(Container, skipOffstage: false),
          )
          .first;
      expect(
        find.descendant(
          of: episodeTile,
          matching: anywhere('Altre 2 versioni'),
          skipOffstage: false,
        ),
        findsOneWidget,
        reason:
            'outside the row it looked like it belonged to the episode below',
      );
    });

    testWidgets('what is open stays open at the re-read', (tester) async {
      final repository = FakeEngineRepository();
      final tab = await pumpSeries(tester, repository, results: seriesResults);
      await tapText(tester, 'Some Show');
      await tapText(tester, 'Altre 2 versioni');

      // The re-read every 2 s: another order, one more episode.
      repository.searchResults = [
        ...seriesResults.reversed,
        episode('6', 'Some.Show.S01E03.ITA.mkv'),
      ];
      await tab.search.refresh();
      await pumpFrames(tester);

      expect(anywhere('Episodio 3'), findsOneWidget);
      expect(
        anywhere('Nascondi le altre versioni'),
        findsOneWidget,
        reason: 'neither the series nor the versions close by themselves',
      );

      // The field has scrolled away, above the open series: the new search
      // starts from the service, as the field would.
      await tab.search.submit(const SearchRequest(query: 'altro'));
      await pumpFrames(tester);

      expect(
        anywhere('Stagione 1'),
        findsNothing,
        reason: 'a new search starts closed again',
      );
    });

    testWidgets('Scarica on an episode downloads the file that represents it', (
      tester,
    ) async {
      final repository = FakeEngineRepository();
      await pumpSeries(tester, repository, results: seriesResults);
      await tapText(tester, 'Some Show');

      final button = find.descendant(
        of: find.byKey(ValueKey<String>(hashOf('4')), skipOffstage: false),
        matching: find.text('Scarica', skipOffstage: false),
        skipOffstage: false,
      );
      await tester.ensureVisible(button);
      await tester.pump();
      await tester.tap(button);
      await pumpFrames(tester);

      expect(repository.commands, contains('search:${hashOf('4')}'));
      await tester.pump(const Duration(seconds: 10));
      await tester.pump(const Duration(minutes: 3));
    });

    group('Download a season\'s episodes', () {
      // Season 1 of the results: episode 1 (hash 1, with two other
      // versions) and episode 2 (hash 4), 4.8 GB each.
      Future<FakeEngineRepository> openSeries(
        WidgetTester tester, {
        FakeEngineRepository? repository,
        List<SearchResultItem>? results,
        int? freeBytes,
      }) async {
        final engine = repository ?? FakeEngineRepository();
        if (freeBytes != null) {
          engine.statusAnswer = anEngineStatus(tempFreeBytes: freeBytes);
        }
        final tab = await pumpSeries(
          tester,
          engine,
          results: results ?? seriesResults,
        );
        await tab.sync.refreshStatus();
        await tab.sync.refreshDownloads();
        await pumpFrames(tester);
        await tapText(tester, 'Some Show');
        return engine;
      }

      Finder seasonAction() => find.textContaining(
        RegExp(r"^Scarica (l'episodio|\d+ episodi)$"),
        skipOffstage: false,
      );

      // The wait for the files just requested and the expiry of the «requested»:
      // no timer must be left hanging at the end of the test.
      Future<void> drainTimers(WidgetTester tester) async {
        await tester.pump(const Duration(seconds: 10));
        await tester.pump(const Duration(minutes: 3));
      }

      testWidgets(
        'asks for confirmation with how many and how much, and only then starts',
        (tester) async {
          final repository = await openSeries(tester);
          expect(seasonAction(), findsNWidgets(2));
          // How many start, not «the season»: the second has a single episode.
          expect(anywhere('Scarica 2 episodi'), findsOneWidget);
          expect(anywhere("Scarica l'episodio"), findsOneWidget);

          await tapText(tester, 'Scarica 2 episodi');
          await pumpFrames(tester);
          expect(find.text('Scarico 2 episodi, 8,94 GB'), findsOneWidget);

          await tester.tap(find.text('No, lascia stare'));
          await pumpFrames(tester);
          expect(
            repository.commands,
            isEmpty,
            reason: 'giving up starts nothing',
          );

          await tapText(tester, 'Scarica 2 episodi');
          await pumpFrames(tester);
          await tester.tap(find.widgetWithText(TextButton, 'Scarica').last);
          await pumpFrames(tester);

          expect(repository.commands, [
            'search:${hashOf('1')}',
            'search:${hashOf('4')}',
          ], reason: 'one file per episode, the one that represents it');
          // Still inside the wait for them to appear among the downloads: a tap
          // there would request it again.
          expect(
            find.descendant(
              of: find.byKey(
                ValueKey<String>(hashOf('1')),
                skipOffstage: false,
              ),
              matching: find.text('In coda', skipOffstage: false),
              skipOffstage: false,
            ),
            findsOneWidget,
            reason:
                'accepted by the engine, the episode no longer says «Scarica»',
          );
          await drainTimers(tester);
          expect(find.text('2 episodi in coda'), findsOneWidget);
        },
      );

      testWidgets('if they do not all fit none starts', (tester) async {
        // One episode alone would fit (9.6 GB on 12 GiB), two do not.
        final repository = await openSeries(
          tester,
          freeBytes: 12 * 1024 * 1024 * 1024,
        );

        await tapText(tester, 'Scarica 2 episodi');
        await pumpFrames(tester);

        expect(
          find.byType(AlertDialog),
          findsNothing,
          reason: 'does not ask confirmation for what cannot start',
        );
        expect(
          find.textContaining(
            'Questi episodi non ci stanno: servono circa 17,88 GB liberi.',
          ),
          findsOneWidget,
        );
        expect(repository.commands, isEmpty);
      });

      testWidgets('a partial refusal says so, and the refused one is left to '
          'download', (tester) async {
        final repository = FakeEngineRepository()
          ..searchDownloadFailures[hashOf('4')] = const EngineRejectedException(
            'no',
            code: 'amuled_rejected',
          );
        await openSeries(tester, repository: repository);

        await tapText(tester, 'Scarica 2 episodi');
        await pumpFrames(tester);
        await tester.tap(find.widgetWithText(TextButton, 'Scarica').last);
        await pumpFrames(tester);
        await drainTimers(tester);

        expect(find.text('1 di 2 episodi in coda'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(ValueKey<String>(hashOf('4')), skipOffstage: false),
            matching: find.text('Scarica', skipOffstage: false),
            skipOffstage: false,
          ),
          findsOneWidget,
          reason: 'the refused episode keeps its button',
        );
      });

      testWidgets('skips what is already there, and disappears when nothing is '
          'left', (tester) async {
        // The downloads list counts more than the result's status, as
        // for each episode's button.
        final repository = FakeEngineRepository()
          ..downloadsAnswer = [
            aDownload(hash: hashOf('4'), status: DownloadStatus.completed),
            aDownload(hash: hashOf('5')),
          ];
        await openSeries(
          tester,
          repository: repository,
          results: [
            episode('1', 'Some.Show.S01E01.ITA.mkv'),
            aSearchResult(
              hash: hashOf('4'),
              name: 'Some.Show.S01E02.ITA.mkv',
              fileType: 'video',
              status: SearchResultStatus.downloaded,
            ),
            aSearchResult(
              hash: hashOf('5'),
              name: 'Some.Show.S02E01.ITA.mkv',
              fileType: 'video',
              status: SearchResultStatus.queued,
            ),
          ],
        );
        expect(
          seasonAction(),
          findsOneWidget,
          reason: 'season 2 is all queued: nothing to download',
        );
        expect(
          anywhere("Scarica l'episodio"),
          findsOneWidget,
          reason: 'the count is of what starts, not of what is there',
        );

        await tapText(tester, "Scarica l'episodio");
        await pumpFrames(tester);
        expect(find.text('Scarico 1 episodio, 4,47 GB'), findsOneWidget);
        await tester.tap(find.widgetWithText(TextButton, 'Scarica').last);
        await pumpFrames(tester);

        expect(repository.commands, ['search:${hashOf('1')}']);
        await drainTimers(tester);
      });

      // No language rules: one file per episode, the most
      // available, on a tie the first of the results
      // (docs/plans/series_grouping_v2.md, *Revised 2026-11-18*).
      testWidgets('one file per episode, of any language', (tester) async {
        final repository = await openSeries(
          tester,
          results: [...seriesResults, ...englishResults],
        );

        await tapText(tester, 'Scarica 3 episodi');
        await pumpFrames(tester);
        await tester.tap(find.widgetWithText(TextButton, 'Scarica').last);
        await pumpFrames(tester);

        expect(repository.commands, [
          for (final digit in ['1', '4', '9']) 'search:${hashOf(digit)}',
        ], reason: 'episodes 1 and 2 Italian, 3 English');
        await drainTimers(tester);
      });
    });

    testWidgets(
      'one card with the files of every language, with neither language nor '
      '«Altre lingue»',
      (tester) async {
        await pumpSeries(
          tester,
          FakeEngineRepository(),
          results: [...seriesResults, ...englishResults],
        );

        expect(anywhere('Some Show'), findsOneWidget);
        expect(anywhere('4 episodi · 2 stagioni'), findsOneWidget);
        for (final text in ['Italiano', 'Inglese', 'Altre lingue (1)']) {
          expect(anywhere(text), findsNothing, reason: text);
        }
      },
    );

    testWidgets(
      'while the search is searching, the counts are «trovati finora»',
      (tester) async {
        final repository = FakeEngineRepository();
        final tab = await pumpSeries(
          tester,
          repository,
          results: seriesResults,
          running: true,
        );

        expect(anywhere('3 episodi trovati finora'), findsOneWidget);
        expect(
          anywhere('3 episodi · 2 stagioni'),
          findsNothing,
          reason: 'a total, while results are still arriving',
        );

        // Finished, the count is the usual one.
        repository.onReadSearch = (id) async => aSearchSession(
          searchId: id,
          query: 'some show',
          results: repository.searchResults,
        );
        await tab.search.refresh();
        await pumpFrames(tester);
        expect(anywhere('3 episodi · 2 stagioni'), findsOneWidget);
        expect(anywhere('3 episodi trovati finora'), findsNothing);
      },
    );

    testWidgets(
      'a series of extras only says how many files, not «0 episodi»',
      (tester) async {
        await pumpSeries(
          tester,
          FakeEngineRepository(),
          results: [
            episode('7', 'Some.Show.S01E00.Recap.mkv'),
            episode('8', 'Some.Show.S02E00.Recap.mkv'),
          ],
        );

        expect(anywhere('2 file'), findsOneWidget);
        expect(anywhere('0 episodi'), findsNothing);
      },
    );

    testWidgets('what lacks the searched words sits under «Altri '
        'risultati»', (tester) async {
      await pumpSeries(tester, FakeEngineRepository(), results: seriesResults);

      // The disc image has neither «some» nor «show»: it drops, below the divider.
      await tester.ensureVisible(anywhere('Altri risultati'));
      await tester.pump();
      expect(
        tester.getTopLeft(anywhere('Some Show')).dy,
        lessThan(tester.getTopLeft(anywhere('Altri risultati')).dy),
      );
      expect(
        tester.getTopLeft(anywhere('Altri risultati')).dy,
        lessThan(
          tester
              .getTopLeft(
                find.byKey(const ValueKey<String>(hash), skipOffstage: false),
              )
              .dy,
        ),
      );
    });

    testWidgets('an episode alone stays a card', (tester) async {
      await pumpSeries(
        tester,
        FakeEngineRepository(),
        results: [episode('1', 'Some.Show.S01E01.ITA.mkv')],
      );

      expect(find.byType(SeriesCard, skipOffstage: false), findsNothing);
      expect(
        find.byKey(ValueKey<String>(hashOf('1')), skipOffstage: false),
        findsOneWidget,
      );
    });
  });
}

class _TypeRecording extends FakeEngineRepository {
  final List<SearchFileType> types = [];

  @override
  Future<int> startSearch({
    required String query,
    SearchScope scope = SearchScope.global,
    SearchFileType fileType = SearchFileType.any,
  }) {
    types.add(fileType);
    return super.startSearch(query: query, scope: scope, fileType: fileType);
  }
}
