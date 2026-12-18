import 'dart:ui' show AppExitResponse;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mulo_tv/bootstrap.dart';

void main() {
  late int backgrounds;
  late int exits;

  void listen(WidgetTester tester) {
    backgrounds = 0;
    exits = 0;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final listener = listenToAppLifecycle(
      onBackground: () => backgrounds++,
      onExit: () async => exits++,
    );
    addTearDown(listener.dispose);
  }

  void go(WidgetTester tester, List<AppLifecycleState> states) {
    for (final state in states) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
  }

  testWidgets('the remote\'s «Home»: once in the background', (tester) async {
    listen(tester);

    go(tester, [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]);

    expect(backgrounds, 1);
    expect(exits, 0);
  });

  testWidgets('activity destroyed: closes before the isolate dies', (
    tester,
  ) async {
    listen(tester);

    go(tester, [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.detached,
    ]);
    await tester.pump();

    expect(exits, 1);
  });

  testWidgets('exit requested: closes, then lets the app exit', (tester) async {
    listen(tester);

    final response = await tester.binding.handleRequestAppExit();

    expect(exits, 1);
    expect(response, AppExitResponse.exit);
  });
}
