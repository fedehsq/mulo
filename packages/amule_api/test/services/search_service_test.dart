import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:amule_api/src/exceptions/amule_exception.dart';
import 'package:amule_api/src/models/engine_event.dart';
import 'package:amule_api/src/models/search_result.dart';
import 'package:amule_api/src/models/search_state.dart';
import 'package:amule_api/src/services/search_service.dart';
import 'package:amule_api/src/services/suspicious_search_results.dart';
import 'package:amule_api/testing.dart';
import 'package:test/test.dart';

const _request = SearchRequest(query: 'ubuntu');
const _other = SearchRequest(query: 'debian');

SearchSession _session({
  int searchId = 7,
  bool running = true,
  List<SearchResultItem> results = const [],
}) => aSearchSession(searchId: searchId, isRunning: running, results: results);

void main() {
  late FakeEngineRepository repository;

  setUp(() => repository = FakeEngineRepository());

  void withService(
    void Function(FakeAsync, SearchService) body, {
    bool filterSuspicious = true,
    SuspiciousResultTest isSuspicious = isSuspiciousSearchResult,
    Duration timeout = searchTimeout,
  }) {
    fakeAsync((async) {
      final service = SearchService(
        repository: repository,
        filterSuspicious: filterSuspicious,
        isSuspicious: isSuspicious,
        searchTimeout: timeout,
      );
      body(async, service);
      service.dispose();
      async.flushMicrotasks();
    });
  }

  void start(FakeAsync async, SearchService service, [SearchRequest? request]) {
    unawaited(service.submit(request ?? _request));
    async.flushMicrotasks();
  }

  SearchShowing showing(SearchService service) =>
      service.state.value as SearchShowing;

  group('start', () {
    test('an empty query does not start', () {
      withService((async, service) {
        start(async, service, const SearchRequest(query: '   '));

        expect(repository.startedSearches, isEmpty);
        expect(service.state.value, isA<SearchIdle>());
      });
    });

    test('while the engine is answering, it is not an empty search yet', () {
      final answer = Completer<int>();
      repository.onStartSearch = (_) => answer.future;

      withService((async, service) {
        start(async, service);

        expect(service.state.value, isA<SearchStarting>());

        answer.complete(7);
        async.flushMicrotasks();
      });
    });

    test('the chosen file type reaches the reads', () {
      repository.onReadSearch = (id) async => _session(running: false);

      withService((async, service) {
        start(
          async,
          service,
          const SearchRequest(query: 'a', fileType: SearchFileType.program),
        );

        expect(repository.searchReadTypes.first, SearchFileType.program);
        async.elapse(const Duration(seconds: 6));
      });
    });
  });

  group('burst of events', () {
    test('50 events make a single read', () {
      repository.onReadSearch = (_) async =>
          _session(running: false, results: [aSearchResult()]);

      withService((async, service) {
        start(async, service);
        final reads = repository.searchReads.length;

        for (var i = 0; i < 50; i++) {
          service.onEngineEvent(const EngineSearchUpdatedEvent(searchId: 7));
        }
        expect(repository.searchReads.length, reads);

        async.elapse(searchCoalesceWindow);

        expect(repository.searchReads.length, reads + 1);
      });
    });

    test(
      'never two reads at once: a caller during one gets another after it',
      () {
        final answers = <Completer<SearchSession>>[];
        repository.onReadSearch = (_) {
          final answer = Completer<SearchSession>();
          answers.add(answer);
          return answer.future;
        };

        withService((async, service) {
          start(async, service);
          expect(answers, hasLength(1));

          for (var i = 0; i < 5; i++) {
            service.onEngineEvent(const EngineSearchUpdatedEvent(searchId: 7));
            async.elapse(searchCoalesceWindow);
          }
          expect(answers, hasLength(1));

          answers.single.complete(_session());
          async.flushMicrotasks();

          expect(answers, hasLength(2));
          answers.last.complete(_session(running: false));
          async.elapse(const Duration(seconds: 6));
        });
      },
    );

    // Whoever downloads a result re-reads to see it queued: when they were
    // handed the read already in flight, started before the command, the
    // button stayed as it was.
    test('a refresh during a read waits for the next one', () {
      final answers = <Completer<SearchSession>>[];
      repository.onReadSearch = (_) {
        final answer = Completer<SearchSession>();
        answers.add(answer);
        return answer.future;
      };

      withService((async, service) {
        start(async, service);
        expect(answers, hasLength(1));

        var refreshed = false;
        unawaited(service.refresh().then((_) => refreshed = true));
        answers.single.complete(_session());
        async.flushMicrotasks();

        expect(answers, hasLength(2));
        expect(refreshed, isFalse);

        answers.last.complete(_session(running: false));
        async.flushMicrotasks();
        expect(refreshed, isTrue);
      });
    });

    test('a queued read that will never happen does not hang', () {
      final answers = <Completer<SearchSession>>[];
      repository.onReadSearch = (_) {
        final answer = Completer<SearchSession>();
        answers.add(answer);
        return answer.future;
      };

      withService((async, service) {
        start(async, service);

        var refreshed = false;
        unawaited(service.refresh().then((_) => refreshed = true));
        start(async, service, _other);

        expect(refreshed, isTrue);
      });
    });
  });

  test('suspicious results do not reach the viewer, but are counted', () {
    // The repository returns them all: the filter is a service rule, and
    // without this step an `.apk` ended up among the results.
    repository.onReadSearch = (id) async => _session(
      searchId: id,
      running: false,
      results: [
        aSearchResult(hash: 'a' * 32, name: 'ubuntu.iso'),
        aSearchResult(hash: 'b' * 32, name: 'ubuntu.apk'),
      ],
    );

    withService((async, service) {
      start(async, service);

      final session = showing(service).session;
      expect(session.results.single.name, 'ubuntu.iso');
      expect(session.filteredFakeCount, 1);
    });
  });

  test('without the filter they all arrive, and none is counted', () {
    repository.onReadSearch = (id) async => _session(
      searchId: id,
      running: false,
      results: [
        aSearchResult(hash: 'a' * 32, name: 'ubuntu.iso'),
        aSearchResult(hash: 'b' * 32, name: 'ubuntu.apk'),
      ],
    );

    withService((async, service) {
      start(async, service);

      final session = showing(service).session;
      expect(session.results.map((r) => r.name), ['ubuntu.iso', 'ubuntu.apk']);
      expect(session.filteredFakeCount, 0);
    }, filterSuspicious: false);
  });

  test('the filter rules can be replaced, and the count follows', () {
    // A desktop app wants `.apk` files: it keeps the other rules and drops
    // that one.
    repository.onReadSearch = (id) async => _session(
      searchId: id,
      running: false,
      results: [
        aSearchResult(hash: 'a' * 32, name: 'ubuntu.apk'),
        aSearchResult(hash: 'b' * 32, name: 'ubuntu.scr'),
      ],
    );

    withService(
      (async, service) {
        start(async, service);

        final session = showing(service).session;
        expect(session.results.single.name, 'ubuntu.apk');
        expect(session.filteredFakeCount, 1);
      },
      isSuspicious: (item, {required query, required fileType}) =>
          !item.name.endsWith('.apk') &&
          isSuspiciousSearchResult(item, query: query, fileType: fileType),
    );
  });

  group('race between searches', () {
    test('a stale answer does not overwrite the new search', () {
      final slowOld = Completer<SearchSession>();
      repository.onReadSearch = (id) => id == 7
          ? slowOld.future
          : Future.value(
              _session(
                searchId: id,
                running: false,
                results: [aSearchResult(name: 'new.iso')],
              ),
            );

      withService((async, service) {
        start(async, service);
        start(async, service, _other);
        expect(showing(service).session.searchId, 8);

        slowOld.complete(_session(results: [aSearchResult(name: 'old.iso')]));
        async.flushMicrotasks();

        expect(showing(service).session.searchId, 8);
        expect(showing(service).session.results.single.name, 'new.iso');
      });
    });

    test('a stale start that arrives late is discarded, and closed', () {
      final answers = <String, Completer<int>>{};
      repository.onStartSearch = (query) {
        final answer = Completer<int>();
        answers[query] = answer;
        return answer.future;
      };
      repository.searchResults = [aSearchResult()];

      withService((async, service) {
        start(async, service);
        start(async, service, _other);

        answers['debian']!.complete(20);
        async.flushMicrotasks();
        answers['ubuntu']!.complete(10);
        async.flushMicrotasks();

        expect(showing(service).session.searchId, 20);
        expect(repository.closedSearches, [10]);
        expect(repository.searchReads, everyElement(20));
      });
    });

    test('an answer with another `search_id` is discarded', () {
      repository.onReadSearch = (_) async => _session(searchId: 99);

      withService((async, service) {
        start(async, service);

        expect(showing(service).session.searchId, 7);
      });
    });

    test('the new search\'s events are not ignored', () {
      repository.searchResults = [aSearchResult()];

      withService((async, service) {
        start(async, service);
        start(async, service, _other);
        final reads = repository.searchReads.length;

        service.onEngineEvent(const EngineSearchUpdatedEvent(searchId: 8));
        async.elapse(searchCoalesceWindow);

        expect(repository.searchReads.length, reads + 1);
        expect(repository.searchReads.last, 8);
      });
    });

    test('an event of the old one neither reads nor stops the spinner', () {
      repository.onReadSearch = (id) async => _session(searchId: id);

      withService((async, service) {
        start(async, service);
        start(async, service, _other);
        final reads = repository.searchReads.length;

        service.onEngineEvent(const EngineSearchUpdatedEvent(searchId: 7));
        service.onEngineEvent(const EngineSearchClosedEvent(searchId: 7));
        async.elapse(searchCoalesceWindow);

        expect(repository.searchReads.length, reads);
        expect(showing(service).phase, SearchPhase.running);
        repository.onReadSearch = (id) async =>
            _session(searchId: id, running: false);
        async.elapse(const Duration(seconds: 6));
      });
    });

    test('the previous search is closed when a new one starts', () {
      repository.searchResults = [aSearchResult()];

      withService((async, service) {
        start(async, service);
        expect(repository.closedSearches, isEmpty);

        start(async, service, _other);

        expect(repository.closedSearches, [7]);
      });
    });
  });

  group('retry', () {
    test('a failed start is submitted again unchanged', () {
      repository.searchStartFailure = const NetworkException('down');
      repository.searchResults = [aSearchResult()];

      withService((async, service) {
        start(
          async,
          service,
          const SearchRequest(query: 'ubuntu', scope: SearchScope.all),
        );
        expect(service.state.value, isA<SearchFailed>());
        expect(
          (service.state.value as SearchFailed).request.scope,
          SearchScope.all,
        );

        repository.searchStartFailure = null;
        unawaited(service.retry());
        async.flushMicrotasks();

        expect(repository.startedSearches, ['ubuntu', 'ubuntu']);
        expect(showing(service).session.results, isNotEmpty);
      });
    });

    test('after a close it runs the search again', () {
      repository.searchResults = [aSearchResult()];

      withService((async, service) {
        start(async, service);
        service.onEngineEvent(const EngineSearchClosedEvent(searchId: 7));

        unawaited(service.retry());
        async.flushMicrotasks();

        expect(repository.startedSearches, ['ubuntu', 'ubuntu']);
        expect(showing(service).phase, SearchPhase.finished);
      });
    });
  });

  group('waiting', () {
    test('goes on past Kad\'s 45 seconds while the engine is searching', () {
      repository.onReadSearch = (_) async => _session();

      withService((async, service) {
        start(async, service);

        async.elapse(const Duration(seconds: 50));

        expect(showing(service).phase, SearchPhase.running);
        // And it kept reading: this is where it used to stop after 6 seconds.
        expect(repository.searchReads.length, greaterThan(20));
        async.elapse(searchTimeout);
      });
    });

    test('stops as soon as the engine is done', () {
      var running = true;
      repository.onReadSearch = (_) async =>
          _session(running: running, results: [aSearchResult()]);

      withService((async, service) {
        start(async, service);
        running = false;
        async.elapse(searchPollInterval);
        final reads = repository.searchReads.length;

        async.elapse(const Duration(minutes: 1));

        expect(showing(service).phase, SearchPhase.finished);
        expect(repository.searchReads.length, reads);
      });
    });

    test('the deadline stops the spinner of a search that never ends', () {
      repository.onReadSearch = (_) async =>
          _session(results: [aSearchResult()]);

      withService((async, service) {
        start(async, service);

        async.elapse(searchTimeout);

        expect(showing(service).phase, SearchPhase.finished);
        expect(showing(service).session.isRunning, isFalse);
        expect(showing(service).session.results, isNotEmpty);
        final reads = repository.searchReads.length;
        async.elapse(const Duration(minutes: 1));
        expect(repository.searchReads.length, reads);
      });
    });

    test('the deadline can be chosen', () {
      repository.onReadSearch = (_) async =>
          _session(results: [aSearchResult()]);
      const timeout = Duration(seconds: 30);

      withService((async, service) {
        start(async, service);

        async.elapse(timeout - const Duration(seconds: 1));
        expect(showing(service).phase, SearchPhase.running);

        async.elapse(const Duration(seconds: 1));
        expect(showing(service).phase, SearchPhase.finished);
      }, timeout: timeout);
    });

    test('expired without a successful read, the search is closed on the '
        'daemon too', () {
      repository.onReadSearch = (_) async =>
          throw const NetworkException('down');

      withService((async, service) {
        start(async, service);

        async.elapse(searchTimeout);

        expect(service.state.value, isA<SearchFailed>());
        // Nobody will read it again: left open, it held a slot in the daemon.
        expect(repository.closedSearches, [7]);
      });
    });

    test('after the deadline a read does not restart the spinner', () {
      repository.onReadSearch = (_) async => _session();

      withService((async, service) {
        start(async, service);
        async.elapse(searchTimeout);

        service.onEngineEvent(const EngineResyncEvent());
        async.flushMicrotasks();

        expect(showing(service).phase, SearchPhase.finished);
      });
    });

    test('just created, an empty search is not called finished yet', () {
      // The engine can report it `idle` for its first round: «no results»
      // would be false, and then the results would arrive with nobody looking.
      repository.onReadSearch = (_) async => _session(running: false);

      withService((async, service) {
        start(async, service);
        expect(showing(service).phase, SearchPhase.running);

        async.elapse(const Duration(seconds: 6));

        expect(showing(service).phase, SearchPhase.finished);
      });
    });
  });

  group('resync and resume', () {
    test('a resync reads at once, with no window', () {
      repository.onReadSearch = (_) async =>
          _session(running: false, results: [aSearchResult()]);

      withService((async, service) {
        start(async, service);
        final reads = repository.searchReads.length;

        service.onEngineEvent(const EngineResyncEvent());
        async.flushMicrotasks();

        expect(repository.searchReads.length, reads + 1);
      });
    });

    test(
      'a search that finished while the stream was down stops the spinner',
      () {
        var running = true;
        repository.onReadSearch = (_) async =>
            _session(running: running, results: [aSearchResult()]);

        withService((async, service) {
          start(async, service);
          running = false;

          service.onEngineEvent(const EngineResyncEvent());
          async.flushMicrotasks();

          expect(showing(service).phase, SearchPhase.finished);
        });
      },
    );

    test(
      'if the engine is still searching after a resync, waiting resumes',
      () {
        var running = false;
        repository.onReadSearch = (_) async =>
            _session(running: running, results: [aSearchResult()]);

        withService((async, service) {
          start(async, service);
          expect(showing(service).phase, SearchPhase.finished);

          running = true;
          service.onEngineEvent(const EngineResyncEvent());
          async.flushMicrotasks();
          expect(showing(service).phase, SearchPhase.running);

          running = false;
          async.elapse(searchPollInterval);
          expect(showing(service).phase, SearchPhase.finished);
        });
      },
    );

    test('without a search a resync does nothing', () {
      withService((async, service) {
        service.onEngineEvent(const EngineResyncEvent());
        async.flushMicrotasks();

        expect(repository.searchReads, isEmpty);
        expect(service.state.value, isA<SearchIdle>());
      });
    });
  });

  group('close', () {
    final found = [aSearchResult(name: 'found.iso')];

    test('`search_closed` closes but does not clear what is shown', () {
      repository.searchResults = found;

      withService((async, service) {
        start(async, service);

        service.onEngineEvent(const EngineSearchClosedEvent(searchId: 7));

        expect(showing(service).phase, SearchPhase.closed);
        expect(showing(service).session.results.single.name, 'found.iso');
      });
    });

    test('once closed, it is not read again', () {
      repository.onReadSearch = (_) async => _session(results: found);

      withService((async, service) {
        start(async, service);
        service.onEngineEvent(const EngineSearchClosedEvent(searchId: 7));
        final reads = repository.searchReads.length;

        service.onEngineEvent(const EngineSearchUpdatedEvent());
        service.onEngineEvent(const EngineResyncEvent());
        async.elapse(const Duration(minutes: 3));

        expect(repository.searchReads.length, reads);
        expect(showing(service).phase, SearchPhase.closed);
      });
    });

    test('a 404 on read means it was closed', () {
      var gone = false;
      repository.onReadSearch = (_) async {
        if (gone) throw const NotFoundException('gone');
        return _session(results: found);
      };

      withService((async, service) {
        start(async, service);
        gone = true;

        async.elapse(searchPollInterval);

        expect(showing(service).phase, SearchPhase.closed);
        expect(showing(service).session.results, isNotEmpty);
      });
    });
  });

  group('transient errors', () {
    final found = [aSearchResult(name: 'found.iso')];

    test('a failed read does not touch the list, and is retried', () {
      var failing = false;
      repository.onReadSearch = (_) async {
        if (failing) throw const NetworkException('down');
        return _session(results: found);
      };

      withService((async, service) {
        start(async, service);
        failing = true;
        async.elapse(searchPollInterval);

        expect(showing(service).session.results.single.name, 'found.iso');
        expect(showing(service).phase, SearchPhase.running);

        failing = false;
        repository.onReadSearch = (_) async =>
            _session(running: false, results: found);
        async.elapse(searchPollInterval);

        expect(showing(service).phase, SearchPhase.finished);
      });
    });

    test('an error in the only read does not become «no results»', () {
      repository.onReadSearch = (_) async =>
          throw const NetworkException('down');

      withService((async, service) {
        start(async, service);
        expect(showing(service).phase, SearchPhase.running);

        async.elapse(searchTimeout);

        final state = service.state.value;
        expect(state, isA<SearchFailed>());
        expect((state as SearchFailed).error, isA<NetworkException>());
      });
    });

    test('if there was a list, it stays at the deadline', () {
      var failing = false;
      repository.onReadSearch = (_) async {
        if (failing) throw const NetworkException('down');
        return _session(results: found);
      };

      withService((async, service) {
        start(async, service);
        failing = true;

        async.elapse(searchTimeout);

        expect(showing(service).phase, SearchPhase.finished);
        expect(showing(service).session.results, isNotEmpty);
      });
    });
  });

  group('engine stopped on purpose', () {
    test('does not read while stopped, and reads at once on resume', () {
      repository.onReadSearch = (_) async => _session();

      withService((async, service) {
        start(async, service);
        final reads = repository.searchReads.length;

        service.setHeld(true);
        async.elapse(const Duration(seconds: 30));
        expect(repository.searchReads.length, reads);

        service.setHeld(false);
        async.flushMicrotasks();
        expect(repository.searchReads.length, reads + 1);
      });
    });

    test(
      'it still ends at the deadline: it does not stay «running» forever',
      () {
        repository.onReadSearch = (_) async => _session();

        withService((async, service) {
          start(async, service);
          service.setHeld(true);

          async.elapse(searchTimeout);

          expect(showing(service).phase, SearchPhase.finished);
        });
      },
    );
  });
}
