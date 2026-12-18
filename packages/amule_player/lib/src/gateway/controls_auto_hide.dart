import 'dart:async';

import 'package:flutter/foundation.dart';

/// When the controls drawn over the video are shown: they hide after [delay]
/// without a key while the video plays, and stay while something holds them
/// ([hold]: paused, waiting, failed).
///
/// It lives here and not in the widget because time does not live in the UI
/// (the timer guard reads the player's widgets too); the timer is injected,
/// so a test fires it without waiting.
class ControlsAutoHide {
  ControlsAutoHide({this.delay = defaultDelay, this._createTimer = Timer.new});

  /// Enough to read the time and choose the next key.
  static const defaultDelay = Duration(seconds: 4);

  final Duration delay;
  final Timer Function(Duration, void Function()) _createTimer;

  final ValueNotifier<bool> _visible = ValueNotifier(true);
  // Start held: until the widget says the video is playing, nothing hides.
  bool _held = true;
  Timer? _timer;

  /// True when the controls are shown.
  ValueListenable<bool> get visible => _visible;

  /// Held or released: held, they are always shown; released, the countdown
  /// restarts. The widget calls it at every player update, so it acts only
  /// on a change: otherwise every position update would restart the
  /// countdown and it would never run out.
  void hold(bool held) {
    if (held == _held) return;
    _held = held;
    if (held) {
      _timer?.cancel();
      _timer = null;
      _visible.value = true;
    } else if (_visible.value) {
      _restart();
    }
  }

  /// A key while the controls are shown: the countdown restarts. Hidden, it
  /// does nothing, because [reveal] brings them back.
  void nudge() {
    if (_visible.value && !_held) _restart();
  }

  /// A key while the controls are hidden: they come back, and the countdown
  /// restarts.
  void reveal() {
    _visible.value = true;
    if (!_held) _restart();
  }

  void _restart() {
    _timer?.cancel();
    _timer = _createTimer(delay, _hide);
  }

  void _hide() {
    _timer = null;
    if (!_held) _visible.value = false;
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
    _visible.dispose();
  }
}
