import 'dart:async';

import 'package:amule_player/amule_player.dart';
import 'package:amule_player/src/gateway/error_confirmation.dart';
import 'package:amule_player/src/gateway/playback_reducer.dart';
import 'package:flutter_test/flutter_test.dart';

/// A timer that fires only when the test says so.
class _ManualTimer implements Timer {
  _ManualTimer(this.duration, this.callback);

  final Duration duration;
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
  late PlaybackTracking tracking;
  late ErrorConfirmation confirmation;

  // Like the gateway: every signal goes through the reducer, and the
  // published state tells the countdown whether an error is pending.
  void apply(PlayerSignal signal) {
    tracking = reducePlayback(tracking, signal);
    confirmation.watch(pending: tracking.errorCountdownRuns);
  }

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
    tracking = const PlaybackTracking(
      PreviewPlayback(position: Duration(seconds: 10), playing: true),
    );
    confirmation = ErrorConfirmation(
      onConfirm: () => apply(const ErrorConfirmedSignal()),
      createTimer: (duration, callback) {
        final timer = _ManualTimer(duration, callback);
        timers.add(timer);
        return timer;
      },
    );
  });

  tearDown(() => confirmation.dispose());

  test('an error with no progress for three seconds is published', () {
    apply(const ErrorSignal('vd: decoder error', fatal: false));
    expect(tracking.playback.error, isNull);
    expect(running()?.duration, const Duration(seconds: 3));

    running()!.fire();
    expect(tracking.playback.error, 'vd: decoder error');
    expect(running(), isNull);
  });

  test('a progress stops the countdown, and the error is not published', () {
    apply(const ErrorSignal('vd: decoder error', fatal: false));
    apply(const PositionSignal(Duration(seconds: 11)));
    expect(running(), isNull);
    expect(tracking.playback.error, isNull);
  });

  test('the countdown starts from the first error, not the last', () {
    apply(const ErrorSignal('vd: one', fatal: false));
    final first = running();
    apply(const ErrorSignal('ad: two', fatal: false));
    apply(const PositionSignal(Duration(seconds: 10, milliseconds: 40)));
    expect(running(), same(first));
    expect(timers, hasLength(1));
  });

  test('a new open stops the countdown', () {
    apply(const ErrorSignal('vd: decoder error', fatal: false));
    tracking = PlaybackTracking.opening(
      tracking.playback,
      start: Duration.zero,
    );
    confirmation.watch(pending: tracking.errorCountdownRuns);
    expect(running(), isNull);
  });

  // A stop did not clear the pending error: three seconds later it was
  // published on a stopped player.
  test('a stop stops the countdown, and later errors do not restart it', () {
    apply(const ErrorSignal('vd: decoder error', fatal: false));
    apply(const StopRequestedSignal());
    expect(running(), isNull);
    apply(const ErrorSignal('ffmpeg: tcp: Connection reset', fatal: false));
    expect(running(), isNull);
    expect(tracking.playback.error, isNull);
  });

  // While paused no progress is possible: the error counted only because the
  // person had paused.
  test('paused, the countdown stops, and on resume it starts over', () {
    apply(const ErrorSignal('vd: decoder error', fatal: false));
    final first = running();
    apply(const PlayingSignal(false));
    expect(running(), isNull);
    expect(tracking.playback.error, isNull);

    apply(const PlayingSignal(true));
    final second = running();
    expect(second, isNot(same(first)));
    second!.fire();
    expect(tracking.playback.error, 'vd: decoder error');
  });

  test(
    'an error that arrives while paused does not start until playback resumes',
    () {
      apply(const PlayingSignal(false));
      apply(const ErrorSignal('vd: decoder error', fatal: false));
      expect(running(), isNull);
      // A wait while paused (the missing part) counts as an attempt.
      apply(const BufferingSignal(true));
      expect(running(), isNotNull);
    },
  );

  test('a fatal error does not wait for the countdown', () {
    apply(const ErrorSignal('Failed to open', fatal: true));
    expect(tracking.playback.error, 'Failed to open');
    expect(running(), isNull);
  });

  test('dispose stops the countdown', () {
    apply(const ErrorSignal('vd: decoder error', fatal: false));
    confirmation.dispose();
    expect(running(), isNull);
  });
}
