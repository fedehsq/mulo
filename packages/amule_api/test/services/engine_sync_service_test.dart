import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:amule_api/src/exceptions/amule_exception.dart';
import 'package:amule_api/src/models/download_item.dart';
import 'package:amule_api/src/models/engine_event.dart';
import 'package:amule_api/src/models/engine_status.dart';
import 'package:amule_api/src/models/export_check.dart';
import 'package:amule_api/src/models/reconnect_outcome.dart';
import 'package:amule_api/src/models/search_downloads_outcome.dart';
import 'package:amule_api/src/models/shared_file_target.dart';
import 'package:amule_api/src/models/synced_value.dart';
import 'package:amule_api/src/services/engine_sync_service.dart';
import 'package:amule_api/testing.dart';
import 'package:test/test.dart';

const _opened = EngineEventFrame(event: EngineStreamOpenedEvent());

void main() {
  late FakeEngineRepository repository;
  late DateTime clock;

  setUp(() {
    repository = FakeEngineRepository();
    clock = DateTime(2026);
  });

  /// Starts the service inside fake time and disposes it at the end: the clock
  /// and the timers move only when the test says so.
  void withService(
    void Function(FakeAsync, EngineSyncService) body, {
    int diskCopiesPerDownload = 1,
    bool autoHeal = true,
    Duration safety = safetyPollInterval,
    Duration fast = fastPollInterval,
    Duration grace = startupGrace,
  }) {
    fakeAsync((async) {
      final service = EngineSyncService(
        repository: repository,
        now: () => clock.add(async.elapsed),
        diskCopiesPerDownload: diskCopiesPerDownload,
        autoHeal: autoHeal,
        safetyPollInterval: safety,
        fastPollInterval: fast,
        startupGrace: grace,
      )..start();
      async.flushMicrotasks();
      body(async, service);
      unawaited(service.dispose());
      async.flushMicrotasks();
    });
  }

  group('stream reconnection', () {
    test('a closed stream reopens, and the wait grows up to the cap', () {
      withService((async, service) {
        expect(repository.streams, hasLength(1));

        final waits = <int>[];
        for (var attempt = 0; attempt < 7; attempt++) {
          final opened = repository.streams.length;
          unawaited(repository.streams.last.close());
          async.flushMicrotasks();
          var seconds = 0;
          // Capped: if the stream does not reopen the test must fail, not
          // spin forever.
          while (repository.streams.length == opened && seconds < 60) {
            async.elapse(const Duration(seconds: 1));
            seconds += 1;
          }
          waits.add(seconds);
        }

        expect(waits, [1, 2, 4, 8, 16, 30, 30]);
      });
    });

    test('a stream error also leads to reopening it', () {
      withService((async, service) {
        repository.streams.last.addError(const NetworkException('down'));
        async.elapse(const Duration(seconds: 1));

        expect(repository.streams, hasLength(2));
      });
    });

    test('a successful connection resets the wait', () {
      withService((async, service) {
        for (var attempt = 0; attempt < 3; attempt++) {
          unawaited(repository.streams.last.close());
          async.elapse(const Duration(seconds: 30));
        }
        repository.streams.last.add(_opened);
        // Only after it has stayed up: see the test below.
        async.elapse(const Duration(seconds: 10));
        final opened = repository.streams.length;

        unawaited(repository.streams.last.close());
        async.elapse(const Duration(seconds: 1));

        expect(repository.streams.length, opened + 1);
      });
    });

    test('a connection that drops at once does not reset the wait', () {
      // A daemon that accepted and closed again was hammered every second.
      withService((async, service) {
        for (var attempt = 0; attempt < 3; attempt++) {
          unawaited(repository.streams.last.close());
          async.elapse(const Duration(seconds: 30));
        }
        repository.streams.last.add(_opened);
        async.elapse(const Duration(seconds: 5));
        final opened = repository.streams.length;

        unawaited(repository.streams.last.close());
        async.elapse(const Duration(seconds: 1));

        expect(repository.streams.length, opened);
      });
    });

    test('on reopening it sends back the last id received', () {
      withService((async, service) {
        repository.streams.last.add(const EngineEventFrame(id: '41'));
        // An event the UI does not care about still advances the id.
        repository.streams.last.add(const EngineEventFrame(id: '42'));
        async.flushMicrotasks();
        unawaited(repository.streams.last.close());
        async.elapse(const Duration(seconds: 1));

        expect(repository.lastEventIds, [null, '42']);
      });
    });

    test('on app resume it does not wait for the backoff', () {
      withService((async, service) {
        for (var attempt = 0; attempt < 5; attempt++) {
          unawaited(repository.streams.last.close());
          async.elapse(const Duration(seconds: 30));
        }
        unawaited(repository.streams.last.close());
        async.flushMicrotasks();
        final opened = repository.streams.length;

        service.onAppResumed();
        async.flushMicrotasks();

        expect(repository.streams.length, opened + 1);
      });
    });

    test('on app resume it re-reads everything, even with the stream open', () {
      withService((async, service) {
        final opened = repository.streams.length;
        final reads = repository.downloadsReads;

        service.onAppResumed();
        async.flushMicrotasks();

        expect(repository.streams.length, opened);
        expect(repository.downloadsReads, reads + 1);
      });
    });

    test('every app resume counts, but not the start nor the stream', () {
      // The preferences do not come from the stream: whoever shows them
      // re-reads them on this signal, and counting the stream opening too
      // would have read them twice at start and at every resume.
      withService((async, service) {
        repository.streams.last.add(_opened);
        async.flushMicrotasks();
        expect(service.resumes.value, 0);

        service.onAppPaused();
        service.onAppResumed();
        async.flushMicrotasks();
        repository.streams.last.add(_opened);
        async.flushMicrotasks();

        expect(service.resumes.value, 1);
      });
    });

    test('with the engine held a resume does not count', () {
      withService((async, service) {
        service.setHeld(true);
        service.onAppResumed();
        async.flushMicrotasks();

        expect(service.resumes.value, 0);
      });
    });
  });

  group('safety poll', () {
    test('the decision: fast unless the stream is up and the status known', () {
      expect(
        pollDelay(streamOpen: true, statusKnown: true),
        safetyPollInterval,
      );
      expect(pollDelay(streamOpen: false, statusKnown: true), fastPollInterval);
      expect(pollDelay(streamOpen: true, statusKnown: false), fastPollInterval);
    });

    test('with the stream up it re-reads rarely, but it re-reads', () {
      withService((async, service) {
        repository.streams.last.add(_opened);
        async.flushMicrotasks();
        final reads = repository.statusReads;

        async.elapse(safetyPollInterval - const Duration(seconds: 1));
        expect(repository.statusReads, reads);

        async.elapse(const Duration(seconds: 1));
        expect(repository.statusReads, reads + 1);
      });
    });

    test('both paces can be chosen', () {
      const safety = Duration(minutes: 2);
      const fast = Duration(seconds: 10);
      withService(
        (async, service) {
          repository.streams.last.add(_opened);
          async.flushMicrotasks();
          var reads = repository.statusReads;

          async.elapse(safety - const Duration(seconds: 1));
          expect(repository.statusReads, reads);
          async.elapse(const Duration(seconds: 1));
          expect(repository.statusReads, reads + 1);

          unawaited(repository.streams.last.close());
          async.flushMicrotasks();
          reads = repository.statusReads;
          async.elapse(fast - const Duration(seconds: 1));
          expect(repository.statusReads, reads);
          async.elapse(const Duration(seconds: 1));
          expect(repository.statusReads, reads + 1);
        },
        safety: safety,
        fast: fast,
      );
    });

    test('a failure on a re-read shortens the wait at once', () {
      // With the stream open the timer slept for 30 seconds: with the engine
      // just gone, the screen lagged behind for all that time.
      withService((async, service) {
        repository.streams.last.add(_opened);
        async.flushMicrotasks();
        repository.statusAnswer = const NetworkException('down');

        service.onAppResumed();
        async.flushMicrotasks();
        final reads = repository.statusReads;

        async.elapse(fastPollInterval);

        expect(repository.statusReads, greaterThan(reads));
      });
    });

    test('with the stream down the status keeps updating on its own', () {
      withService((async, service) {
        unawaited(repository.streams.last.close());
        async.flushMicrotasks();
        repository.statusAnswer = anEngineStatus(highId: false);

        async.elapse(fastPollInterval);

        expect(service.status.value.valueOrNull?.ed2k.highId, isFalse);
      });
    });
  });

  group('events', () {
    test('a status_changed replaces the status', () {
      withService((async, service) {
        repository.streams.last.add(
          EngineEventFrame(
            event: EngineStatusChangedEvent(anEngineStatus(highId: false)),
          ),
        );
        async.flushMicrotasks();

        expect(service.status.value.valueOrNull?.ed2k.highId, isFalse);
      });
    });

    test('two consecutive download events both lead to a read', () {
      // The bug: the events were `const`, Riverpod filters equal states and
      // the second event reached nobody.
      withService((async, service) {
        final reads = repository.downloadsReads;
        const updated = EngineEventFrame(event: EngineDownloadsUpdatedEvent());

        repository.streams.last.add(updated);
        async.elapse(const Duration(seconds: 1));
        expect(repository.downloadsReads, reads + 1);

        repository.streams.last.add(updated);
        async.elapse(const Duration(seconds: 1));
        expect(repository.downloadsReads, reads + 2);
      });
    });

    test('a burst of download events is worth a single read', () {
      withService((async, service) {
        final reads = repository.downloadsReads;
        const updated = EngineEventFrame(event: EngineDownloadsUpdatedEvent());

        for (var i = 0; i < 10; i++) {
          repository.streams.last.add(updated);
        }
        async.elapse(const Duration(seconds: 1));

        expect(repository.downloadsReads, reads + 1);
      });
    });

    test('a resync re-reads everything', () {
      withService((async, service) {
        final statusReads = repository.statusReads;
        final downloadsReads = repository.downloadsReads;

        repository.streams.last.add(
          const EngineEventFrame(event: EngineResyncEvent()),
        );
        async.flushMicrotasks();

        expect(repository.statusReads, statusReads + 1);
        expect(repository.downloadsReads, downloadsReads + 1);
      });
    });

    test('a stale status read does not overwrite the new one', () {
      final slow = _SlowStatusRepository();
      fakeAsync((async) {
        final service = EngineSyncService(repository: slow);
        unawaited(service.refreshStatus());
        unawaited(service.refreshStatus());

        slow.answers.last.complete(anEngineStatus());
        async.flushMicrotasks();
        slow.answers.first.complete(anEngineStatus(highId: false));
        async.flushMicrotasks();

        expect(service.status.value.valueOrNull?.ed2k.highId, isTrue);
        unawaited(service.dispose());
        async.flushMicrotasks();
      });
    });

    test('a stale error does not overwrite a new status', () {
      final slow = _SlowStatusRepository();
      fakeAsync((async) {
        final service = EngineSyncService(repository: slow);
        unawaited(service.refreshStatus());
        unawaited(service.refreshStatus());

        slow.answers.last.complete(anEngineStatus());
        async.flushMicrotasks();
        slow.answers.first.completeError(const NetworkException('down'));
        async.flushMicrotasks();

        expect(service.status.value, isA<SyncedData<EngineStatus>>());
        unawaited(service.dispose());
        async.flushMicrotasks();
      });
    });

    group('towards the search', () {
      void withSearchEvents(void Function(FakeAsync, List<EngineEvent>) body) {
        fakeAsync((async) {
          final events = <EngineEvent>[];
          final service = EngineSyncService(
            repository: repository,
            now: () => clock.add(async.elapsed),
            onSearchEvent: events.add,
          )..start();
          async.flushMicrotasks();
          body(async, events);
          unawaited(service.dispose());
          async.flushMicrotasks();
        });
      }

      test('search events pass through, even two equal ones in a row', () {
        withSearchEvents((async, events) {
          const updated = EngineEventFrame(
            event: EngineSearchUpdatedEvent(searchId: 12),
          );
          repository.streams.last
            ..add(updated)
            ..add(updated)
            ..add(
              const EngineEventFrame(
                event: EngineSearchClosedEvent(searchId: 12),
              ),
            );
          async.flushMicrotasks();

          expect(events, [
            isA<EngineSearchUpdatedEvent>(),
            isA<EngineSearchUpdatedEvent>(),
            isA<EngineSearchClosedEvent>(),
          ]);
        });
      });

      test('a resync and a reopening tell it to re-read', () {
        withSearchEvents((async, events) {
          repository.streams.last
            ..add(_opened)
            ..add(const EngineEventFrame(event: EngineResyncEvent()));
          async.flushMicrotasks();

          expect(events, [isA<EngineResyncEvent>(), isA<EngineResyncEvent>()]);
        });
      });
    });
  });

  group('engine not responding', () {
    test('right after start, an error still means "starting"', () {
      repository.statusAnswer = const NetworkException('down');
      repository.downloadsAnswer = const NetworkException('down');

      withService((async, service) {
        expect(service.status.value, isA<SyncedLoading<EngineStatus>>());
        expect(
          service.downloads.value,
          isA<SyncedLoading<List<DownloadItem>>>(),
        );

        async.elapse(startupGrace);

        expect(service.status.value, isA<SyncedFailure<EngineStatus>>());
        expect(
          service.downloads.value,
          isA<SyncedFailure<List<DownloadItem>>>(),
        );
      });
    });

    test('the startup wait can be chosen', () {
      repository.statusAnswer = const NetworkException('down');
      repository.downloadsAnswer = const NetworkException('down');
      const grace = Duration(minutes: 2);

      withService((async, service) {
        async.elapse(startupGrace);
        expect(service.status.value, isA<SyncedLoading<EngineStatus>>());

        async.elapse(grace - startupGrace);
        expect(service.status.value, isA<SyncedFailure<EngineStatus>>());
      }, grace: grace);
    });

    test('after an answer, an error does not keep the last good status', () {
      withService((async, service) {
        expect(service.status.value, isA<SyncedData<EngineStatus>>());

        repository.statusAnswer = const NetworkException('down');
        unawaited(service.refreshStatus());
        async.flushMicrotasks();

        expect(service.status.value, isA<SyncedFailure<EngineStatus>>());
        expect(service.status.value.valueOrNull, isNull);
      });
    });

    test('when it comes back, the downloads list re-reads on its own', () {
      repository.statusAnswer = const NetworkException('down');
      repository.downloadsAnswer = const NetworkException('down');

      withService((async, service) {
        async.elapse(startupGrace);
        expect(
          service.downloads.value,
          isA<SyncedFailure<List<DownloadItem>>>(),
        );

        repository.statusAnswer = anEngineStatus();
        repository.downloadsAnswer = [aDownload()];
        async.elapse(fastPollInterval);

        expect(service.status.value, isA<SyncedData<EngineStatus>>());
        expect(service.downloads.value.valueOrNull, hasLength(1));
      });
    });
  });

  group('automatic reconnection', () {
    test('the decision looks only at the networks that are down', () {
      expect(networksToConnect(anEngineStatus()), isNull);
      expect(
        networksToConnect(
          anEngineStatus(ed2kState: Ed2kConnectionState.connecting),
        ),
        isNull,
      );
      expect(
        networksToConnect(
          anEngineStatus(ed2kState: Ed2kConnectionState.disconnected),
        ),
        NetworkSelection.ed2k,
      );
      // With Kad off the daemon says `disabled`, not `disconnected`.
      expect(
        networksToConnect(
          anEngineStatus(kadState: KadConnectionState.disabled),
        ),
        NetworkSelection.kad,
      );
      expect(
        networksToConnect(
          anEngineStatus(
            ed2kState: Ed2kConnectionState.disconnected,
            kadState: KadConnectionState.disabled,
          ),
        ),
        NetworkSelection.both,
      );
    });

    test('it does not touch a network already connected', () {
      repository.statusAnswer = anEngineStatus(
        kadState: KadConnectionState.disabled,
      );

      withService((async, service) {
        expect(repository.connectCalls, [NetworkSelection.kad]);
      });
    });

    test('with everything connected it asks for nothing', () {
      withService((async, service) {
        async.elapse(const Duration(minutes: 2));

        expect(repository.connectCalls, isEmpty);
      });
    });

    test('it does not insist at every read', () {
      repository.statusAnswer = anEngineStatus(
        kadState: KadConnectionState.disabled,
      );

      withService((async, service) {
        async.elapse(autoHealInterval - const Duration(seconds: 1));
        expect(repository.connectCalls, hasLength(1));

        async.elapse(const Duration(seconds: 3));
        expect(repository.connectCalls, hasLength(2));
      });
    });

    test('turned off, a network that is down stays down', () {
      // For a package user that decides on its own when to reconnect.
      repository.statusAnswer = anEngineStatus(
        ed2kState: Ed2kConnectionState.disconnected,
        kadState: KadConnectionState.disabled,
      );

      withService((async, service) {
        async.elapse(autoHealInterval + fastPollInterval);

        expect(repository.connectCalls, isEmpty);
      }, autoHeal: false);
    });

    test('turned off, the manual reconnection remains', () {
      repository.statusAnswer = anEngineStatus(
        kadState: KadConnectionState.disabled,
      );

      withService((async, service) {
        unawaited(service.reconnectNetworks());
        async.flushMicrotasks();

        expect(repository.connectCalls, [NetworkSelection.kad]);
      }, autoHeal: false);
    });

    test('without the daemon connected it asks for nothing', () {
      repository.statusAnswer = anEngineStatus(
        ecConnected: false,
        ed2kState: Ed2kConnectionState.disconnected,
        kadState: KadConnectionState.disabled,
      );

      withService((async, service) {
        expect(repository.connectCalls, isEmpty);
      });
    });

    test('a failure does not leave the service', () {
      repository.statusAnswer = anEngineStatus(
        kadState: KadConnectionState.disabled,
      );
      repository.commandFailure = const NetworkException('down');

      withService((async, service) {
        expect(repository.connectCalls, [NetworkSelection.kad]);
        // The failure stopped nothing: the status stays good, and the next
        // round tries again on its own.
        expect(service.status.value, isA<SyncedData<EngineStatus>>());

        repository.commandFailure = null;
        async.elapse(autoHealInterval + fastPollInterval);

        expect(repository.connectCalls, [
          NetworkSelection.kad,
          NetworkSelection.kad,
        ]);
      });
    });
  });

  group('manual reconnection', () {
    test('with everything connected it says so, and touches nothing', () {
      withService((async, service) {
        ReconnectOutcome? outcome;
        unawaited(service.reconnectNetworks().then((o) => outcome = o));
        async.flushMicrotasks();

        expect(outcome, ReconnectOutcome.alreadyConnected);
        expect(repository.connectCalls, isEmpty);
      });
    });

    test('with a network connecting it says so, and does not insist', () {
      withService((async, service) {
        repository.statusAnswer = anEngineStatus(
          kadState: KadConnectionState.connecting,
        );

        ReconnectOutcome? outcome;
        unawaited(service.reconnectNetworks().then((o) => outcome = o));
        async.flushMicrotasks();

        expect(outcome, ReconnectOutcome.alreadyConnecting);
        expect(repository.connectCalls, isEmpty);
      });
    });

    test('it asks only for the network that is down', () {
      withService((async, service) {
        repository.statusAnswer = anEngineStatus(
          ed2kState: Ed2kConnectionState.disconnected,
        );
        async.elapse(autoHealInterval);
        repository.connectCalls.clear();

        ReconnectOutcome? outcome;
        unawaited(service.reconnectNetworks().then((o) => outcome = o));
        async.flushMicrotasks();

        expect(outcome, ReconnectOutcome.requested);
        expect(repository.connectCalls, [NetworkSelection.ed2k]);
      });
    });

    test('a failure reaches the caller', () {
      withService((async, service) {
        repository.statusAnswer = const NetworkException('down');
        repository.commandFailure = const NetworkException('down');

        Object? failure;
        unawaited(
          service.reconnectNetworks().catchError((Object e) {
            failure = e;
            return ReconnectOutcome.requested;
          }),
        );
        async.flushMicrotasks();

        expect(failure, isA<NetworkException>());
      });
    });
  });

  group('download just added', () {
    const hash = '0123456789abcdef0123456789abcdef';
    final result = aSearchResult(hash: hash);

    test('it re-reads until it shows up: the daemon takes 1-2 ticks', () {
      withService((async, service) {
        var done = false;
        unawaited(service.startSearchDownload(result).then((_) => done = true));
        async.elapse(const Duration(milliseconds: 1500));
        expect(done, isFalse);

        repository.downloadsAnswer = [aDownload(hash: hash)];
        async.elapse(const Duration(seconds: 1));

        expect(done, isTrue);
        expect(service.downloads.value.valueOrNull, hasLength(1));
        expect(service.requestedDownloads.value, isEmpty);
      });
    });

    test('it does not re-read forever: at the cap it is "requested"', () {
      withService((async, service) {
        var done = false;
        unawaited(service.startSearchDownload(result).then((_) => done = true));
        async.elapse(const Duration(seconds: 7));
        async.flushMicrotasks();

        expect(done, isTrue);
        expect(service.requestedDownloads.value, {hash});
      });
    });

    test('"requested" is not forever: it expires', () {
      withService((async, service) {
        unawaited(service.startSearchDownload(result));
        async.elapse(const Duration(seconds: 7));
        expect(service.requestedDownloads.value, {hash});

        async.elapse(const Duration(minutes: 2));

        expect(service.requestedDownloads.value, isEmpty);
      });
    });

    test('"requested" ends when the file shows up', () {
      withService((async, service) {
        unawaited(service.startSearchDownload(result));
        async.elapse(const Duration(seconds: 7));
        expect(service.requestedDownloads.value, {hash});

        repository.downloadsAnswer = [aDownload(hash: hash)];
        unawaited(service.refreshDownloads());
        async.flushMicrotasks();

        expect(service.requestedDownloads.value, isEmpty);
      });
    });

    test('the engine\'s refusal reaches the caller, without a re-read', () {
      withService((async, service) {
        repository.commandFailure = const UnexpectedException('refused');
        final reads = repository.downloadsReads;

        Object? failure;
        unawaited(
          service.startSearchDownload(result).catchError((Object e) {
            failure = e;
          }),
        );
        async.flushMicrotasks();

        expect(failure, isA<UnexpectedException>());
        expect(repository.downloadsReads, reads);
      });
    });

    test('it takes the hash from a link, uppercase or lowercase', () {
      withService((async, service) {
        repository.downloadsAnswer = [aDownload(hash: hash)];
        final reads = repository.downloadsReads;

        unawaited(
          service.startLinkDownload(
            'ed2k://|file|a.zip|493|0123456789ABCDEF0123456789ABCDEF|/',
          ),
        );
        // Before the next poll read, which is at 3 seconds.
        async.elapse(const Duration(milliseconds: 2500));

        // It finds it at the first read: if the hash were not extracted, or the
        // comparison were case-sensitive, it would make more every second.
        expect(repository.downloadsReads, reads + 1);
      });
    });
  });

  group('space', () {
    test('the decision: the file against the measured space', () {
      expect(missingSpaceFor(sizeBytes: 200, freeBytes: 200), isNull);
      expect(missingSpaceFor(sizeBytes: 201, freeBytes: 200), 201);
      // Without a measure nothing is blocked: `null` does not mean a full disk.
      expect(missingSpaceFor(sizeBytes: 101, freeBytes: null), isNull);
    });

    test('with a copy of the finished file it counts twice', () {
      // The app copies every finished file to Download: for a while it is on
      // the disk twice.
      expect(
        missingSpaceFor(sizeBytes: 100, freeBytes: 200, diskCopies: 2),
        isNull,
      );
      expect(
        missingSpaceFor(sizeBytes: 101, freeBytes: 200, diskCopies: 2),
        202,
      );
    });

    test('a file that does not fit never reaches the engine', () {
      repository.statusAnswer = anEngineStatus(tempFreeBytes: 1000);

      withService((async, service) {
        Object? failure;
        unawaited(
          service.startSearchDownload(aSearchResult(sizeBytes: 600)).catchError(
            (Object e) {
              failure = e;
            },
          ),
        );
        async.flushMicrotasks();

        expect(
          failure,
          isA<InsufficientSpaceException>().having(
            (e) => e.requiredBytes,
            'requiredBytes',
            1200,
          ),
        );
        expect(repository.commands, isEmpty);
      }, diskCopiesPerDownload: 2);
    });

    test('without copies the same file fits', () {
      repository.statusAnswer = anEngineStatus(tempFreeBytes: 1000);

      withService((async, service) {
        unawaited(service.startSearchDownload(aSearchResult(sizeBytes: 600)));
        async.flushMicrotasks();

        expect(repository.commands.single, startsWith('search:'));
        async.elapse(const Duration(seconds: 10));
      });
    });

    test('without a measure of the space it starts anyway', () {
      withService((async, service) {
        unawaited(service.startSearchDownload(aSearchResult(sizeBytes: 600)));
        async.flushMicrotasks();

        expect(repository.commands.single, startsWith('search:'));
        async.elapse(const Duration(seconds: 10));
      });
    });
  });

  group('completed files that survive a restart', () {
    final finished = aDownload(
      hash: 'a' * 32,
      name: 'finished.iso',
      status: DownloadStatus.completed,
    );

    test('the merge deduplicates by hash, and the download wins', () {
      final merged = mergeDownloadsWithShared(
        [aDownload(hash: 'AB' * 16, name: 'in-progress.iso')],
        [finished, aDownload(hash: 'ab' * 16, name: 'copy.iso')],
      );

      expect(merged.map((item) => item.name), [
        'in-progress.iso',
        'finished.iso',
      ]);
    });

    test('the X is there only where clearing from the list would work', () {
      // A completed file stays shared: for the engine it left the downloads
      // list, but at the next read it would come back from `/shared`.
      final staging = aDownload(
        hash: 'b' * 32,
        status: DownloadStatus.completed,
      );

      final known = mergeDownloadsWithShared([staging], [finished]);
      expect(known.first.canClearFromList, isTrue);
      expect(known.last.canClearFromList, isFalse);

      final alsoShared = mergeDownloadsWithShared([staging], [staging]);
      expect(alsoShared.single.canClearFromList, isFalse);

      // Without knowing what is shared nothing is promised.
      final unknown = mergeDownloadsWithShared([staging], null);
      expect(unknown.single.canClearFromList, isFalse);
    });

    test('the service shows the shared files after a restart', () {
      repository.sharedAnswer = [finished];

      withService((async, service) {
        expect(service.downloads.value.valueOrNull?.map((item) => item.name), [
          'finished.iso',
        ]);
      });
    });

    test('a `/shared` failure does not make the completed files vanish', () {
      repository.sharedAnswer = [finished];

      withService((async, service) {
        repository.sharedAnswer = const NetworkException('down');
        unawaited(service.refreshDownloads());
        async.flushMicrotasks();

        expect(service.downloads.value.valueOrNull, hasLength(1));
      });
    });

    test('a `/downloads` failure stays an error', () {
      repository.sharedAnswer = [finished];

      withService((async, service) {
        repository.downloadsAnswer = const NetworkException('down');
        unawaited(service.refreshDownloads());
        async.flushMicrotasks();

        expect(
          service.downloads.value,
          isA<SyncedFailure<List<DownloadItem>>>(),
        );
      });
    });
  });

  group('speed average', () {
    test(
      'the decision: a sample weighs more the longer the time it covers',
      () {
        expect(
          smoothedSpeed(previous: 100, sample: 100, elapsed: Duration.zero),
          100,
        );
        final short = smoothedSpeed(
          previous: 0,
          sample: 100,
          elapsed: const Duration(seconds: 1),
        );
        final long = smoothedSpeed(
          previous: 0,
          sample: 100,
          elapsed: const Duration(minutes: 5),
        );
        expect(short, lessThan(2));
        expect(long, greaterThan(90));
      },
    );

    test('no average before observing long enough', () {
      repository.downloadsAnswer = [aDownload(speedBytesPerSecond: 2048)];

      withService((async, service) {
        void read() {
          unawaited(service.refreshDownloads());
          async.flushMicrotasks();
        }

        async.elapse(const Duration(seconds: 10));
        read();
        expect(
          service
              .downloads
              .value
              .valueOrNull
              ?.single
              .averageSpeedBytesPerSecond,
          isNull,
        );

        async.elapse(const Duration(seconds: 25));
        read();
        expect(
          service
              .downloads
              .value
              .valueOrNull
              ?.single
              .averageSpeedBytesPerSecond,
          closeTo(2048, 1),
        );
      });
    });

    test('a pause starts over', () {
      repository.downloadsAnswer = [aDownload(speedBytesPerSecond: 2048)];

      withService((async, service) {
        async.elapse(const Duration(seconds: 40));
        repository.downloadsAnswer = [aDownload(status: DownloadStatus.paused)];
        unawaited(service.refreshDownloads());
        async.flushMicrotasks();
        repository.downloadsAnswer = [aDownload(speedBytesPerSecond: 4096)];
        unawaited(service.refreshDownloads());
        async.flushMicrotasks();

        expect(
          service
              .downloads
              .value
              .valueOrNull
              ?.single
              .averageSpeedBytesPerSecond,
          isNull,
        );
      });
    });
  });

  group('download actions', () {
    test('pause and resume follow the status', () async {
      final service = EngineSyncService(repository: repository);

      await service.togglePause(aDownload());
      await service.togglePause(aDownload(status: DownloadStatus.paused));
      await service.togglePause(aDownload(status: DownloadStatus.stopped));
      await service.togglePause(
        aDownload(status: DownloadStatus.insufficientDisk),
      );

      expect(repository.commands.map((c) => c.split(':').first), [
        'pause',
        'resume',
        'resume',
        'resume',
      ]);
      await service.dispose();
    });

    // The read in flight started before the command: handing it to whoever
    // just paused showed them the row as it was before.
    test(
      'after a pause the list is the one re-read after the command',
      () async {
        final service = EngineSyncService(repository: repository);
        final gate = repository.downloadsGate = Completer<void>();
        repository.downloadsAnswer = [aDownload()];
        unawaited(service.refreshDownloads());

        final toggled = service.togglePause(aDownload());
        repository.downloadsAnswer = [aDownload(status: DownloadStatus.paused)];
        gate.complete();
        await toggled;

        expect(
          service.downloads.value.valueOrNull!.single.status,
          DownloadStatus.paused,
        );
        await service.dispose();
      },
    );

    test('an error reaches the caller, who must show it', () async {
      final service = EngineSyncService(repository: repository);
      repository.commandFailure = const NetworkException('down');

      await expectLater(
        service.togglePause(aDownload()),
        throwsA(isA<NetworkException>()),
      );
      await expectLater(
        service.removeDownload(aDownload()),
        throwsA(isA<NetworkException>()),
      );
      await service.dispose();
    });

    test('a 404 on the X means it is already gone: not an error', () async {
      final service = EngineSyncService(repository: repository);
      repository.commandFailure = const NotFoundException('already gone');

      await service.removeDownload(
        aDownload(status: DownloadStatus.completed, canClearFromList: true),
      );

      expect(repository.commands.single, startsWith('clear:'));
      expect(repository.downloadsReads, 1);
      await service.dispose();
    });

    // Regression: amuled 3.2.0 cancelled a file that was receiving data by
    // closing the `.part` under its writer thread, and died ("mutex lock
    // failed: Invalid argument", 2026-11-18). The order pause → wait → cancel
    // is the contract.
    test('a running download is paused, the writes are waited for, and '
        'only then is it cancelled', () {
      fakeAsync((async) {
        final service = EngineSyncService(repository: repository);
        var done = false;
        service.removeDownload(aDownload(hash: 'abc')).then((_) => done = true);

        async.flushMicrotasks();
        expect(repository.commands, ['pause:abc']);

        async.elapse(cancelWriteDrainWait - const Duration(milliseconds: 1));
        expect(repository.commands, [
          'pause:abc',
        ], reason: 'no cancel before the wait is over');

        async.elapse(const Duration(milliseconds: 1));
        expect(repository.commands, ['pause:abc', 'cancel:abc']);
        expect(done, isTrue);
        expect(repository.downloadsReads, 1);
        service.dispose();
        async.flushMicrotasks();
      });
    });

    test('a download that cannot receive is cancelled at once, with no '
        'pause nor wait', () {
      for (final status in [
        DownloadStatus.paused,
        DownloadStatus.stopped,
        DownloadStatus.erroneous,
        DownloadStatus.insufficientDisk,
      ]) {
        fakeAsync((async) {
          repository.commands.clear();
          final service = EngineSyncService(repository: repository);
          var done = false;
          service
              .removeDownload(aDownload(hash: 'abc', status: status))
              .then((_) => done = true);

          async.flushMicrotasks();
          expect(repository.commands, ['cancel:abc'], reason: '$status');
          expect(done, isTrue, reason: '$status: no wait');
          service.dispose();
          async.flushMicrotasks();
        });
      }
    });

    test('a 404 on the pause means already gone: no cancel, no '
        'error', () async {
      final service = EngineSyncService(repository: repository);
      repository.commandFailure = const NotFoundException('already gone');

      await service.removeDownload(aDownload(hash: 'abc'));

      expect(repository.commands, ['pause:abc']);
      expect(repository.downloadsReads, 1);
      await service.dispose();
    });
  });

  group('removing a shared completed file', () {
    EngineSyncService serviceChecking(ExportCheck check) => EngineSyncService(
      repository: repository,
      confirmExported: (_, _) async => check,
    );

    final finished = aDownload(status: DownloadStatus.completed);
    SharedFileTarget targetOf({
      String? name,
      String directory = '/in',
      bool incomplete = false,
    }) => SharedFileTarget(
      ecid: 11,
      name: name ?? finished.name,
      directory: directory,
      incomplete: incomplete,
    );

    EngineSyncService serviceWith(String? confirmed) => serviceChecking(
      confirmed == null
          ? const ExportCheck(ExportCheckStatus.unverifiable)
          : ExportCheck(ExportCheckStatus.confirmed, directory: confirmed),
    );

    test(
      'with the copy verified it deletes, with the identity just read',
      () async {
        repository.sharedTargetAnswer = targetOf();
        final service = serviceWith('/in');

        await service.removeDownload(finished);

        expect(repository.commands, [
          'target:${finished.hash}',
          'delete:${finished.hash}',
        ]);
        expect(repository.deletedTarget?.ecid, 11);
        expect(repository.downloadsReads, 1);
        await service.dispose();
      },
    );

    test('a trailing slash on the folder is not another file', () async {
      repository.sharedTargetAnswer = targetOf(directory: '/in/');
      final service = serviceWith('/in');

      await service.removeDownload(finished);

      expect(repository.deletedTarget, isNotNull);
      await service.dispose();
    });

    // On Windows the gateway hands back `C:\…\Incoming` and amuled may write
    // it with a trailing `\` or another casing: comparing only `/` and case
    // refused every removal there as another file.
    test('a Windows folder with a trailing backslash or another casing is '
        'the same folder', () async {
      repository.sharedTargetAnswer = targetOf(
        directory: r'C:\Users\Me\AppData\amule\Incoming\',
      );
      final service = serviceWith(r'c:\users\me\appdata\amule\incoming');

      await service.removeDownload(finished);

      expect(repository.deletedTarget, isNotNull);
      await service.dispose();
    });

    test('without a copy, only if the person agreed to delete the '
        'file', () async {
      repository.sharedTargetAnswer = targetOf();
      final service = serviceChecking(
        const ExportCheck(ExportCheckStatus.noCopy, directory: '/in'),
      );

      await expectLater(
        service.removeDownload(finished),
        throwsA(
          isA<ExportNotConfirmedException>().having(
            (error) => error.reason,
            'reason',
            ExportRefusal.noCopy,
          ),
        ),
      );
      expect(repository.deletedTarget, isNull);

      await service.removeDownload(finished, deletesOnlyCopy: true);

      expect(repository.deletedTarget?.ecid, 11);
      await service.dispose();
    });

    test('agreeing to delete the only file does not override the other '
        'doubts', () {
      for (final status in [
        ExportCheckStatus.copyMissing,
        ExportCheckStatus.contentDiffers,
        ExportCheckStatus.unverifiable,
        null,
      ]) {
        expect(
          exportRefusalOf(status, deletesOnlyCopy: true),
          isNotNull,
          reason: '$status',
        );
      }
      expect(
        exportRefusalOf(ExportCheckStatus.confirmed, deletesOnlyCopy: false),
        isNull,
      );
    });

    for (final (status, reason) in [
      (ExportCheckStatus.copyMissing, ExportRefusal.copyMissing),
      (ExportCheckStatus.contentDiffers, ExportRefusal.differentFile),
      (ExportCheckStatus.unverifiable, ExportRefusal.unverifiable),
    ]) {
      test('$status: it does not delete, and says why', () async {
        final service = serviceChecking(ExportCheck(status));

        await expectLater(
          service.removeDownload(finished),
          throwsA(
            isA<ExportNotConfirmedException>().having(
              (error) => error.reason,
              'reason',
              reason,
            ),
          ),
        );
        expect(repository.deletedTarget, isNull);
        await service.dispose();
      });
    }

    test('without a confirmed copy the engine is not even asked', () async {
      final service = serviceWith(null);

      await expectLater(
        service.removeDownload(finished),
        throwsA(isA<ExportNotConfirmedException>()),
      );
      expect(repository.commands, isEmpty);
      await service.dispose();
    });

    test(
      'where nobody confirms (the desktop) nothing is ever deleted',
      () async {
        final service = EngineSyncService(repository: repository);

        await expectLater(
          service.removeDownload(finished),
          throwsA(isA<ExportNotConfirmedException>()),
        );
        expect(repository.deletedTarget, isNull);
        await service.dispose();
      },
    );

    group('where nobody copies the files', () {
      test('the only file is deleted only if the caller says so', () async {
        repository.sharedTargetAnswer = targetOf(directory: '/anywhere');
        final service = EngineSyncService(repository: repository);

        await expectLater(
          service.removeDownload(finished),
          throwsA(
            isA<ExportNotConfirmedException>().having(
              (error) => error.reason,
              'reason',
              ExportRefusal.unverifiable,
            ),
          ),
        );
        expect(repository.commands, isEmpty);

        await service.removeDownload(finished, deletesOnlyCopy: true);

        // No folder to compare: the file just read is what counts.
        expect(repository.commands, [
          'target:${finished.hash}',
          'delete:${finished.hash}',
        ]);
        await service.dispose();
      });

      for (final (label, target) in [
        ('with another name', targetOf(name: 'other.iso')),
        ('still incomplete', targetOf(incomplete: true)),
      ]) {
        test('a file $label is not deleted', () async {
          repository.sharedTargetAnswer = target;
          final service = EngineSyncService(repository: repository);

          await expectLater(
            service.removeDownload(finished, deletesOnlyCopy: true),
            throwsA(
              isA<ExportNotConfirmedException>().having(
                (error) => error.reason,
                'reason',
                ExportRefusal.differentFile,
              ),
            ),
          );
          expect(repository.deletedTarget, isNull);
          await service.dispose();
        });
      }
    });

    for (final (label, target) in [
      ('in another folder', targetOf(directory: '/elsewhere')),
      (
        'in another Windows folder',
        targetOf(directory: r'C:\Users\Me\Elsewhere'),
      ),
      ('with another name', targetOf(name: 'other.iso')),
      ('still incomplete', targetOf(incomplete: true)),
    ]) {
      test('a file $label is not deleted', () async {
        repository.sharedTargetAnswer = target;
        final service = serviceWith('/in');

        await expectLater(
          service.removeDownload(finished),
          throwsA(isA<ExportNotConfirmedException>()),
        );
        expect(repository.deletedTarget, isNull);
        await service.dispose();
      });
    }

    test('already gone from the engine (404) is not an error', () async {
      repository.sharedTargetAnswer = const NotFoundException('already gone');
      final service = serviceWith('/in');
      await service.refreshDownloads();
      final sharedReads = repository.sharedReads;

      await service.removeDownload(finished);

      // The row came from a stale list: `/shared` is re-read too.
      expect(repository.sharedReads, sharedReads + 1);
      await service.dispose();
    });
  });

  group('sameDirectory', () {
    test('a trailing separator does not count', () {
      expect(sameDirectory('/in/', '/in'), isTrue);
      expect(sameDirectory(r'C:\in\', r'C:\in'), isTrue);
    });

    test('a Windows path ignores case, a POSIX one does not', () {
      expect(sameDirectory(r'C:\In', r'c:\in'), isTrue);
      expect(sameDirectory('/In', '/in'), isFalse);
    });

    test('different folders differ', () {
      expect(sameDirectory(r'C:\in', r'C:\out'), isFalse);
      expect(sameDirectory('/in', '/out'), isFalse);
    });
  });

  group('engine held on purpose', () {
    test('it does not hammer: no reads and no stream, for hours', () {
      withService((async, service) {
        async.elapse(const Duration(seconds: 1));
        service.setHeld(true);
        async.flushMicrotasks();
        final statusReads = repository.statusReads;
        final downloadsReads = repository.downloadsReads;
        final streams = repository.streams.length;

        async.elapse(const Duration(hours: 3));

        expect(repository.statusReads, statusReads);
        expect(repository.downloadsReads, downloadsReads);
        expect(repository.streams.length, streams);
      });
    });

    test(
      'it never says "not responding", not even after the startup grace',
      () {
        withService((async, service) {
          repository.statusAnswer = const NetworkException('down');
          repository.downloadsAnswer = const NetworkException('down');
          service.setHeld(true);
          async.elapse(startupGrace * 4);

          expect(service.status.value, isA<SyncedLoading<EngineStatus>>());
          expect(
            service.downloads.value,
            isNot(isA<SyncedFailure<List<DownloadItem>>>()),
          );
        });
      },
    );

    test(
      'a read started before and returned after does not become an error',
      () {
        withService((async, service) {
          async.elapse(startupGrace * 2);
          repository.statusAnswer = const NetworkException('down');
          unawaited(service.refreshStatus());
          service.setHeld(true);
          async.flushMicrotasks();

          expect(service.status.value, isA<SyncedLoading<EngineStatus>>());
        });
      },
    );

    test('a re-read requested from outside queries nobody', () {
      withService((async, service) {
        service.setHeld(true);
        async.flushMicrotasks();
        final statusReads = repository.statusReads;
        final downloadsReads = repository.downloadsReads;

        unawaited(service.refreshAll());
        async.flushMicrotasks();

        expect(repository.statusReads, statusReads);
        expect(repository.downloadsReads, downloadsReads);
      });
    });

    test(
      'a list read started before and failed after does not become an error',
      () {
        withService((async, service) {
          async.elapse(startupGrace * 2);
          repository.downloadsAnswer = const NetworkException('down');
          unawaited(service.refreshDownloads());
          service.setHeld(true);
          async.flushMicrotasks();

          expect(
            service.downloads.value,
            isNot(isA<SyncedFailure<List<DownloadItem>>>()),
          );
        });
      },
    );

    test('files already read stay in the list: they did not vanish', () {
      withService((async, service) {
        repository.downloadsAnswer = [aDownload()];
        async.elapse(const Duration(seconds: 3));
        async.flushMicrotasks();
        expect(service.downloads.value.valueOrNull, hasLength(1));

        service.setHeld(true);
        async.elapse(const Duration(minutes: 10));

        expect(service.downloads.value.valueOrNull, hasLength(1));
      });
    });

    test('the app coming back to the foreground does not wake it', () {
      withService((async, service) {
        service.setHeld(true);
        async.flushMicrotasks();
        final streams = repository.streams.length;

        service.onAppResumed();
        async.flushMicrotasks();

        expect(repository.streams.length, streams);
      });
    });

    test('on release everything reopens, with a new startup grace', () {
      withService((async, service) {
        service.setHeld(true);
        async.elapse(const Duration(hours: 1));
        final streams = repository.streams.length;
        repository.statusAnswer = const NetworkException('starting');
        repository.downloadsAnswer = const NetworkException('starting');

        service.setHeld(false);
        async.flushMicrotasks();

        expect(repository.streams.length, streams + 1);
        // The engine takes seconds to start: it is not "not responding" yet.
        async.elapse(const Duration(seconds: 10));
        expect(service.status.value, isA<SyncedLoading<EngineStatus>>());
        async.elapse(startupGrace);
        expect(service.status.value, isA<SyncedFailure<EngineStatus>>());
      });
    });

    test('held before start: not even one read starts', () {
      fakeAsync((async) {
        final service = EngineSyncService(repository: repository)
          ..setHeld(true)
          ..start();
        async.elapse(const Duration(minutes: 1));

        expect(repository.statusReads, 0);
        expect(repository.streams, isEmpty);
        unawaited(service.dispose());
        async.flushMicrotasks();
      });
    });
  });

  group('the cost of /shared', () {
    test('changing speeds do not make it re-read', () async {
      final service = EngineSyncService(repository: repository);
      repository.downloadsAnswer = [aDownload(speedBytesPerSecond: 10)];
      await service.refreshDownloads();
      final reads = repository.sharedReads;

      repository.downloadsAnswer = [aDownload(speedBytesPerSecond: 20)];
      await service.refreshDownloads();
      await service.refreshDownloads();

      expect(repository.sharedReads, reads);
      await service.dispose();
    });

    for (final (label, next) in [
      ('a file added', [aDownload(), aDownload(hash: 'b' * 32)]),
      ('a file finished', [aDownload(status: DownloadStatus.completed)]),
      ('a file removed', <DownloadItem>[]),
    ]) {
      test('$label makes it re-read', () async {
        final service = EngineSyncService(repository: repository);
        repository.downloadsAnswer = [aDownload()];
        await service.refreshDownloads();
        final reads = repository.sharedReads;

        repository.downloadsAnswer = next;
        await service.refreshDownloads();

        expect(repository.sharedReads, reads + 1);
        await service.dispose();
      });
    }

    group('sharedReadDue', () {
      final at = DateTime(2026);

      test('after a minute it re-reads even without a reason', () {
        bool due(Duration after) => sharedReadDue(
          listChanged: false,
          stale: false,
          lastReadAt: at,
          now: at.add(after),
        );

        expect(due(const Duration(seconds: 59)), isFalse);
        expect(due(sharedRecheckInterval), isTrue);
      });

      test('a changed list, a stale mark or no read at all is enough', () {
        expect(
          sharedReadDue(
            listChanged: true,
            stale: false,
            lastReadAt: at,
            now: at,
          ),
          isTrue,
        );
        expect(
          sharedReadDue(
            listChanged: false,
            stale: true,
            lastReadAt: at,
            now: at,
          ),
          isTrue,
        );
        expect(
          sharedReadDue(
            listChanged: false,
            stale: false,
            lastReadAt: null,
            now: at,
          ),
          isTrue,
        );
      });
    });

    test('a file deleted by hand leaves the list within a minute, '
        'even if the downloads do not change', () {
      final gone = aDownload(
        hash: 'c' * 32,
        name: 'deleted.mkv',
        status: DownloadStatus.completed,
      );
      repository
        ..downloadsAnswer = const <DownloadItem>[]
        ..sharedAnswer = [gone];
      withService((async, service) {
        expect(service.downloads.value.valueOrNull, [gone]);

        // amuled notices on its own, and the downloads list stays the same.
        repository.sharedAnswer = const <DownloadItem>[];
        async.elapse(safetyPollInterval);
        expect(service.downloads.value.valueOrNull, [
          gone,
        ], reason: '/shared is not re-read before the minute');

        async.elapse(sharedRecheckInterval);
        expect(service.downloads.value.valueOrNull, isEmpty);
      });
    });

    test('a failed read is retried at the next one', () async {
      final service = EngineSyncService(repository: repository);
      repository.sharedAnswer = const NetworkException('down');
      await service.refreshDownloads();
      final reads = repository.sharedReads;

      repository.sharedAnswer = const <DownloadItem>[];
      await service.refreshDownloads();

      expect(repository.sharedReads, reads + 1);
      await service.dispose();
    });
  });

  group('app not visible', () {
    test('no stream and no reads; the engine is not its business', () {
      withService((async, service) {
        async.elapse(const Duration(seconds: 1));
        service.onAppPaused();
        async.flushMicrotasks();
        final statusReads = repository.statusReads;
        final streams = repository.streams.length;

        async.elapse(const Duration(hours: 1));

        expect(repository.statusReads, statusReads);
        expect(repository.streams.length, streams);
      });
    });

    test('a re-read requested from outside queries nobody', () {
      withService((async, service) {
        async.elapse(const Duration(seconds: 1));
        service.onAppPaused();
        async.flushMicrotasks();
        final statusReads = repository.statusReads;

        unawaited(service.refreshAll());
        async.flushMicrotasks();

        expect(repository.statusReads, statusReads);
      });
    });

    test('it does not show as stopped: the last status read stays', () {
      withService((async, service) {
        async.elapse(const Duration(seconds: 1));
        service.onAppPaused();
        async.flushMicrotasks();

        expect(service.status.value, isA<SyncedData<EngineStatus>>());
      });
    });

    test(
      'on return it reopens the stream and re-reads everything, /shared too',
      () {
        withService((async, service) {
          async.elapse(const Duration(seconds: 1));
          service.onAppPaused();
          async.elapse(const Duration(hours: 1));
          final streams = repository.streams.length;
          final sharedReads = repository.sharedReads;

          service.onAppResumed();
          async.flushMicrotasks();

          expect(repository.streams.length, streams + 1);
          expect(repository.sharedReads, sharedReads + 1);
        });
      },
    );
  });

  group('slow start', () {
    test(
      'while the native side is starting it does not say "not responding"',
      () {
        repository.statusAnswer = const NetworkException('down');
        repository.downloadsAnswer = const NetworkException('down');
        withService((async, service) {
          service.setNativeStarting(true);

          async.elapse(startupGrace * 6);

          expect(service.status.value, isA<SyncedLoading<EngineStatus>>());
        });
      },
    );

    // The engine had answered, then went down and the native side restarts
    // it: the wait applied only to an engine that had never answered, and it
    // said "not responding" at once.
    test('an engine that had answered and restarts gets the wait again', () {
      withService((async, service) {
        expect(service.status.value, isA<SyncedData<EngineStatus>>());

        repository.statusAnswer = const NetworkException('down');
        repository.downloadsAnswer = const NetworkException('down');
        async.elapse(startupGrace * 2);
        service.setNativeStarting(true);
        unawaited(service.refreshStatus());
        async.elapse(const Duration(seconds: 30));

        expect(service.status.value, isA<SyncedLoading<EngineStatus>>());
      });
    });

    test('the cap exists: beyond it, it says so', () {
      repository.statusAnswer = const NetworkException('down');
      repository.downloadsAnswer = const NetworkException('down');
      withService((async, service) {
        service.setNativeStarting(true);

        async.elapse(nativeStartingGrace + const Duration(seconds: 10));

        expect(service.status.value, isA<SyncedFailure<EngineStatus>>());
      });
    });

    test(
      'once the process started, the wait is short again and starts from there',
      () {
        repository.statusAnswer = const NetworkException('down');
        repository.downloadsAnswer = const NetworkException('down');
        withService((async, service) {
          service.setNativeStarting(true);
          async.elapse(const Duration(minutes: 3));

          service.setNativeStarting(false);
          async.elapse(const Duration(seconds: 15));
          expect(service.status.value, isA<SyncedLoading<EngineStatus>>());

          async.elapse(startupGrace);
          expect(service.status.value, isA<SyncedFailure<EngineStatus>>());
        });
      },
    );
  });

  group('space for a new download', () {
    const gib = 1024 * 1024 * 1024;

    test('it counts the engine\'s threshold and the queue', () {
      // 10 GiB free, threshold 5: 5 left. A 2 GiB file needs 4.
      expect(
        missingSpaceFor(
          sizeBytes: 2 * gib,
          freeBytes: 10 * gib,
          minFreeBytes: 5 * gib,
          diskCopies: 2,
        ),
        isNull,
      );
      // With 2 GiB still to arrive in the queue it no longer fits.
      expect(
        missingSpaceFor(
          sizeBytes: 2 * gib,
          freeBytes: 10 * gib,
          minFreeBytes: 5 * gib,
          queueBytes: 2 * gib,
          diskCopies: 2,
        ),
        11 * gib,
      );
    });

    test('only the downloads actually progressing count in the queue', () {
      DownloadItem item(
        DownloadStatus status, {
        int totalSources = 5,
        int unavailableSources = 0,
      }) => aDownload(
        status: status,
        sizeBytes: 10,
        completedBytes: 4,
        totalSources: totalSources,
        unavailableSources: unavailableSources,
      );

      for (final status in [
        DownloadStatus.downloading,
        DownloadStatus.waiting,
        DownloadStatus.hashing,
        DownloadStatus.allocating,
        DownloadStatus.completing,
      ]) {
        expect(activeQueueBytes([item(status)]), 6, reason: '$status');
      }
      for (final status in [
        DownloadStatus.paused,
        DownloadStatus.stopped,
        DownloadStatus.completed,
        DownloadStatus.erroneous,
        DownloadStatus.insufficientDisk,
        DownloadStatus.unknown,
      ]) {
        expect(activeQueueBytes([item(status)]), 0, reason: '$status');
      }
      expect(
        activeQueueBytes([
          item(DownloadStatus.waiting, totalSources: 0),
          item(DownloadStatus.waiting, totalSources: 3, unavailableSources: 3),
        ]),
        0,
      );
    });

    test('a paused film does not get an mp3 refused', () async {
      final service = EngineSyncService(repository: repository);
      repository
        ..statusAnswer = anEngineStatus(tempFreeBytes: 6 * gib)
        ..preferencesAnswer = anEnginePreferences()
        ..downloadsAnswer = [
          aDownload(
            status: DownloadStatus.paused,
            sizeBytes: 10 * gib,
            completedBytes: 0,
          ),
        ];
      await service.refreshStatus();
      await service.refreshDownloads();

      await service.startSearchDownload(aSearchResult(sizeBytes: 5000000));

      expect(repository.commands, isNotEmpty);
      await service.dispose();
    });

    test('without a measure nothing is blocked', () {
      expect(
        missingSpaceFor(
          sizeBytes: 100 * gib,
          freeBytes: null,
          minFreeBytes: 5 * gib,
        ),
        isNull,
      );
    });

    test(
      'the service reads threshold and queue before asking the engine',
      () async {
        final service = EngineSyncService(
          repository: repository,
          diskCopiesPerDownload: 2,
        );
        repository
          ..statusAnswer = anEngineStatus(tempFreeBytes: 10 * gib)
          ..preferencesAnswer = anEnginePreferences()
          ..downloadsAnswer = [
            aDownload(sizeBytes: 3 * gib, completedBytes: gib),
          ];
        await service.refreshStatus();
        await service.refreshDownloads();

        await expectLater(
          service.startSearchDownload(aSearchResult(sizeBytes: 2 * gib)),
          throwsA(isA<InsufficientSpaceException>()),
        );
        await service.dispose();
      },
    );

    test('without a threshold read it counts only what it knows', () async {
      final service = EngineSyncService(repository: repository);
      repository.statusAnswer = anEngineStatus(tempFreeBytes: 10 * gib);
      await service.refreshStatus();

      await service.startSearchDownload(aSearchResult(sizeBytes: 2 * gib));

      expect(repository.commands, isNotEmpty);
      await service.dispose();
    });

    // A link used to go to the engine whatever its size: a file the search
    // would have refused started from its ed2k link, and filled the disk.
    test('an ed2k link that does not fit is refused before the engine is '
        'asked', () async {
      final service = EngineSyncService(repository: repository);
      repository.statusAnswer = anEngineStatus(tempFreeBytes: gib);
      await service.refreshStatus();

      await expectLater(
        service.startLinkDownload(
          'ed2k://|file|big.iso|${2 * gib}|0123456789ABCDEF0123456789ABCDEF|/',
        ),
        throwsA(
          isA<InsufficientSpaceException>().having(
            (error) => error.requiredBytes,
            'requiredBytes',
            2 * gib,
          ),
        ),
      );
      expect(repository.commands, isEmpty);
      await service.dispose();
    });

    // The size is the link writer's: near the top of the int range, times
    // the two disk copies, it wrapped negative and passed the check.
    test('an ed2k link with a huge size is refused, not overflowed', () async {
      final service = EngineSyncService(
        repository: repository,
        diskCopiesPerDownload: 2,
      );
      repository.statusAnswer = anEngineStatus(tempFreeBytes: gib);
      await service.refreshStatus();
      const huge = 9223372036854775000;

      await expectLater(
        service.startLinkDownload(
          'ed2k://|file|big.iso|$huge|0123456789ABCDEF0123456789ABCDEF|/',
        ),
        throwsA(
          isA<InsufficientSpaceException>().having(
            (error) => error.requiredBytes,
            'requiredBytes',
            huge,
          ),
        ),
      );
      expect(repository.commands, isEmpty);
      await service.dispose();
    });

    test('a link without a size (a magnet) is not checked', () {
      fakeAsync((async) {
        final service = EngineSyncService(repository: repository);
        repository.statusAnswer = anEngineStatus(tempFreeBytes: 1);
        unawaited(service.refreshStatus());
        async.flushMicrotasks();

        unawaited(
          service.startLinkDownload(
            'magnet:?xt=urn:ed2k:0123456789ABCDEF0123456789ABCDEF',
          ),
        );
        async.flushMicrotasks();

        expect(repository.commands, [
          'links:magnet:?xt=urn:ed2k:0123456789ABCDEF0123456789ABCDEF',
        ]);
        unawaited(service.dispose());
        async.elapse(const Duration(seconds: 10));
      });
    });

    test('an ed2k link that fits goes to the engine', () {
      fakeAsync((async) {
        final service = EngineSyncService(repository: repository);
        repository.statusAnswer = anEngineStatus(tempFreeBytes: 10 * gib);
        unawaited(service.refreshStatus());
        async.flushMicrotasks();

        unawaited(
          service.startLinkDownload(
            'ed2k://|file|a.zip|493|0123456789ABCDEF0123456789ABCDEF|/',
          ),
        );
        async.flushMicrotasks();

        expect(repository.commands, [
          'links:ed2k://|file|a.zip|493|0123456789ABCDEF0123456789ABCDEF|/',
        ]);
        unawaited(service.dispose());
        async.elapse(const Duration(seconds: 10));
      });
    });
  });

  group('together with the search', () {
    const hash = '0123456789abcdef0123456789abcdef';

    // The collaborator is the callback: it records what happened, and in which
    // order relative to the command given to the engine.
    late List<String> steps;

    EngineSyncService serviceWithSearch() {
      steps = [];
      final service = EngineSyncService(
        repository: repository,
        refreshSearch: () async =>
            steps.add('search after ${repository.commands.length} commands'),
      );
      addTearDown(service.dispose);
      return service;
    }

    test('it downloads a result, then re-reads the search', () async {
      final service = serviceWithSearch();
      repository.downloadsAnswer = [aDownload(hash: hash)];

      await service.downloadSearchResult(aSearchResult(hash: hash));

      expect(repository.commands, ['search:$hash']);
      expect(steps, ['search after 1 commands']);
    });

    test(
      'if the engine refuses it throws, and the search is not re-read',
      () async {
        final service = serviceWithSearch();
        repository.commandFailure = const UnexpectedException('refused');

        await expectLater(
          service.downloadSearchResult(aSearchResult(hash: hash)),
          throwsA(isA<UnexpectedException>()),
        );
        expect(steps, isEmpty);
      },
    );

    test('the details re-read the status and the search together', () async {
      final service = serviceWithSearch();

      await service.refreshDetails();

      expect(service.status.value, isA<SyncedData<EngineStatus>>());
      expect(steps, hasLength(1));
    });
  });

  group('several results together', () {
    String hashOf(String digit) => digit * 32;
    final items = [
      for (final digit in ['1', '2', '3'])
        aSearchResult(hash: hashOf(digit), sizeBytes: 300),
    ];

    late List<String> steps;

    EngineSyncService serviceWithSearch({int diskCopiesPerDownload = 1}) {
      steps = [];
      final service = EngineSyncService(
        repository: repository,
        refreshSearch: () async =>
            steps.add('search after ${repository.commands.length} commands'),
        diskCopiesPerDownload: diskCopiesPerDownload,
      );
      addTearDown(service.dispose);
      return service;
    }

    test('the space is counted on the total: all or none', () async {
      // Each alone would fit (300 of 800), all three would not (900).
      repository.statusAnswer = anEngineStatus(tempFreeBytes: 800);
      final service = serviceWithSearch();
      await service.refreshStatus();

      expect(await service.missingSpaceForResults(items), 900);
      await expectLater(
        service.startSearchDownloads(items),
        throwsA(
          isA<InsufficientSpaceException>().having(
            (e) => e.requiredBytes,
            'requiredBytes',
            900,
          ),
        ),
      );
      expect(repository.commands, isEmpty, reason: 'none starts');
      expect(steps, isEmpty);
    });

    test('the total counts the copies on disk as a single file does', () async {
      // With one copy they would fit (900 of 1000); with the copy in the
      // public folder they would not (1800). After the configurable copies were
      // merged, a season counted one copy while a single file counted two.
      repository.statusAnswer = anEngineStatus(tempFreeBytes: 1000);
      final service = serviceWithSearch(diskCopiesPerDownload: 2);
      await service.refreshStatus();

      await expectLater(
        service.startSearchDownloads(items),
        throwsA(
          isA<InsufficientSpaceException>().having(
            (e) => e.requiredBytes,
            'requiredBytes',
            1800,
          ),
        ),
      );
      expect(repository.commands, isEmpty);
    });

    test(
      'it requests them all, waits once, re-reads the search once',
      () async {
        repository.downloadsAnswer = [
          for (final item in items) aDownload(hash: item.hash),
        ];
        final service = serviceWithSearch();
        final reads = repository.downloadsReads;

        final outcome = await service.startSearchDownloads(items);

        expect(repository.commands, [
          for (final item in items) 'search:${item.hash}',
        ]);
        expect(outcome.started, [for (final item in items) item.hash]);
        expect(outcome.failed, isEmpty);
        expect(
          repository.downloadsReads,
          reads + 1,
          reason: 'one read for all, not one per file',
        );
        expect(steps, ['search after 3 commands']);
      },
    );

    test(
      'a refusal does not stop the others, and nothing is rolled back',
      () async {
        repository
          ..downloadsAnswer = [
            aDownload(hash: hashOf('1')),
            aDownload(hash: hashOf('3')),
          ]
          ..searchDownloadFailures[hashOf('2')] = const EngineRejectedException(
            'no',
            code: 'amuled_rejected',
          );
        final service = serviceWithSearch();

        final outcome = await service.startSearchDownloads(items);

        expect(outcome.started, [hashOf('1'), hashOf('3')]);
        expect(outcome.failed.keys, [hashOf('2')]);
        expect(outcome.failed.values.single, isA<EngineRejectedException>());
        expect(
          repository.commands.where((command) => command.startsWith('cancel')),
          isEmpty,
        );
        expect(steps, hasLength(1));
      },
    );

    test('each is "requested" as soon as accepted, not after the wait', () {
      withService((async, service) {
        repository.searchDownloadFailures[hashOf('2')] =
            const EngineRejectedException('no', code: 'amuled_rejected');
        unawaited(service.startSearchDownloads(items));
        async.flushMicrotasks();

        // Still inside the wait: none has shown up among the downloads.
        expect(service.requestedDownloads.value, {
          hashOf('1'),
          hashOf('3'),
        }, reason: 'not the refused one, the accepted ones at once');

        repository.downloadsAnswer = [aDownload(hash: hashOf('1'))];
        async.elapse(const Duration(seconds: 1));
        expect(service.requestedDownloads.value, {
          hashOf('3'),
        }, reason: 'one that shows up is no longer "requested"');
        async.elapse(const Duration(seconds: 10));
      });
    });

    test('those that do not show up in time are "requested"', () {
      withService((async, service) {
        repository.downloadsAnswer = [aDownload(hash: hashOf('1'))];
        SearchDownloadsOutcome? outcome;
        unawaited(
          service.startSearchDownloads(items).then((value) => outcome = value),
        );
        async.elapse(const Duration(seconds: 10));

        expect(outcome?.started, hasLength(3));
        expect(service.requestedDownloads.value, {hashOf('2'), hashOf('3')});
      });
    });
  });

  group('the heartbeat for background work', () {
    test('every status read arrives, a failed one does not', () async {
      final heard = <EngineStatus>[];
      final service = EngineSyncService(
        repository: repository,
        onStatus: heard.add,
      );
      addTearDown(service.dispose);

      await service.refreshStatus();
      repository.statusAnswer = const NetworkException('down');
      await service.refreshStatus();

      expect(heard, hasLength(1));
    });
  });
}

/// Status reads come back when the test decides.
class _SlowStatusRepository extends FakeEngineRepository {
  final List<Completer<EngineStatus>> answers = [];

  @override
  Future<EngineStatus> fetchStatus() {
    final answer = Completer<EngineStatus>();
    answers.add(answer);
    return answer.future;
  }
}
