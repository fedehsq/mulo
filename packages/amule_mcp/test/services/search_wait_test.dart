import 'package:amule_api/amule_api.dart';
import 'package:amule_api/src/observable_value.dart';
import 'package:amule_api/testing.dart';
import 'package:amule_mcp/src/services/search_wait.dart';
import 'package:fake_async/fake_async.dart';
import 'package:test/test.dart';

const _request = SearchRequest(query: 'ubuntu');

SearchShowing _showing(SearchPhase phase) => SearchShowing(
  aSearchSession(isRunning: phase == SearchPhase.running),
  phase,
);

void main() {
  group('waiting for the search', () {
    test('returns as soon as the search finishes, before the deadline', () {
      fakeAsync((async) {
        final state = MutableObservableValue<SearchState>(
          const SearchStarting(_request),
        );
        SearchState? result;
        waitForSearch(
          state,
          const Duration(seconds: 20),
        ).then((value) => result = value);

        state.value = _showing(SearchPhase.running);
        async.elapse(const Duration(seconds: 3));
        expect(result, isNull);

        state.value = _showing(SearchPhase.finished);
        async.flushMicrotasks();
        expect(result, isA<SearchShowing>());
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('at the deadline returns what is there, still running', () {
      fakeAsync((async) {
        final state = MutableObservableValue<SearchState>(
          _showing(SearchPhase.running),
        );
        SearchState? result;
        waitForSearch(
          state,
          const Duration(seconds: 5),
        ).then((value) => result = value);

        async.elapse(const Duration(seconds: 5));

        expect((result! as SearchShowing).phase, SearchPhase.running);
      });
    });

    test('with no wait, or already finished, returns at once', () {
      fakeAsync((async) {
        final running = MutableObservableValue<SearchState>(
          _showing(SearchPhase.running),
        );
        final failed = MutableObservableValue<SearchState>(
          const SearchFailed(_request, NetworkException('down')),
        );
        final results = <SearchState>[];
        waitForSearch(running, Duration.zero).then(results.add);
        waitForSearch(failed, const Duration(seconds: 20)).then(results.add);

        async.flushMicrotasks();

        expect(results, hasLength(2));
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('closed and failed count as finished; starting does not', () {
      expect(isSearchSettled(_showing(SearchPhase.closed)), isTrue);
      expect(isSearchSettled(const SearchIdle()), isTrue);
      expect(isSearchSettled(const SearchStarting(_request)), isFalse);
    });
  });
}
