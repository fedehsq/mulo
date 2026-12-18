import 'dart:async';

import 'package:amule_api/amule_api.dart';
import 'package:amule_api/testing.dart';
import 'package:mule/models/search_groups.dart';
import 'package:mule/providers/amule_providers.dart';
import 'package:mule/providers/engine_sync_service.dart';
import 'package:mule/providers/search_service.dart';
import 'package:mule/services/search_grouping.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../support/container.dart';

void main() {
  late FakeEngineRepository engine;
  late EngineSyncService service;

  setUp(() {
    engine = FakeEngineRepository();
    service = EngineSyncService(repository: engine);
    addTearDown(service.dispose);
  });

  test('the notifier mirrors the service, error included', () async {
    final container = createContainer(
      overrides: [engineSyncServiceProvider.overrideWithValue(service)],
    );
    final sub = container.listen(engineStatusProvider, (_, _) {});
    addTearDown(sub.close);
    expect(sub.read(), isA<SyncedLoading<EngineStatus>>());

    await service.refreshStatus();
    expect(sub.read().valueOrNull, isNotNull);

    engine.statusAnswer = const NetworkException('down');
    await service.refreshStatus();

    // The bug was here: `AsyncError` kept the value, and the UI read that.
    expect(sub.read(), isA<SyncedFailure<EngineStatus>>());
    expect(sub.read().valueOrNull, isNull);
  });

  test('failed preferences are re-read when the engine comes back', () async {
    var daemonUp = false;
    final transport = FakeTransport(
      (_) => daemonUp
          ? FakeResponse(body: preferencesPayload())
          : const FakeResponse(statusCode: 503, body: {}),
    );
    engine.statusAnswer = const NetworkException('down');
    final container = createContainer(
      overrides: [
        engineSyncServiceProvider.overrideWithValue(service),
        amuleRepositoryProvider.overrideWithValue(
          AmuleRepository(
            apiClient: AmuleApiClient(dioWith(transport)),
            dio: dioWith(transport),
          ),
        ),
      ],
    );
    final sub = container.listen(
      enginePreferencesControllerProvider,
      (_, _) {},
    );
    addTearDown(sub.close);

    await expectLater(
      container.read(enginePreferencesControllerProvider.future),
      throwsA(isA<DaemonUnavailableException>()),
    );

    daemonUp = true;
    engine.statusAnswer = anEngineStatus();
    await service.refreshStatus();

    final prefs = await container.read(
      enginePreferencesControllerProvider.future,
    );
    expect(prefs, isA<EnginePreferences>());
  });

  test('with the daemon not attached the engine is not reachable', () async {
    final container = createContainer(
      overrides: [engineSyncServiceProvider.overrideWithValue(service)],
    );
    final sub = container.listen(engineReachableProvider, (_, _) {});
    addTearDown(sub.close);

    engine.statusAnswer = anEngineStatus(ecConnected: false);
    await service.refreshStatus();
    expect(sub.read(), isFalse);

    engine.statusAnswer = anEngineStatus();
    await service.refreshStatus();
    expect(sub.read(), isTrue);
  });

  test(
    'the preferences are re-read also when only the daemon comes back',
    () async {
      // `amuleapi` answers `/status` with `ec_connected:false` and `503` to the
      // rest: whoever looked only at "answers" never re-read again.
      var daemonUp = false;
      final transport = FakeTransport(
        (_) => daemonUp
            ? FakeResponse(body: preferencesPayload())
            : const FakeResponse(statusCode: 503, body: {}),
      );
      engine.statusAnswer = anEngineStatus(ecConnected: false);
      await service.refreshStatus();
      final container = createContainer(
        overrides: [
          engineSyncServiceProvider.overrideWithValue(service),
          amuleRepositoryProvider.overrideWithValue(
            AmuleRepository(
              apiClient: AmuleApiClient(dioWith(transport)),
              dio: dioWith(transport),
            ),
          ),
        ],
      );
      final sub = container.listen(
        enginePreferencesControllerProvider,
        (_, _) {},
      );
      addTearDown(sub.close);
      await expectLater(
        container.read(enginePreferencesControllerProvider.future),
        throwsA(isA<DaemonUnavailableException>()),
      );

      daemonUp = true;
      engine.statusAnswer = anEngineStatus();
      await service.refreshStatus();

      final prefs = await container.read(
        enginePreferencesControllerProvider.future,
      );
      expect(prefs, isA<EnginePreferences>());
    },
  );

  test('the search notifier mirrors the service and rethrows', () async {
    final search = SearchService(repository: engine);
    addTearDown(search.dispose);
    engine.searchStartFailure = const NetworkException('down');
    final container = createContainer(
      overrides: [searchServiceProvider.overrideWithValue(search)],
    );
    final sub = container.listen(searchControllerProvider, (_, _) {});
    addTearDown(sub.close);
    final notifier = container.read(searchControllerProvider.notifier);

    await notifier.submitSearch('ubuntu');
    expect(sub.read(), isA<SearchFailed>());

    engine.searchStartFailure = null;
    engine.searchResults = [aSearchResult()];
    await notifier.retry();

    expect(sub.read(), isA<SearchShowing>());
  });

  test('the series follow the filtered results, read after read', () async {
    final search = SearchService(repository: engine);
    addTearDown(search.dispose);
    final container = createContainer(
      overrides: [searchServiceProvider.overrideWithValue(search)],
    );
    final sub = container.listen(searchEntriesProvider, (_, _) {});
    addTearDown(sub.close);
    expect(sub.read(), isEmpty, reason: 'no search, no entries');

    SearchResultItem episode(String hash, String name) =>
        aSearchResult(hash: hash, name: name, fileType: 'video');
    engine.searchResults = [
      episode('${'1' * 31}a', 'Some.Show.S01E01.mkv'),
      aSearchResult(hash: '${'2' * 31}a'),
      // A disguised executable: the anti-fake filter removes it, and it does
      // not become the third episode.
      episode('${'3' * 31}a', 'Some.Show.S01E03.mkv.exe'),
    ];
    await container.read(searchControllerProvider.notifier).submitSearch('x');

    // The fake engine's session searches «ubuntu»: the episode, which does
    // not have that word, moves down below «Altri risultati».
    expect(sub.read().map((entry) => entry.runtimeType), [
      SingleResult,
      OtherResultsDivider,
      SingleResult,
    ], reason: 'a lone episode stays a card, and the fake does not count');

    engine.searchResults = [
      ...engine.searchResults,
      episode('${'4' * 31}a', 'Some.Show.S01E02.mkv'),
    ];
    await search.refresh();

    final series = sub.read().whereType<SeriesGroup>().single;
    expect(series.fileCount, 2);
    expect(
      series.seasons.single.episodes.map((e) => e.first),
      [1, 2],
      reason: 'the second episode, arrived with the re-read, forms the series',
    );
    expect(sub.read().first, isA<SingleResult>());
  });

  // No language rules: one file per episode, the most available, on a tie
  // the first among the results, whatever language the name says
  // (docs/plans/series_grouping_v2.md, *Revised 2026-11-18*).
  test('«Scarica N episodi» takes one file per episode, in any '
      'language', () {
    SearchResultItem episode(String digit, String name, {int sources = 42}) =>
        aSearchResult(
          hash: '${digit * 31}a',
          name: name,
          fileType: 'video',
          totalSources: sources,
          completeSources: sources,
        );
    final first = episode('1', 'Some.Show.S01E01.ENG.mkv');
    final second = episode('2', 'Some.Show.S01E02.ITA.mkv');
    final third = episode('3', 'Some.Show.S01E03.SPANISH.mkv');
    final container = createContainer(
      overrides: [
        engineSyncServiceProvider.overrideWithValue(service),
        searchEntriesProvider.overrideWithValue(
          groupSearchResults([
            first,
            episode('4', 'Some.Show.S01E02.ENG.mkv', sources: 1),
            episode('5', 'Some.Show.S01E01.ITA.mkv'),
            second,
            third,
          ], query: ''),
        ),
      ],
    );
    final series = container
        .read(searchEntriesProvider)
        .whereType<SeriesGroup>()
        .single;

    expect(container.read(seasonDownloadsProvider(series.key, 1)), [
      first,
      second,
      third,
    ]);
    expect(
      container.read(seasonDownloadsProvider(series.key, 2)),
      isEmpty,
      reason: 'a season that does not exist',
    );
    expect(
      container.read(seasonDownloadsProvider('other show|', 1)),
      isEmpty,
      reason: 'a series that does not exist',
    );
  });

  group('flows touching downloads and search', () {
    late SearchService search;
    late EngineSyncService sync;
    late ProviderContainer container;

    // Real services on the fake engine, wired as in `bootstrap.dart`.
    setUp(() {
      search = SearchService(repository: engine);
      addTearDown(search.dispose);
      sync = EngineSyncService(
        repository: engine,
        refreshSearch: search.refresh,
      );
      addTearDown(sync.dispose);
      container = createContainer(
        overrides: [
          engineSyncServiceProvider.overrideWithValue(sync),
          searchServiceProvider.overrideWithValue(search),
        ],
      );
    });

    test('downloading a result starts it and re-reads the search', () async {
      final sub = container.listen(searchControllerProvider, (_, _) {});
      addTearDown(sub.close);
      final notifier = container.read(searchControllerProvider.notifier);
      final item = aSearchResult();
      engine.searchResults = [item];
      await notifier.submitSearch('ubuntu');

      engine
        ..downloadsAnswer = [aDownload(hash: item.hash)]
        ..searchResults = [
          aSearchResult(hash: item.hash, status: SearchResultStatus.queued),
        ];
      await notifier.download(item);

      expect(engine.commands, ['search:${item.hash}']);
      final state = sub.read() as SearchShowing;
      expect(state.session.results.single.status, SearchResultStatus.queued);
    });

    test('the details\' «Aggiorna» re-reads status and search', () async {
      final sub = container.listen(engineStatusProvider, (_, _) {});
      addTearDown(sub.close);
      engine.searchResults = [aSearchResult()];
      await container.read(searchControllerProvider.notifier).submitSearch('x');
      final reads = engine.searchReads.length;

      await container.read(engineStatusProvider.notifier).refreshDetails();

      expect(sub.read(), isA<SyncedData<EngineStatus>>());
      expect(engine.searchReads.length, reads + 1);
    });
  });

  test('a speed update does not re-read the preferences', () async {
    final transport = FakeTransport.json(preferencesPayload());
    final container = createContainer(
      overrides: [
        engineSyncServiceProvider.overrideWithValue(service),
        amuleRepositoryProvider.overrideWithValue(
          AmuleRepository(
            apiClient: AmuleApiClient(dioWith(transport)),
            dio: dioWith(transport),
          ),
        ),
      ],
    );
    final sub = container.listen(
      enginePreferencesControllerProvider,
      (_, _) {},
    );
    addTearDown(sub.close);
    await service.refreshStatus();
    await container.read(enginePreferencesControllerProvider.future);
    final reads = transport.requests.length;

    await service.refreshStatus();
    await container.read(enginePreferencesControllerProvider.future);

    expect(transport.requests.length, reads);
  });

  group('the preferences on returning to the foreground', () {
    late FakeTransport transport;
    late int minFreeSpace;

    ProviderContainer prefsContainer() {
      minFreeSpace = 1024;
      transport = FakeTransport(
        (_) => FakeResponse(
          body: preferencesPayload(minFreeSpaceMebibytes: minFreeSpace),
        ),
      );
      return createContainer(
        overrides: [
          engineSyncServiceProvider.overrideWithValue(service),
          amuleRepositoryProvider.overrideWithValue(
            AmuleRepository(
              apiClient: AmuleApiClient(dioWith(transport)),
              dio: dioWith(transport),
            ),
          ),
        ],
      );
    }

    test('are re-read, with the previous values on screen', () async {
      final container = prefsContainer();
      final states = <AsyncValue<EnginePreferences>>[];
      final sub = container.listen(
        enginePreferencesControllerProvider,
        (_, next) => states.add(next),
      );
      addTearDown(sub.close);
      await service.refreshStatus();
      await container.read(enginePreferencesControllerProvider.future);
      final reads = transport.requests.length;
      states.clear();

      // Changed by someone else (the web interface) while the app was in
      // the background.
      minFreeSpace = 4096;
      service.onAppResumed();
      await container.read(enginePreferencesControllerProvider.future);

      expect(transport.requests.length, reads + 1);
      expect(sub.read().value?.minFreeSpaceMib, 4096);
      expect(
        states.every((state) => state.hasValue),
        isTrue,
        reason: 'the re-read must not go through a loading with no value',
      );
    });

    test('with the engine unreachable they are not re-read', () async {
      final container = prefsContainer();
      final sub = container.listen(
        enginePreferencesControllerProvider,
        (_, _) {},
      );
      addTearDown(sub.close);
      engine.statusAnswer = anEngineStatus(ecConnected: false);
      await service.refreshStatus();
      await container.read(enginePreferencesControllerProvider.future);
      final reads = transport.requests.length;

      service.onAppResumed();
      await container.read(enginePreferencesControllerProvider.future);

      expect(transport.requests.length, reads);
    });
  });

  test(
    'a failed save reaches the caller and does not touch the state',
    () async {
      final transport = FakeTransport((options) {
        if (options.method == 'PATCH') {
          return const FakeResponse(statusCode: 503, body: {});
        }
        return FakeResponse(
          body: preferencesPayload(minFreeSpaceMebibytes: 2048),
        );
      });
      final container = createContainer(
        overrides: [
          engineSyncServiceProvider.overrideWithValue(service),
          amuleRepositoryProvider.overrideWithValue(
            AmuleRepository(
              apiClient: AmuleApiClient(dioWith(transport)),
              dio: dioWith(transport),
            ),
          ),
        ],
      );
      final sub = container.listen(
        enginePreferencesControllerProvider,
        (_, _) {},
      );
      addTearDown(sub.close);
      await container.read(enginePreferencesControllerProvider.future);
      final notifier = container.read(
        enginePreferencesControllerProvider.notifier,
      );

      await expectLater(
        notifier.selectSpeedProfile(SpeedProfilePreset.night),
        throwsA(isA<DaemonUnavailableException>()),
      );
      expect(sub.read().hasError, isFalse);
      expect(sub.read().value?.minFreeSpaceMib, 2048);
    },
  );

  group('the server list', () {
    ProviderContainer serversContainer() => createContainer(
      overrides: [
        engineSyncServiceProvider.overrideWithValue(service),
        amuleRepositoryProvider.overrideWithValue(engine),
      ],
    );

    test('whoever writes re-reads it', () async {
      engine.serversAnswer = [anEd2kServer()];
      final container = serversContainer();
      final sub = container.listen(serverListControllerProvider, (_, _) {});
      addTearDown(sub.close);
      await container.read(serverListControllerProvider.future);
      expect(engine.serversReads, 1);

      engine.serversAnswer = [anEd2kServer(), anEd2kServer(ecid: 2)];
      await container
          .read(serverListControllerProvider.notifier)
          .add(address: '203.0.113.9:4661', name: 'Nuovo');
      await container.read(serverListControllerProvider.future);

      expect(engine.commands, ['addServer:203.0.113.9:4661:Nuovo']);
      expect(engine.serversReads, 2);
      expect(sub.read().value, hasLength(2));
    });

    test(
      'whoever comes back re-reads it: with nobody watching it does not stay',
      () async {
        final container = serversContainer();
        final first = container.listen(serverListControllerProvider, (_, _) {});
        await container.read(serverListControllerProvider.future);
        first.close();
        await container.pump();

        final again = container.listen(serverListControllerProvider, (_, _) {});
        addTearDown(again.close);
        await container.read(serverListControllerProvider.future);

        expect(engine.serversReads, 2);
      },
    );

    test('a write that ends with the screen closed does not throw', () async {
      final slow = _SlowServerRemoval();
      final container = createContainer(
        overrides: [
          engineSyncServiceProvider.overrideWithValue(service),
          amuleRepositoryProvider.overrideWithValue(slow),
        ],
      );
      final sub = container.listen(serverListControllerProvider, (_, _) {});
      await container.read(serverListControllerProvider.future);
      final controller = container.read(serverListControllerProvider.notifier);

      final removing = controller.remove(anEd2kServer(ecid: 3));
      sub.close();
      await container.pump();
      slow.removed.complete();

      await expectLater(removing, completes);
    });

    test('a refused write reaches whoever asked for it', () async {
      final container = serversContainer();
      final sub = container.listen(serverListControllerProvider, (_, _) {});
      addTearDown(sub.close);
      await container.read(serverListControllerProvider.future);
      engine.commandFailure = const EngineRejectedException(
        'connected',
        code: 'amuled_rejected',
      );

      await expectLater(
        container
            .read(serverListControllerProvider.notifier)
            .remove(anEd2kServer(ecid: 3)),
        throwsA(isA<EngineRejectedException>()),
      );
      // The list stays as it was: nothing changed.
      expect(sub.read().hasError, isFalse);
    });
  });

  group('the stop on low disk space', () {
    final stopping = anEnginePreferences();

    Future<
      (
        EnginePreferencesController,
        ProviderSubscription<AsyncValue<EnginePreferences>>,
      )
    >
    loaded() async {
      engine.preferencesAnswer = stopping;
      final container = createContainer(
        overrides: [
          engineSyncServiceProvider.overrideWithValue(service),
          amuleRepositoryProvider.overrideWithValue(engine),
        ],
      );
      final sub = container.listen(
        enginePreferencesControllerProvider,
        (_, _) {},
      );
      addTearDown(sub.close);
      await container.read(enginePreferencesControllerProvider.future);
      return (
        container.read(enginePreferencesControllerProvider.notifier),
        sub,
      );
    }

    test('the switch moves at once, before the engine answers', () async {
      final (notifier, sub) = await loaded();
      engine.diskStopGate = Completer<void>();

      final writing = notifier.setStopsOnLowDiskSpace(false);

      expect(sub.read().value?.stopsOnLowDiskSpace, isFalse);
      engine.diskStopGate!.complete();
      await writing;
      expect(engine.diskStopWrites, [false]);
      expect(sub.read().value?.stopsOnLowDiskSpace, isFalse);
      // The threshold stays as it was: the switch does not touch it.
      expect(sub.read().value?.minFreeSpaceMib, 5120);
    });

    test(
      'a refusal puts the switch back where it was, and reaches the caller',
      () async {
        final (notifier, sub) = await loaded();
        engine.diskStopFailure = const EngineRejectedException(
          'no',
          code: 'amuled_rejected',
        );

        await expectLater(
          notifier.setStopsOnLowDiskSpace(false),
          throwsA(isA<EngineRejectedException>()),
        );
        expect(sub.read().hasError, isFalse);
        expect(sub.read().value?.stopsOnLowDiskSpace, isTrue);
      },
    );

    test(
      'a refusal after a re-read does not cover the re-read value',
      () async {
        engine.preferencesAnswer = stopping;
        final container = createContainer(
          overrides: [
            engineSyncServiceProvider.overrideWithValue(service),
            amuleRepositoryProvider.overrideWithValue(engine),
          ],
        );
        final sub = container.listen(
          enginePreferencesControllerProvider,
          (_, _) {},
        );
        addTearDown(sub.close);
        await container.read(enginePreferencesControllerProvider.future);
        engine.diskStopGate = Completer<void>();
        engine.diskStopFailure = const EngineRejectedException(
          'no',
          code: 'amuled_rejected',
        );

        final writing = container
            .read(enginePreferencesControllerProvider.notifier)
            .setStopsOnLowDiskSpace(false);
        // While the PATCH is in flight the tab re-reads, and the engine says
        // something else: it is the freshest read, and the refusal must not
        // cover it.
        engine.preferencesAnswer = anEnginePreferences(minFreeSpaceMib: 1024);
        container.invalidate(enginePreferencesControllerProvider);
        await container.read(enginePreferencesControllerProvider.future);
        engine.diskStopGate!.complete();
        await expectLater(writing, throwsA(isA<EngineRejectedException>()));

        expect(sub.read().value?.minFreeSpaceMib, 1024);
      },
    );
  });
}

/// A `removeServer` that finishes when the test says so.

class _SlowServerRemoval extends FakeEngineRepository {
  final removed = Completer<void>();

  @override
  Future<void> removeServer(int ecid) => removed.future;
}
