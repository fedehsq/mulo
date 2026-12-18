import 'package:amule_api/amule_api.dart';
import 'package:amule_api/testing.dart';
import 'package:amule_mcp/src/services/engine_launcher.dart';
import 'package:amule_mcp/src/services/engine_readiness_service.dart';
import 'package:amule_mcp/src/services/mcp_tool_exception.dart';
import 'package:fake_async/fake_async.dart';
import 'package:test/test.dart';

const _timeout = Duration(seconds: 90);

ReadinessStep _decide(
  EngineProbe probe, {
  bool launched = false,
  bool canLaunch = true,
  Duration elapsed = Duration.zero,
}) => decideReadiness(
  probe: probe,
  launched: launched,
  canLaunch: canLaunch,
  elapsed: elapsed,
  timeout: _timeout,
);

class _CountingLauncher implements EngineLauncher {
  int launches = 0;
  void Function()? onLaunch;
  Exception? failure;

  @override
  Future<void> launch() async {
    launches += 1;
    onLaunch?.call();
    if (failure case final failure?) throw failure;
  }

  @override
  void dispose() {}
}

const _warming = EngineHealth(ecConnected: true, snapshotReady: false);
const _ready = EngineHealth(ecConnected: true, snapshotReady: true);

void main() {
  group('decision', () {
    test('ready is ready, even past the timeout', () {
      expect(
        _decide(EngineProbe.ready, elapsed: _timeout * 2),
        isA<ReadinessReady>(),
      );
    });

    test('engine absent: launched once only', () {
      expect(_decide(EngineProbe.unreachable), isA<ReadinessLaunch>());
      expect(
        _decide(EngineProbe.unreachable, launched: true),
        isA<ReadinessWait>(),
      );
    });

    test('engine absent and nothing to launch: gives up at once', () {
      expect(
        _decide(EngineProbe.unreachable, canLaunch: false),
        isA<ReadinessGiveUp>(),
      );
    });

    test('a starting engine is waited for until the timeout, then no more', () {
      expect(
        _decide(EngineProbe.warming, canLaunch: false),
        isA<ReadinessWait>(),
      );
      expect(
        _decide(EngineProbe.warming, elapsed: _timeout),
        isA<ReadinessGiveUp>(),
      );
      expect(
        _decide(EngineProbe.unreachable, launched: true, elapsed: _timeout),
        isA<ReadinessGiveUp>(),
      );
    });
  });

  group('waiting', () {
    test('engine off: opens the app and waits for it to be ready', () {
      fakeAsync((async) {
        final repository = FakeEngineRepository()
          ..healthAnswer = const NetworkException('refused');
        final launcher = _CountingLauncher()
          ..onLaunch = () => repository.healthAnswer = _warming;
        final readiness = EngineReadinessService(
          repository: repository,
          launcher: launcher,
          timeout: _timeout,
          now: () => DateTime(2026).add(async.elapsed),
        );
        var ready = false;
        readiness.ensureReady().then((_) => ready = true);

        async.elapse(const Duration(seconds: 10));
        expect(launcher.launches, 1);
        expect(ready, isFalse);

        repository.healthAnswer = _ready;
        async.elapse(readinessPollInterval);
        expect(ready, isTrue);
      });
    });

    test('an engine seen ready and then gone is launched again', () {
      fakeAsync((async) {
        final repository = FakeEngineRepository()
          ..healthAnswer = const NetworkException('refused');
        final launcher = _CountingLauncher()
          ..onLaunch = () => repository.healthAnswer = _ready;
        final readiness = EngineReadinessService(
          repository: repository,
          launcher: launcher,
          timeout: _timeout,
          now: () => DateTime(2026).add(async.elapsed),
        );
        readiness.ensureReady();
        async.elapse(readinessPollInterval * 2);
        expect(launcher.launches, 1);

        // The person quits the app.
        repository.healthAnswer = const NetworkException('refused');
        var ready = false;
        readiness.ensureReady().then((_) => ready = true);
        async.elapse(readinessPollInterval * 2);

        expect(launcher.launches, 2);
        expect(ready, isTrue);
      });
    });

    test('a launch that failed is tried again by the next call', () {
      fakeAsync((async) {
        final repository = FakeEngineRepository()
          ..healthAnswer = const NetworkException('refused');
        final launcher = _CountingLauncher()
          ..failure = const FormatException('open failed');
        final readiness = EngineReadinessService(
          repository: repository,
          launcher: launcher,
          timeout: _timeout,
          now: () => DateTime(2026).add(async.elapsed),
        );
        Object? first;
        readiness.ensureReady().catchError((Object error) => first = error);
        async.flushMicrotasks();
        expect(first, isA<McpToolException>());

        Object? second;
        readiness.ensureReady().catchError((Object error) => second = error);
        async.flushMicrotasks();

        // Not a 90 s wait for an app that was never opened: a new launch.
        expect(launcher.launches, 2);
        expect(second, isA<McpToolException>());
      });
    });

    test('after giving up on a launched app, the next call does not launch '
        'it again', () {
      fakeAsync((async) {
        final repository = FakeEngineRepository()
          ..healthAnswer = const NetworkException('refused');
        final launcher = _CountingLauncher();
        final readiness = EngineReadinessService(
          repository: repository,
          launcher: launcher,
          timeout: _timeout,
          now: () => DateTime(2026).add(async.elapsed),
        );
        Object? failure;
        readiness.ensureReady().catchError((Object error) => failure = error);
        async.elapse(_timeout + readinessPollInterval);
        expect(failure, isA<McpToolException>());
        expect(launcher.launches, 1);

        // The app was opened: on Windows a second launch would start a
        // second copy of it.
        readiness.ensureReady().ignore();
        async.elapse(_timeout + readinessPollInterval);

        expect(launcher.launches, 1);
      });
    });

    test('concurrent calls: one launch only', () {
      fakeAsync((async) {
        final repository = FakeEngineRepository()
          ..healthAnswer = const NetworkException('refused');
        final launcher = _CountingLauncher();
        final readiness = EngineReadinessService(
          repository: repository,
          launcher: launcher,
          timeout: _timeout,
          now: () => DateTime(2026).add(async.elapsed),
        );
        readiness.ensureReady().ignore();
        readiness.ensureReady().ignore();
        async.elapse(const Duration(seconds: 3));

        expect(launcher.launches, 1);
        async.elapse(_timeout);
      });
    });

    test('at the timeout: engine_unavailable, and no extra launches', () {
      fakeAsync((async) {
        final repository = FakeEngineRepository()..healthAnswer = _warming;
        final launcher = _CountingLauncher();
        final readiness = EngineReadinessService(
          repository: repository,
          launcher: launcher,
          timeout: _timeout,
          now: () => DateTime(2026).add(async.elapsed),
        );
        Object? failure;
        readiness.ensureReady().catchError((Object error) => failure = error);

        async.elapse(_timeout + readinessPollInterval);

        expect(
          failure,
          isA<McpToolException>().having(
            (error) => error.code,
            'code',
            McpErrorCode.engineUnavailable,
          ),
        );
        expect(launcher.launches, 0);
      });
    });

    test(
      'with nothing to launch, an engine that is off fails at the first read',
      () {
        fakeAsync((async) {
          final repository = FakeEngineRepository()
            ..healthAnswer = const NetworkException('refused');
          final readiness = EngineReadinessService(
            repository: repository,
            timeout: _timeout,
          );
          Object? failure;
          readiness.ensureReady().catchError((Object error) => failure = error);

          async.flushMicrotasks();

          expect(failure, isA<McpToolException>());
          expect(repository.healthReads, 1);
        });
      },
    );
  });
}
