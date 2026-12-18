import 'dart:async';

import 'playback_reducer.dart';

/// The countdown of a non-fatal error: if it stays pending for [delay],
/// [onConfirm] makes it count (see [reducePlayback]).
///
/// It lives here and not in the reducer because the reducer is pure and time
/// is not; the timer is injected, so a test fires it without waiting.
class ErrorConfirmation {
  ErrorConfirmation({
    required this.onConfirm,
    this.delay = errorConfirmDelay,
    this._createTimer = Timer.new,
  });

  final void Function() onConfirm;
  final Duration delay;
  final Timer Function(Duration, void Function()) _createTimer;

  Timer? _timer;

  /// The gateway calls it at every published state, with
  /// [PlaybackTracking.errorCountdownRuns]. The countdown starts when it
  /// turns true and does not restart while it stays true: the three seconds
  /// count from the first signal, not the last. When it turns false again (a
  /// progress, a new open, a stop, a pause) the countdown stops.
  void watch({required bool pending}) {
    if (!pending) {
      _timer?.cancel();
      _timer = null;
    } else {
      _timer ??= _createTimer(delay, _fire);
    }
  }

  void _fire() {
    _timer = null;
    onConfirm();
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
  }
}
