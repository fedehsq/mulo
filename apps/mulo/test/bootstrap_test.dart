import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:mule/bootstrap.dart';

void main() {
  group('the exit', () {
    test('stops the engine after closing the preview', () async {
      final calls = <String>[];

      await closeThenShutdown(
        closePreview: () async => calls.add('preview'),
        shutdown: () async => calls.add('engine'),
        logger: Logger(level: Level.off),
      );

      expect(calls, ['preview', 'engine']);
    });

    test('stops the engine even when closing the preview throws', () async {
      // Without it the desktop daemon outlived the app, with today's secrets.
      var stopped = false;

      await closeThenShutdown(
        closePreview: () async => throw StateError('player broken'),
        shutdown: () async => stopped = true,
        logger: Logger(level: Level.off),
      );

      expect(stopped, isTrue);
    });
  });

  group('the lifecycle reaches the engine', () {
    late int backgrounds;
    late int foregrounds;

    Future<void> listen(WidgetTester tester) async {
      backgrounds = 0;
      foregrounds = 0;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final listener = listenToAppLifecycle(
        onBackground: () => backgrounds++,
        onForeground: () => foregrounds++,
        onExit: () async {},
      );
      addTearDown(listener.dispose);
    }

    void go(WidgetTester tester, List<AppLifecycleState> states) {
      for (final state in states) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
    }

    testWidgets('Cmd-Tab (inactive and back) wakes nothing', (tester) async {
      await listen(tester);

      go(tester, [AppLifecycleState.inactive, AppLifecycleState.resumed]);
      go(tester, [AppLifecycleState.inactive, AppLifecycleState.resumed]);

      expect(backgrounds, 0);
      expect(foregrounds, 0);
    });

    testWidgets('macOS: the window hidden and then visible again', (
      tester,
    ) async {
      await listen(tester);

      go(tester, [AppLifecycleState.inactive, AppLifecycleState.hidden]);
      expect(backgrounds, 1);
      go(tester, [AppLifecycleState.inactive, AppLifecycleState.resumed]);

      expect(foregrounds, 1);
    });

    testWidgets('Android: to the background and back, once each way', (
      tester,
    ) async {
      await listen(tester);

      go(tester, [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]);
      expect(backgrounds, 1);
      go(tester, [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]);

      expect(backgrounds, 1);
      expect(foregrounds, 1);
    });
  });
}
