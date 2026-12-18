import 'dart:async';

import 'package:amule_player/src/gateway/seek_coalescer.dart';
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
  late List<double> commits;
  late SeekCoalescer coalescer;
  late Duration now;

  setUp(() {
    timers = [];
    commits = [];
    now = Duration.zero;
    coalescer = SeekCoalescer(
      onCommit: commits.add,
      elapsed: () => now,
      createTimer: (_, callback) {
        final timer = _ManualTimer(callback);
        timers.add(timer);
        return timer;
      },
    );
  });

  test('close steps add up to a single jump', () {
    coalescer.step(from: 0.1, delta: 0.05);
    coalescer.step(from: 0.1, delta: 0.05);
    coalescer.step(from: 0.1, delta: 0.05);
    expect(coalescer.pending, closeTo(0.25, 1e-9));
    expect(commits, isEmpty);

    // Only the last timer is still alive: the first two do not jump.
    for (final timer in timers) {
      timer.fire();
    }
    expect(commits, [closeTo(0.25, 1e-9)]);
    expect(coalescer.pending, isNull);
  });

  test('the target stays inside the file', () {
    coalescer.step(from: 0.02, delta: -0.05);
    expect(coalescer.pending, 0);
    coalescer.step(from: 0.02, delta: 1.5);
    expect(coalescer.pending, 1);
  });

  test('after a jump the step starts from the position, not from the jump', () {
    coalescer.step(from: 0.1, delta: 0.05);
    timers.last.fire();
    coalescer.step(from: 0.5, delta: 0.05);
    timers.last.fire();
    expect(commits, [closeTo(0.15, 1e-9), closeTo(0.55, 1e-9)]);
  });

  test('after dispose the pending steps do not jump', () {
    coalescer.step(from: 0.1, delta: 0.05);
    coalescer.dispose();
    timers.last.fire();
    expect(commits, isEmpty);
    expect(coalescer.pending, isNull);
  });

  group('a held key accelerates', () {
    /// Holds the key for [heldFor] and sends a repeat: how far the target
    /// moves.
    double repeatAfter(Duration heldFor, {double delta = 0.01}) {
      final before = coalescer.pending!;
      now += heldFor;
      coalescer.step(from: 0, delta: delta, repeat: true);
      return coalescer.pending! - before;
    }

    test('the step grows with how long the key is held', () {
      coalescer.step(from: 0, delta: 0.001);
      expect(coalescer.pending, closeTo(0.001, 1e-12));
      expect(
        repeatAfter(const Duration(milliseconds: 500), delta: 0.001),
        closeTo(0.001, 1e-12),
      );
      expect(
        repeatAfter(const Duration(milliseconds: 500), delta: 0.001),
        closeTo(0.003, 1e-12),
      );
      expect(
        repeatAfter(const Duration(seconds: 2), delta: 0.001),
        closeTo(0.006, 1e-12),
      );
      expect(
        repeatAfter(const Duration(seconds: 3), delta: 0.001),
        closeTo(0.012, 1e-12),
      );
    });

    test('a new press goes back to the base step', () {
      coalescer.step(from: 0, delta: 0.001);
      repeatAfter(const Duration(seconds: 4), delta: 0.001);
      final before = coalescer.pending!;
      now += const Duration(milliseconds: 100);
      coalescer.step(from: 0, delta: 0.001);
      expect(coalescer.pending! - before, closeTo(0.001, 1e-12));
      // And the repeat right after counts from the new press.
      expect(
        repeatAfter(const Duration(milliseconds: 100), delta: 0.001),
        closeTo(0.001, 1e-12),
      );
    });

    test('a repeat in the other direction starts over', () {
      coalescer.step(from: 0.5, delta: 0.001);
      repeatAfter(const Duration(seconds: 4), delta: 0.001);
      expect(
        repeatAfter(const Duration(seconds: 1), delta: -0.001),
        closeTo(-0.001, 1e-12),
      );
    });

    test('it accelerates but stays a single jump', () {
      coalescer.step(from: 0, delta: 0.001);
      for (var i = 0; i < 40; i++) {
        repeatAfter(const Duration(milliseconds: 50), delta: 0.001);
      }
      // One press, 19 repeats under a second, 21 from 1 s to 2 s.
      expect(commits, isEmpty);
      for (final timer in timers) {
        timer.fire();
      }
      expect(commits, [closeTo(0.001 + 0.019 + 0.063, 1e-9)]);
    });
  });

  test('after a jump a repeat without a press starts from the base step', () {
    coalescer.step(from: 0, delta: 0.001);
    timers.last.fire();
    now += const Duration(seconds: 10);
    coalescer.step(from: 0.5, delta: 0.001, repeat: true);
    expect(coalescer.pending, closeTo(0.501, 1e-12));
  });

  test('the multiplier tiers', () {
    expect(seekStepMultiplier(Duration.zero), 1);
    expect(seekStepMultiplier(const Duration(milliseconds: 999)), 1);
    expect(seekStepMultiplier(const Duration(seconds: 1)), 3);
    expect(seekStepMultiplier(const Duration(seconds: 3)), 6);
    expect(seekStepMultiplier(const Duration(seconds: 6)), 12);
    expect(seekStepMultiplier(const Duration(hours: 1)), 12);
  });
}
