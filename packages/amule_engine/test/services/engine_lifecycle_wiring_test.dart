import 'dart:async';

import 'package:amule_api/amule_api.dart';
import 'package:amule_api/testing.dart';
import 'package:fake_async/fake_async.dart';
import 'package:amule_engine/src/models/engine_lifecycle.dart';
import 'package:amule_engine/src/services/engine_lifecycle_wiring.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:amule_engine/testing.dart';

const _running = EngineLifecycle(phase: EngineRunPhase.running);
const _waitingForWifi = EngineLifecycle(phase: EngineRunPhase.waitingForWifi);

void main() {
  late FakeEngineRepository repository;
  late FakeEngineGateway gateway;

  setUp(() {
    repository = FakeEngineRepository();
    gateway = FakeEngineGateway();
  });

  /// As in `bootstrap.dart`: first the wiring, then `start`.
  void withWiring(
    void Function(FakeAsync, EngineLifecycleWiring, SearchService) body, {
    void Function()? onEngineCameBack,
  }) {
    fakeAsync((async) {
      final start = DateTime(2026);
      final search = SearchService(repository: repository);
      final sync = EngineSyncService(
        repository: repository,
        now: () => start.add(async.elapsed),
        onSearchEvent: search.onEngineEvent,
      );
      final wiring = wireEngineLifecycle(
        gateway: gateway,
        sync: sync,
        search: search,
        onEngineCameBack: onEngineCameBack,
      );
      sync.start();
      async.flushMicrotasks();
      body(async, wiring, search);
      search.dispose();
      unawaited(sync.dispose());
      async.flushMicrotasks();
    });
  }

  test('with the engine already stopped at start not a single read starts', () {
    gateway.lifecycleNotifier.value = _waitingForWifi;

    withWiring((async, _, _) {
      async.elapse(const Duration(minutes: 1));

      expect(repository.streams, isEmpty);
      expect(repository.statusReads, 0);
    });
  });

  test('when the engine is expected again the stream opens', () {
    gateway.lifecycleNotifier.value = _waitingForWifi;

    withWiring((async, _, _) {
      gateway.lifecycleNotifier.value = _running;
      async.flushMicrotasks();

      expect(repository.streams, hasLength(1));
      expect(repository.statusReads, greaterThan(0));
    });
  });

  test('an engine that stops silences the search too', () {
    repository.onReadSearch = (id) async =>
        aSearchSession(searchId: id, isRunning: true, results: const []);

    withWiring((async, _, search) {
      unawaited(search.submit(const SearchRequest(query: 'ubuntu')));
      async.elapse(searchPollInterval * 2);
      expect(repository.searchReads, isNotEmpty);

      gateway.lifecycleNotifier.value = _waitingForWifi;
      async.flushMicrotasks();
      final reads = repository.searchReads.length;
      async.elapse(searchPollInterval * 5);

      expect(repository.searchReads.length, reads);
    });
  });

  test('engine restarts: only the change to starting or running', () {
    expect(
      engineCameBack(EngineRunPhase.waitingForWifi, EngineRunPhase.starting),
      isTrue,
    );
    expect(
      engineCameBack(EngineRunPhase.failed, EngineRunPhase.running),
      isTrue,
    );
    expect(
      engineCameBack(EngineRunPhase.running, EngineRunPhase.running),
      isFalse,
    );
    expect(
      engineCameBack(EngineRunPhase.running, EngineRunPhase.stopped),
      isFalse,
    );
  });

  test('an engine that restarts is reported, the initial state is not', () {
    gateway.lifecycleNotifier.value = _running;
    var cameBack = 0;

    withWiring((async, _, _) {
      expect(cameBack, 0);

      gateway.lifecycleNotifier.value = _waitingForWifi;
      async.flushMicrotasks();
      expect(cameBack, 0);

      gateway.lifecycleNotifier.value = _running;
      async.flushMicrotasks();
      expect(cameBack, 1);
    }, onEngineCameBack: () => cameBack += 1);
  });

  test('on pause the stream closes, on return it reopens and the gateway is '
      're-read', () {
    withWiring((async, wiring, _) {
      expect(repository.streams, hasLength(1));

      wiring.onAppPaused();
      async.flushMicrotasks();
      expect(repository.streams.single.hasListener, isFalse);

      wiring.onAppResumed();
      async.flushMicrotasks();

      expect(repository.streams, hasLength(2));
      expect(repository.streams.last.hasListener, isTrue);
      expect(gateway.refreshCalls, 1);
    });
  });
}
