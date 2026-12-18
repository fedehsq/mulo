import 'package:amule_api/amule_api.dart';
import 'package:amule_api/testing.dart';
import 'package:dio/dio.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/misc.dart';
import 'package:mule/config/engine_config.dart';
import 'package:mule/providers/amule_providers.dart';
import 'package:mule/providers/engine_sync_service.dart';
import 'package:mule/providers/search_service.dart';

import '../support/container.dart';

// The app's notifiers over the real repository and the real generated client,
// on a fake transport: they lived in `amule_repository_test.dart`, and stayed
// in the app when the repository moved to `packages/amule_api` — what they
// test is the providers' wiring, which the package does not have.

// `bootstrap.dart` builds the repository: the same here, on the test's Dio.
AmuleRepository _repositoryOver(Dio dio) =>
    AmuleRepository(apiClient: AmuleApiClient(dio), dio: dio);

/// The overrides of every test: the fake HTTP client, and the real service
/// over the real repository, not started — the test asks for the reads.
List<Override> _overridesOver(FakeTransport transport) => [
  amuleRepositoryProvider.overrideWithValue(
    _repositoryOver(dioWith(transport, baseUrl: engineConfig.apiOrigin)),
  ),
  engineSyncServiceProvider.overrideWith((ref) {
    final service = EngineSyncService(
      repository: ref.watch(amuleRepositoryProvider),
    );
    ref.onDispose(service.dispose);
    return service;
  }),
  searchServiceProvider.overrideWith((ref) {
    final service = SearchService(
      repository: ref.watch(amuleRepositoryProvider),
    );
    ref.onDispose(service.dispose);
    return service;
  }),
];

const String _link =
    'ed2k://|file|test.zip|493|551520EB1D4C2B09462C20AC911B0E9E|/';

void main() {
  group('the notifiers over AmuleRepository', () {
    test('starts a search and returns the mapped results', () async {
      final transport = FakeTransport((options) {
        if (options.path == '/api/v1/search') {
          return const FakeResponse(
            statusCode: 202,
            body: {
              'search_id': 7,
              'query': 'ubuntu',
              'type': 'global',
              'state': 'running',
            },
          );
        }
        if (options.path == '/api/v1/search/7/results') {
          return const FakeResponse(
            body: {
              'results': [
                {
                  'hash': '0123456789abcdef0123456789abcdef',
                  'name': 'ubuntu-24.04-desktop-amd64.iso',
                  'size_bytes': 4800000000,
                  'sources': {'total': 42, 'complete': 39},
                  'already_downloaded': false,
                  'status': 'new',
                  'file_type': 'disc_image',
                },
              ],
              'search_id': 7,
              'query': 'ubuntu',
              'progress': {
                'state': 'running',
                'type': 'global',
                'kad_active': false,
                'percent': 50,
              },
            },
          );
        }
        return const FakeResponse(statusCode: 404, body: {});
      });

      final container = createContainer(overrides: _overridesOver(transport));
      final sub = container.listen(searchControllerProvider, (_, _) {});
      addTearDown(sub.close);

      await container
          .read(searchControllerProvider.notifier)
          .submitSearch('ubuntu');
      final state = container.read(searchControllerProvider);
      final session = (state as SearchShowing).session;
      expect(session.searchId, 7);
      expect(session.results.single.name, 'ubuntu-24.04-desktop-amd64.iso');
      expect(session.results.single.totalSources, 42);
    });

    test('handles start, pause, resume and removal of downloads', () async {
      const hash = '551520eb1d4c2b09462c20ac911b0e9e';
      var paused = false;
      final transport = FakeTransport((options) {
        if (options.path == '/api/v1/search/results/$hash/download') {
          return const FakeResponse(statusCode: 202);
        }
        if (options.path == '/api/v1/downloads' && options.method == 'GET') {
          return FakeResponse(
            body: downloadsPayload([
              downloadPayload(
                hash: hash,
                status: paused ? 'paused' : 'completed',
                percent: paused ? 40 : 100,
              ),
            ]),
          );
        }
        if (options.path == '/api/v1/downloads/$hash' &&
            options.method == 'PATCH') {
          paused = true;
          return FakeResponse(
            body: downloadPayload(hash: hash, status: 'paused', percent: 40),
          );
        }
        return const FakeResponse(statusCode: 404, body: {});
      });

      final container = createContainer(overrides: _overridesOver(transport));

      await container
          .read(searchControllerProvider.notifier)
          .download(aSearchResult(hash: hash));
      final items = container.read(downloadsControllerProvider).valueOrNull!;
      expect(items.single.isCompleted, isTrue);

      await container
          .read(downloadsControllerProvider.notifier)
          .togglePause(items.single);
      final pausedItems = container
          .read(downloadsControllerProvider)
          .valueOrNull!;
      expect(pausedItems.single.isPaused, isTrue);
    });

    test(
      'the X on a finished file sends its hash and clears only that one',
      () async {
        const hash = '551520eb1d4c2b09462c20ac911b0e9e';
        final transport = FakeTransport((options) {
          if (options.path == '/api/v1/downloads_clear_completed') {
            return const FakeResponse(
              body: {
                'results': [
                  {'id': hash, 'ok': true},
                ],
              },
            );
          }
          return FakeResponse(body: downloadsPayload(const []));
        });
        final container = createContainer(overrides: _overridesOver(transport));

        await container
            .read(downloadsControllerProvider.notifier)
            .removeDownload(
              aDownload(
                hash: hash,
                status: DownloadStatus.completed,
                canClearFromList: true,
              ),
            );

        expect(transport.requestBodies.first, {'hash': hash});
      },
    );

    test(
      'an unfinished download is cancelled with DELETE, not cleared',
      () async {
        const hash = '551520eb1d4c2b09462c20ac911b0e9e';
        final transport = FakeTransport((options) {
          if (options.method == 'DELETE') {
            return const FakeResponse(statusCode: 204);
          }
          if (options.method == 'PATCH') {
            return FakeResponse(
              body: downloadPayload(hash: hash, status: 'paused'),
            );
          }
          return FakeResponse(body: downloadsPayload(const []));
        });
        final container = createContainer(overrides: _overridesOver(transport));

        // Between the pause and the DELETE the service waits: time is fake.
        fakeAsync((async) {
          container
              .read(downloadsControllerProvider.notifier)
              .removeDownload(
                aDownload(hash: hash, status: DownloadStatus.downloading),
              );
          async.elapse(const Duration(seconds: 3));
        });

        expect(
          transport.requests
              .where((r) => r.method == 'PATCH' || r.method == 'DELETE')
              .map((r) => '${r.method} ${r.path}'),
          ['PATCH /api/v1/downloads/$hash', 'DELETE /api/v1/downloads/$hash'],
          reason: 'first the pause, then the DELETE',
        );
        expect(
          transport.requests.map((r) => r.path),
          isNot(contains('/api/v1/downloads_clear_completed')),
        );
      },
    );

    test(
      'drops fake results (.exe, double extensions, tiny videos) and sorts by complete sources',
      () async {
        final transport = FakeTransport((options) {
          if (options.path == '/api/v1/search') {
            return const FakeResponse(
              statusCode: 202,
              body: {
                'search_id': 9,
                'query': 'ubuntu',
                'type': 'global',
                'state': 'running',
              },
            );
          }
          if (options.path == '/api/v1/search/9/results') {
            return const FakeResponse(
              body: {
                'results': [
                  {
                    'hash': 'aaaa0000000000000000000000000001',
                    'name': 'ubuntu_installer_update.exe',
                    'size_bytes': 1500000,
                    'sources': {'total': 500, 'complete': 500},
                    'already_downloaded': false,
                    'status': 'new',
                    'file_type': 'program',
                  },
                  {
                    'hash': 'aaaa0000000000000000000000000002',
                    'name': 'ubuntu-24.04-netboot.tar.gz',
                    'size_bytes': 95000000,
                    'sources': {'total': 8, 'complete': 3},
                    'already_downloaded': false,
                    'status': 'new',
                    'file_type': 'archive',
                  },
                  {
                    'hash': 'aaaa0000000000000000000000000003',
                    'name': 'ubuntu-24.04-desktop-amd64.iso',
                    'size_bytes': 4800000000,
                    'sources': {'total': 42, 'complete': 39},
                    'already_downloaded': false,
                    'status': 'new',
                    'file_type': 'disc_image',
                  },
                  {
                    'hash': 'aaaa0000000000000000000000000004',
                    'name': 'ubuntu-fake-tiny.iso',
                    'size_bytes': 512,
                    'sources': {'total': 90, 'complete': 90},
                    'already_downloaded': false,
                    'status': 'new',
                    'file_type': 'disc_image',
                  },
                ],
                'search_id': 9,
                'query': 'ubuntu',
                'progress': {
                  'state': 'finished',
                  'type': 'global',
                  'kad_active': false,
                  'percent': 100,
                },
              },
            );
          }
          return const FakeResponse(statusCode: 404, body: {});
        });

        final container = createContainer(overrides: _overridesOver(transport));
        final sub = container.listen(searchControllerProvider, (_, _) {});
        addTearDown(sub.close);

        await container
            .read(searchControllerProvider.notifier)
            .submitSearch('ubuntu');
        final state = container.read(searchControllerProvider);
        final session = (state as SearchShowing).session;

        expect(session.filteredFakeCount, 2);
        expect(session.results.length, 2);
        expect(session.results.first.name, 'ubuntu-24.04-desktop-amd64.iso');
        expect(session.results.last.name, 'ubuntu-24.04-netboot.tar.gz');
      },
    );

    test(
      'supports file type filters, ed2k links and bandwidth limits in the preferences',
      () async {
        final transport = FakeTransport((options) {
          if (options.path == '/api/v1/search' && options.method == 'POST') {
            return const FakeResponse(
              statusCode: 202,
              body: {
                'search_id': 15,
                'query': 'bunny',
                'type': 'global',
                'state': 'running',
              },
            );
          }
          if (options.path == '/api/v1/downloads' && options.method == 'POST') {
            return const FakeResponse(
              statusCode: 202,
              body: {
                'results': [
                  {'id': _link, 'ok': true},
                ],
              },
            );
          }
          if (options.path == '/api/v1/preferences') {
            final isPatch = options.method == 'PATCH';
            return FakeResponse(
              body: preferencesPayload(
                maxDownloadKibibytesPerSecond: isPatch ? 512 : 0,
                maxUploadKibibytesPerSecond: isPatch ? 128 : 0,
              ),
            );
          }
          return const FakeResponse(statusCode: 404, body: {});
        });

        final container = createContainer(overrides: _overridesOver(transport));
        // The screen keeps it alive; here the test does.
        final statusSub = container.listen(engineStatusProvider, (_, _) {});
        addTearDown(statusSub.close);
        final sub = container.listen(
          enginePreferencesControllerProvider,
          (_, _) {},
        );
        addTearDown(sub.close);

        final repo = container.read(amuleRepositoryProvider);
        final searchId = await repo.startSearch(
          query: 'bunny',
          fileType: SearchFileType.video,
        );
        expect(searchId, 15);

        await repo.startDownloadFromLinks([_link]);

        // On the bytes sent, not inside the fake transport (fake_transport.dart).

        expect(transport.requestBodies, [
          containsPair('file_type', 'video'),
          {
            'links': [_link],
          },
        ]);

        final initialPrefs = await container.read(
          enginePreferencesControllerProvider.future,
        );
        expect(initialPrefs.maxDownloadKibps, 0);
        expect(initialPrefs.obfuscationEnabled, isTrue);

        await container
            .read(enginePreferencesControllerProvider.notifier)
            .selectSpeedProfile(SpeedProfilePreset.night);
        final updatedPrefs = container
            .read(enginePreferencesControllerProvider)
            .value!;
        expect(updatedPrefs.maxDownloadKibps, 512);
        expect(updatedPrefs.maxUploadKibps, 128);
        expect(updatedPrefs.minFreeSpaceMib, 1);
      },
    );
  });
}
