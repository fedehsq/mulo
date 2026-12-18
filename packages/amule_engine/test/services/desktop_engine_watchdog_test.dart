import 'dart:async';

import 'package:amule_engine/src/services/desktop_engine_watchdog.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('the watchdog decision', () {
    DesktopWatchdogAction decide({
      bool seenHealthy = true,
      int failed = 0,
      bool daemonAlive = true,
      Duration? sinceRestart,
    }) => desktopWatchdogAction(
      seenHealthy: seenHealthy,
      failedProbesInARow: failed,
      daemonAlive: daemonAlive,
      sinceAutoRestart: sinceRestart,
    );

    test('four probes in a row make the minute', () {
      expect(engineHangProbes, 4);
    });

    test('healthy: keep watching', () {
      expect(decide(), DesktopWatchdogAction.keepWatching);
    });

    test('less than a minute of failed probes: wait', () {
      // Counted, not measured by the clock: one probe before the Mac sleeps
      // and one after do not make hours of hang.
      expect(
        decide(failed: engineHangProbes - 1),
        DesktopWatchdogAction.keepWatching,
      );
    });

    test('a minute of failed probes with amuled alive: restart it', () {
      // On 2026-11-18 amuled was alive at 900% CPU, amuleapi had exited, and
      // the app retried «Connection refused» forever.
      expect(decide(failed: engineHangProbes), DesktopWatchdogAction.restart);
    });

    test('never healthy since the start: do not kill it', () {
      // A slow start is the start path's business, not the watchdog's.
      expect(
        decide(seenHealthy: false, failed: 100),
        DesktopWatchdogAction.keepWatching,
      );
    });

    test('amuled not alive: leave it alone', () {
      expect(
        decide(failed: 100, daemonAlive: false),
        DesktopWatchdogAction.keepWatching,
      );
    });

    test('hung again within ten minutes of the restart: give up', () {
      expect(
        decide(
          failed: engineHangProbes,
          sinceRestart: const Duration(minutes: 9, seconds: 59),
        ),
        DesktopWatchdogAction.giveUp,
      );
    });

    test('hung again after ten minutes: another restart', () {
      expect(
        decide(failed: engineHangProbes, sinceRestart: engineAutoRestartWindow),
        DesktopWatchdogAction.restart,
      );
    });
  });

  group('the decision on an amuled that exited by itself', () {
    test('no automatic restart before: restart it', () {
      expect(
        desktopUnexpectedExitAction(sinceAutoRestart: null),
        DesktopWatchdogAction.restart,
      );
    });

    test('exited within ten minutes of a restart: give up', () {
      // An amuled that crashes at every start must not go round in circles.
      expect(
        desktopUnexpectedExitAction(
          sinceAutoRestart: const Duration(minutes: 9, seconds: 59),
        ),
        DesktopWatchdogAction.giveUp,
      );
    });

    test('exited after ten minutes: another restart', () {
      expect(
        desktopUnexpectedExitAction(sinceAutoRestart: engineAutoRestartWindow),
        DesktopWatchdogAction.restart,
      );
    });
  });

  group('the /health answer', () {
    test('200 with the EC channel open is healthy', () {
      expect(
        engineHealthAnswerIsHealthy(
          statusCode: 200,
          body: '{"status":"ok","ec_connected":true,"snapshot_ready":true}',
        ),
        isTrue,
      );
    });

    test('200 with the EC channel closed is not', () {
      // amuled hung: amuleapi stays up 30 s without its daemon.
      expect(
        engineHealthAnswerIsHealthy(
          statusCode: 200,
          body: '{"status":"ok","ec_connected":false}',
        ),
        isFalse,
      );
    });

    test('another status, or an unreadable body, is not', () {
      expect(
        engineHealthAnswerIsHealthy(
          statusCode: 503,
          body: '{"ec_connected":true}',
        ),
        isFalse,
      );
      expect(
        engineHealthAnswerIsHealthy(statusCode: 200, body: 'non json'),
        isFalse,
      );
      expect(engineHealthAnswerIsHealthy(statusCode: 200, body: '[]'), isFalse);
    });
  });

  group('the watchdog', () {
    late bool healthy;
    late bool alive;
    late bool restartSucceeds;
    late int probes;
    late int restarts;
    late int giveUps;

    DesktopEngineWatchdog build(FakeAsync async) => DesktopEngineWatchdog(
      probeHealthy: () async {
        probes++;
        return healthy;
      },
      daemonAlive: () async => alive,
      restart: () async {
        restarts++;
        return restartSucceeds;
      },
      giveUp: () => giveUps++,
      elapsed: () => async.elapsed,
    );

    setUp(() {
      healthy = true;
      alive = true;
      restartSucceeds = true;
      probes = 0;
      restarts = 0;
      giveUps = 0;
    });

    test('a healthy engine is never restarted', () {
      fakeAsync((async) {
        build(async).start();
        async.elapse(const Duration(hours: 1));
        expect(probes, 240);
        expect(restarts, 0);
        expect(giveUps, 0);
      });
    });

    test('an engine that never became healthy is not restarted', () {
      fakeAsync((async) {
        healthy = false;
        build(async).start();
        async.elapse(const Duration(minutes: 30));
        expect(restarts, 0);
        expect(giveUps, 0);
      });
    });

    test('hung: one restart, then hung again gives up', () {
      fakeAsync((async) {
        build(async).start();
        async.elapse(engineWatchdogInterval);
        healthy = false;
        async.elapse(engineWatchdogInterval * (engineHangProbes - 1));
        expect(restarts, 0);
        async.elapse(engineWatchdogInterval);
        expect(restarts, 1);
        // The new engine turns healthy, then hangs again: no second round.
        healthy = true;
        async.elapse(engineWatchdogInterval);
        healthy = false;
        async.elapse(engineWatchdogInterval * engineHangProbes);
        expect(restarts, 1);
        expect(giveUps, 1);
        final probesAtGiveUp = probes;
        async.elapse(const Duration(minutes: 30));
        expect(probes, probesAtGiveUp);
      });
    });

    test('hung again after ten minutes: another restart', () {
      fakeAsync((async) {
        build(async).start();
        async.elapse(engineWatchdogInterval);
        healthy = false;
        async.elapse(engineWatchdogInterval * engineHangProbes);
        expect(restarts, 1);
        healthy = true;
        async.elapse(engineAutoRestartWindow);
        healthy = false;
        async.elapse(engineWatchdogInterval * engineHangProbes);
        expect(restarts, 2);
        expect(giveUps, 0);
      });
    });

    test(
      'a restart that does not bring the engine back stops the watchdog',
      () {
        fakeAsync((async) {
          restartSucceeds = false;
          build(async).start();
          async.elapse(engineWatchdogInterval);
          healthy = false;
          async.elapse(const Duration(minutes: 30));
          expect(restarts, 1);
          expect(giveUps, 0);
        });
      },
    );

    test('exited by itself: one restart, and the new engine stays watched', () {
      fakeAsync((async) {
        final watchdog = build(async)..start();
        async.elapse(engineWatchdogInterval);
        expect(watchdog.daemonExited(), DesktopWatchdogAction.restart);
        final probesAtExit = probes;
        async.elapse(engineWatchdogInterval * 2);
        expect(probes, probesAtExit + 2);
        expect(giveUps, 0);
      });
    });

    test('exited again within ten minutes: stop watching', () {
      fakeAsync((async) {
        final watchdog = build(async)..start();
        async.elapse(engineWatchdogInterval);
        expect(watchdog.daemonExited(), DesktopWatchdogAction.restart);
        async.elapse(const Duration(minutes: 5));
        expect(watchdog.daemonExited(), DesktopWatchdogAction.giveUp);
        final probesAtGiveUp = probes;
        async.elapse(const Duration(minutes: 30));
        expect(probes, probesAtGiveUp);
      });
    });

    test('exited after a restart for a hang: the same budget, give up', () {
      fakeAsync((async) {
        final watchdog = build(async)..start();
        async.elapse(engineWatchdogInterval);
        healthy = false;
        async.elapse(engineWatchdogInterval * engineHangProbes);
        expect(restarts, 1);
        healthy = true;
        async.elapse(const Duration(minutes: 2));
        expect(watchdog.daemonExited(), DesktopWatchdogAction.giveUp);
      });
    });

    test('hung after a restart for an exit: the same budget, give up', () {
      fakeAsync((async) {
        final watchdog = build(async)..start();
        async.elapse(engineWatchdogInterval);
        expect(watchdog.daemonExited(), DesktopWatchdogAction.restart);
        // The new engine turns healthy, then hangs.
        async.elapse(engineWatchdogInterval);
        healthy = false;
        async.elapse(engineWatchdogInterval * engineHangProbes);
        expect(restarts, 0);
        expect(giveUps, 1);
      });
    });

    test('exited with the watchdog already stopped: no restart', () {
      fakeAsync((async) {
        final watchdog = build(async)..start();
        watchdog.stop();
        expect(watchdog.daemonExited(), DesktopWatchdogAction.giveUp);
      });
    });

    test('stopped, it no longer probes or restarts', () {
      fakeAsync((async) {
        final watchdog = build(async)..start();
        async.elapse(engineWatchdogInterval);
        healthy = false;
        async.elapse(engineWatchdogInterval);
        watchdog.stop();
        async.elapse(const Duration(minutes: 30));
        expect(probes, 2);
        expect(restarts, 0);
      });
    });

    test('stopped with a probe in flight, it ignores its answer', () {
      fakeAsync((async) {
        // The first healthy, the others not; the one completing the minute
        // answers only after the stop (the app quitting).
        final late = Completer<bool>();
        var calls = 0;
        final watchdog = DesktopEngineWatchdog(
          probeHealthy: () {
            calls++;
            if (calls == 1) return Future.value(true);
            if (calls == engineHangProbes + 1) return late.future;
            return Future.value(false);
          },
          daemonAlive: () async => true,
          restart: () async {
            restarts++;
            return true;
          },
          giveUp: () => giveUps++,
          elapsed: () => async.elapsed,
        )..start();
        async.elapse(engineWatchdogInterval * (engineHangProbes + 1));
        watchdog.stop();
        late.complete(false);
        async.flushMicrotasks();
        expect(restarts, 0);
        expect(giveUps, 0);
      });
    });
  });
}
