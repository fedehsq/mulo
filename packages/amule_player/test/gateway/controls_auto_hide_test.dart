import 'dart:async';

import 'package:amule_player/src/gateway/controls_auto_hide.dart';
import 'package:flutter_test/flutter_test.dart';

/// A timer that fires only when the test says so.
class _ManualTimer implements Timer {
  _ManualTimer(this.callback);

  final void Function() callback;
  bool _active = true;

  void fire() {
    if (!_active) return;
    _active = false;
    callback();
  }

  @override
  void cancel() => _active = false;

  @override
  bool get isActive => _active;

  @override
  int get tick => 0;
}

void main() {
  late List<_ManualTimer> timers;
  late ControlsAutoHide autoHide;

  bool visible() => autoHide.visible.value;
  _ManualTimer? running() {
    final active = timers.where((timer) => timer.isActive).toList();
    expect(
      active.length,
      lessThanOrEqualTo(1),
      reason: 'one countdown at a time',
    );
    return active.isEmpty ? null : active.single;
  }

  setUp(() {
    timers = [];
    autoHide = ControlsAutoHide(
      createTimer: (delay, callback) {
        expect(delay, ControlsAutoHide.defaultDelay);
        final timer = _ManualTimer(callback);
        timers.add(timer);
        return timer;
      },
    );
  });

  tearDown(() => autoHide.dispose());

  test('held, they show and no countdown starts', () {
    expect(visible(), isTrue);
    autoHide.nudge();
    autoHide.reveal();
    expect(running(), isNull);
    expect(visible(), isTrue);
  });

  test('released, they hide when the countdown runs out', () {
    autoHide.hold(false);
    expect(visible(), isTrue);
    running()!.fire();
    expect(visible(), isFalse);
  });

  test('a key while they show restarts the countdown', () {
    autoHide.hold(false);
    final first = running()!;
    autoHide.nudge();
    expect(first.isActive, isFalse);
    expect(running(), isNot(same(first)));
    expect(visible(), isTrue);
  });

  test(
    'hidden, an ordinary key does not bring them back: only reveal does',
    () {
      autoHide.hold(false);
      running()!.fire();
      autoHide.nudge();
      expect(visible(), isFalse);
      expect(running(), isNull);

      autoHide.reveal();
      expect(visible(), isTrue);
      running()!.fire();
      expect(visible(), isFalse);
    },
  );

  test('held again (pause, wait, error) they come back and stay', () {
    autoHide.hold(false);
    running()!.fire();
    autoHide.hold(true);
    expect(visible(), isTrue);
    expect(running(), isNull);
  });

  test('held while the countdown runs, the countdown stops', () {
    autoHide.hold(false);
    final timer = running()!;
    autoHide.hold(true);
    expect(timer.isActive, isFalse);
    expect(visible(), isTrue);
  });

  test('the same state repeated does not restart the countdown', () {
    // The widget calls it at every position update: if it restarted, the
    // controls would never hide during playback.
    autoHide.hold(false);
    final timer = running()!;
    autoHide.hold(false);
    autoHide.hold(false);
    expect(running(), same(timer));
    timer.fire();
    expect(visible(), isFalse);
  });
}
