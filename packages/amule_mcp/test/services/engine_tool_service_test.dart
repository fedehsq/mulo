import 'dart:async';

import 'package:amule_api/amule_api.dart';
import 'package:amule_api/testing.dart';
import 'package:amule_mcp/src/services/engine_tool_service.dart';
import 'package:amule_mcp/src/services/mcp_tool_exception.dart';
import 'package:fake_async/fake_async.dart';
import 'package:test/test.dart';

import '../support/tool_harness.dart';

const _hash = '0123456789abcdef0123456789abcdef';

/// Runs [future] while advancing the fake clock, and returns its outcome.
T _settle<T>(FakeAsync async, Future<T> future) {
  Object? failure;
  T? value;
  var done = false;
  future.then(
    (result) {
      value = result;
      done = true;
    },
    onError: (Object error) {
      failure = error;
      done = true;
    },
  );
  for (var i = 0; i < 120 && !done; i++) {
    async.elapse(const Duration(seconds: 1));
  }
  expect(done, isTrue, reason: 'the future did not complete');
  if (failure != null) throw failure!;
  return value as T;
}

Matcher _code(McpErrorCode code) =>
    isA<McpToolException>().having((error) => error.code, 'code', code);

void main() {
  late ToolHarness harness;

  setUp(() => harness = ToolHarness());
  tearDown(() => harness.dispose());

  group('search', () {
    test(
      'searches with the scope the engine supports, and returns the results',
      () {
        fakeAsync((async) {
          harness.repository.searchResults = [aSearchResult()];

          final state = _settle(
            async,
            harness.tools.search(
              query: ' ubuntu ',
              fileType: SearchFileType.discImage,
              wait: const Duration(seconds: 20),
            ),
          );

          expect(harness.repository.startedSearches, ['ubuntu']);
          expect(
            harness.repository.searchReadTypes.first,
            SearchFileType.discImage,
          );
          final showing = state as SearchShowing;
          expect(showing.phase, SearchPhase.finished);
          expect(showing.session.results.single.hash, _hash);
          expect(harness.readyChecks, 1);
        });
      },
    );

    test('suspicious results do not reach the agent', () {
      fakeAsync((async) {
        harness.repository.searchResults = [
          aSearchResult(),
          aSearchResult(
            hash: 'ffffffffffffffffffffffffffffffff',
            name: 'ubuntu.mp4.exe',
          ),
        ];

        final state =
            _settle(
                  async,
                  harness.tools.search(
                    query: 'ubuntu',
                    fileType: SearchFileType.any,
                    wait: const Duration(seconds: 20),
                  ),
                )
                as SearchShowing;

        expect(state.session.results.map((r) => r.hash), [_hash]);
        expect(state.session.filteredFakeCount, 1);
      });
    });

    test('a link is not searched, and a failed search is an error', () {
      fakeAsync((async) {
        expect(
          () => _settle(
            async,
            harness.tools.search(
              query: 'ed2k://|file|x|1|$_hash|/',
              fileType: SearchFileType.any,
              wait: Duration.zero,
            ),
          ),
          throwsA(_code(McpErrorCode.invalidArgument)),
        );

        harness.repository.searchStartFailure = const EngineRejectedException(
          'no',
          code: 'amuled_rejected',
        );
        expect(
          () => _settle(
            async,
            harness.tools.search(
              query: 'ubuntu',
              fileType: SearchFileType.any,
              wait: Duration.zero,
            ),
          ),
          throwsA(isA<EngineRejectedException>()),
        );
      });
    });

    test('downloads only a result of the current search', () {
      fakeAsync((async) {
        expect(
          () => _settle(async, harness.tools.downloadSearchResult(_hash)),
          throwsA(_code(McpErrorCode.notFound)),
        );

        harness.repository.searchResults = [aSearchResult()];
        _settle(
          async,
          harness.tools.search(
            query: 'ubuntu',
            fileType: SearchFileType.any,
            wait: Duration.zero,
          ),
        );
        final started = _settle(
          async,
          harness.tools.downloadSearchResult(_hash.toUpperCase()),
        );

        expect(started.item.hash, _hash);
        expect(started.outcome, DownloadStartOutcome.started);
        expect(harness.repository.commands, contains('search:$_hash'));
      });
    });

    // It answered "started" for a file already queued too, and requested it
    // again.
    test('a file already among the downloads is not added again', () {
      fakeAsync((async) {
        harness.repository.searchResults = [aSearchResult()];
        _settle(
          async,
          harness.tools.search(
            query: 'ubuntu',
            fileType: SearchFileType.any,
            wait: Duration.zero,
          ),
        );

        harness.repository.downloadsAnswer = [aDownload(hash: _hash)];
        final downloading = _settle(
          async,
          harness.tools.downloadSearchResult(_hash),
        );
        harness.repository.downloadsAnswer = [
          aDownload(hash: _hash, status: DownloadStatus.completed),
        ];
        final downloaded = _settle(
          async,
          harness.tools.downloadSearchResult(_hash),
        );

        expect(downloading.outcome, DownloadStartOutcome.alreadyDownloading);
        expect(downloaded.outcome, DownloadStartOutcome.alreadyDownloaded);
        expect(harness.repository.commands, isNot(contains('search:$_hash')));
      });
    });

    test(
      'a file requested moments ago, not listed yet, is not requested again',
      () {
        fakeAsync((async) {
          harness.repository.searchResults = [aSearchResult()];
          _settle(
            async,
            harness.tools.search(
              query: 'ubuntu',
              fileType: SearchFileType.any,
              wait: Duration.zero,
            ),
          );

          // The engine accepts but the list does not show it: it stays
          // "requested".
          final first = _settle(
            async,
            harness.tools.downloadSearchResult(_hash),
          );
          final second = _settle(
            async,
            harness.tools.downloadSearchResult(_hash.toUpperCase()),
          );

          expect(first.outcome, DownloadStartOutcome.started);
          expect(harness.sync.requestedDownloads.value, {_hash});
          expect(second.outcome, DownloadStartOutcome.alreadyDownloading);
          expect(
            harness.repository.commands.where((c) => c == 'search:$_hash'),
            hasLength(1),
          );
        });
      },
    );

    test('a file that does not fit does not bother the engine', () {
      fakeAsync((async) {
        harness.repository
          ..searchResults = [aSearchResult(sizeBytes: 4800000000)]
          ..statusAnswer = anEngineStatus(tempFreeBytes: 1000);
        _settle(
          async,
          harness.tools.search(
            query: 'ubuntu',
            fileType: SearchFileType.any,
            wait: Duration.zero,
          ),
        );

        expect(
          () => _settle(async, harness.tools.downloadSearchResult(_hash)),
          throwsA(isA<InsufficientSpaceException>()),
        );
        expect(harness.repository.commands, isNot(contains('search:$_hash')));
      });
    });
  });

  group('download', () {
    test('a hash that is not a hash does not reach the engine', () {
      fakeAsync((async) {
        expect(
          () => _settle(async, harness.tools.pauseDownload('../etc')),
          throwsA(_code(McpErrorCode.invalidArgument)),
        );
        expect(harness.repository.downloadsReads, 0);
      });
    });

    test('pauses only what can be paused', () {
      fakeAsync((async) {
        harness.repository.downloadsAnswer = [
          aDownload(hash: _hash),
          aDownload(
            hash: 'ffffffffffffffffffffffffffffffff',
            status: DownloadStatus.completing,
          ),
        ];

        _settle(async, harness.tools.pauseDownload(_hash));
        expect(harness.repository.commands, ['pause:$_hash']);

        expect(
          () => _settle(
            async,
            harness.tools.pauseDownload('ffffffffffffffffffffffffffffffff'),
          ),
          throwsA(_code(McpErrorCode.notAllowed)),
        );
      });
    });

    test('a finished, shared file is not removed from here', () {
      fakeAsync((async) {
        harness.repository.sharedAnswer = [
          aDownload(hash: _hash, status: DownloadStatus.completed),
        ];

        expect(
          () => _settle(async, harness.tools.removeDownload(_hash)),
          throwsA(isA<ExportNotConfirmedException>()),
        );
        expect(harness.repository.commands, isEmpty);
      });
    });

    test('a download in progress is cancelled', () {
      fakeAsync((async) {
        harness.repository.downloadsAnswer = [aDownload(hash: _hash)];

        final removed = _settle(async, harness.tools.removeDownload(_hash));

        // The pause first: cancelled while receiving, amuled 3.2.0 crashes.
        expect(harness.repository.commands, ['pause:$_hash', 'cancel:$_hash']);
        expect(removed.outcome, RemovalOutcome.cancelled);
      });
    });

    test(
      'a finished one the engine does not share is removed from the list',
      () {
        fakeAsync((async) {
          harness.repository.downloadsAnswer = [
            aDownload(hash: _hash, status: DownloadStatus.completed),
          ];

          final removed = _settle(async, harness.tools.removeDownload(_hash));

          expect(harness.repository.commands, ['clear:$_hash']);
          expect(removed.outcome, RemovalOutcome.clearedFromList);
        });
      },
    );

    test('the filter separates in progress and finished', () {
      fakeAsync((async) {
        harness.repository.downloadsAnswer = [
          aDownload(hash: _hash),
          aDownload(
            hash: 'ffffffffffffffffffffffffffffffff',
            status: DownloadStatus.completed,
          ),
        ];

        final active = _settle(
          async,
          harness.tools.listDownloads(DownloadsFilter.active),
        );
        final completed = _settle(
          async,
          harness.tools.listDownloads(DownloadsFilter.completed),
        );

        expect(active.map((item) => item.hash), [_hash]);
        expect(completed.single.isCompleted, isTrue);
      });
    });

    test('only ed2k and magnet links', () {
      fakeAsync((async) {
        expect(
          () => _settle(
            async,
            harness.tools.addDownloadLink('https://example.test/x'),
          ),
          throwsA(_code(McpErrorCode.invalidArgument)),
        );
        expect(harness.repository.commands, isEmpty);
      });
    });
  });

  group('arguments', () {
    test('a bad argument is refused before the engine is waited for', () {
      fakeAsync((async) {
        // Waiting would open the app and wait up to 90 s for nothing.
        final calls = <Future<Object?> Function()>[
          () => harness.tools.search(
            query: '   ',
            fileType: SearchFileType.any,
            wait: Duration.zero,
          ),
          () => harness.tools.addDownloadLink('https://example.test/x'),
          () => harness.tools.downloadSearchResult('nope'),
          () => harness.tools.pauseDownload('nope'),
          () => harness.tools.resumeDownload('nope'),
          () => harness.tools.removeDownload('nope'),
        ];
        for (final call in calls) {
          expect(
            () => _settle(async, call()),
            throwsA(_code(McpErrorCode.invalidArgument)),
          );
        }
        expect(harness.readyChecks, 0);
      });
    });
  });

  group('concurrent calls', () {
    test('three status reads at once all answer', () {
      fakeAsync((async) {
        final statuses = _settle(
          async,
          Future.wait([
            for (var i = 0; i < 3; i++) harness.tools.engineStatus(),
          ]),
        );

        expect(statuses, hasLength(3));
        expect(statuses.every((status) => status.ecConnected), isTrue);
      });
    });

    test('an error does not stop the queue', () {
      fakeAsync((async) {
        final failing = harness.tools
            .pauseDownload('nope')
            .then<Object?>((_) => null, onError: (Object error) => error);
        final status = harness.tools.engineStatus();

        expect(_settle(async, failing), _code(McpErrorCode.invalidArgument));
        expect(_settle(async, status).ecConnected, isTrue);
      });
    });
  });

  group('preferences', () {
    test('the profile writes the profile\'s limits', () {
      fakeAsync((async) {
        harness.repository.preferencesAnswer = anEnginePreferences();

        final result = _settle(
          async,
          harness.tools.setSpeedProfile(SpeedProfilePreset.balanced),
        );

        expect(harness.repository.bandwidthWrites, [(2048, 256)]);
        expect(result.changed, isTrue);
      });
    });

    test('the same profile as before is not a change', () {
      fakeAsync((async) {
        harness.repository.preferencesAnswer = anEnginePreferences(
          maxDownloadKibps: 2048,
          maxUploadKibps: 256,
        );

        final result = _settle(
          async,
          harness.tools.setSpeedProfile(SpeedProfilePreset.balanced),
        );

        expect(result.changed, isFalse);
      });
    });

    test('the low-disk-space stop says whether it changed', () {
      fakeAsync((async) {
        harness.repository.preferencesAnswer = anEnginePreferences();

        final same = _settle(async, harness.tools.setStopOnLowDiskSpace(true));
        final changed = _settle(
          async,
          harness.tools.setStopOnLowDiskSpace(false),
        );

        expect(same.changed, isFalse);
        expect(changed.changed, isTrue);
        expect(changed.preferences.stopsOnLowDiskSpace, isFalse);
      });
    });
  });

  group('password', () {
    test('rejected: reads it again once and retries', () {
      fakeAsync((async) {
        harness.repository.statusAnswer = const UnauthorizedException('401');
        harness.onRenew = () =>
            harness.repository.statusAnswer = anEngineStatus();

        final status = _settle(async, harness.tools.engineStatus());

        expect(status.ecConnected, isTrue);
        expect(harness.renewals, 1);
      });
    });

    test('rejected after reading it again too: stops asking for the login', () {
      fakeAsync((async) {
        harness.repository.statusAnswer = const UnauthorizedException('401');

        expect(
          () => _settle(async, harness.tools.engineStatus()),
          throwsA(_code(McpErrorCode.passwordMismatch)),
        );
        final reads = harness.repository.statusReads;
        expect(
          () => _settle(async, harness.tools.engineStatus()),
          throwsA(_code(McpErrorCode.passwordMismatch)),
        );

        expect(harness.renewals, 1);
        expect(harness.repository.statusReads, reads);
        expect(harness.readyChecks, 1);
      });
    });

    test('concurrent calls with the wrong password: two logins, not six', () {
      fakeAsync((async) {
        harness.repository.statusAnswer = const UnauthorizedException('401');

        final calls = [
          for (var i = 0; i < 3; i++)
            harness.tools.engineStatus().then<Object>(
              (status) => status,
              onError: (Object error) => error,
            ),
        ];
        final outcomes = _settle(async, Future.wait(calls));

        expect(outcomes, everyElement(_code(McpErrorCode.passwordMismatch)));
        // Each status read makes a login: the first and the one after the
        // password is read again, then nothing more.
        expect(harness.repository.statusReads, 2);
        expect(harness.renewals, 1);
      });
    });

    test('an engine that is not ready reads nothing', () {
      fakeAsync((async) {
        harness.readinessFailure = const McpToolException(
          McpErrorCode.engineUnavailable,
          'down',
        );

        expect(
          () =>
              _settle(async, harness.tools.listDownloads(DownloadsFilter.all)),
          throwsA(_code(McpErrorCode.engineUnavailable)),
        );
        expect(harness.repository.downloadsReads, 0);
      });
    });
  });
}
