import 'dart:async';

/// Gathers the keyboard's (or the remote's) steps into a single jump.
///
/// Every jump is a `reloadAt`, that is a new connection: holding an arrow
/// down sends a repeat about every fifty milliseconds, and the phone's
/// server, which keeps a limited number of streams per client, would close
/// the oldest at every reload. Here each step moves only the target, and the
/// jump goes out once, when the keys have been quiet for [delay].
///
/// A held key accelerates: each repeat is the base step times
/// [seekStepMultiplier] of how long the key has been down.
///
/// It lives here and not in the widget because time does not live in the UI
/// (the timer guard reads the player's widgets too); the timer and the clock
/// are injected, so a test moves them without waiting.
class SeekCoalescer {
  SeekCoalescer({
    required this.onCommit,
    this.delay = defaultDelay,
    this._createTimer = Timer.new,
    Duration Function()? elapsed,
  }) : _elapsed = elapsed ?? _stopwatch();

  /// A monotonic clock: the system time can jump (NTP, time zone), and a
  /// press measured on it could last hours, or less than zero.
  static Duration Function() _stopwatch() {
    final stopwatch = Stopwatch()..start();
    return () => stopwatch.elapsed;
  }

  /// Longer than the delay before a held key's first repeat (about half a
  /// second on Android and the desktops): so a held arrow is one jump, not
  /// one at the press and one at the release.
  static const defaultDelay = Duration(milliseconds: 600);

  /// Receives the target, as a fraction of the duration (0..1), not yet
  /// snapped into a downloaded stretch.
  final void Function(double target) onCommit;
  final Duration delay;
  final Timer Function(Duration, void Function()) _createTimer;

  /// The time elapsed since an arbitrary origin, never going backwards.
  final Duration Function() _elapsed;

  double? _pending;
  Timer? _timer;

  /// When the current press began, and in which direction: a repeat in the
  /// other direction is another key, and starts over.
  Duration? _holdStart;
  double _holdDirection = 0;

  /// The target of the steps not yet jumped to, or null.
  double? get pending => _pending;

  /// A step of [delta] from [from], or from the target if steps are already
  /// pending: the accumulation is what lets a held key jump over a gap.
  ///
  /// [repeat]: a repeat of a held key, worth [delta] multiplied by how long
  /// the key has been down; a new press (or a screen reader's step) is worth
  /// [delta] and restarts the count.
  void step({
    required double from,
    required double delta,
    bool repeat = false,
  }) {
    final now = _elapsed();
    final direction = delta.sign;
    final holdStart = _holdStart;
    var multiplier = 1;
    if (repeat && holdStart != null && direction == _holdDirection) {
      multiplier = seekStepMultiplier(now - holdStart);
    } else {
      _holdStart = now;
      _holdDirection = direction;
    }
    _pending = ((_pending ?? from) + delta * multiplier).clamp(0.0, 1.0);
    _timer?.cancel();
    _timer = _createTimer(delay, _commit);
  }

  void _commit() {
    final target = _pending;
    _pending = null;
    _timer = null;
    // After a jump, a repeat without a press of its own (the focus arrived
    // with the key already down) starts from the base step, not from an old
    // press that would be worth the highest tier.
    _holdStart = null;
    if (target != null) onCommit(target);
  }

  /// Drops the pending steps: an unmounted widget jumps no more.
  void dispose() {
    _timer?.cancel();
    _timer = null;
    _pending = null;
    _holdStart = null;
  }
}

/// How long a key has been held, and by how much the base step is multiplied
/// from then on. With the view's ten-second step: 10 s in the first second,
/// then 30 s, then one minute, then two. Repeats arrive about twenty a
/// second, so holding the key crosses a two-hour film in under ten seconds,
/// and the first second stays fine enough to look for a nearby scene.
const seekAccelerationTiers = <({Duration heldFor, int multiplier})>[
  (heldFor: Duration(seconds: 1), multiplier: 3),
  (heldFor: Duration(seconds: 3), multiplier: 6),
  (heldFor: Duration(seconds: 6), multiplier: 12),
];

/// The step multiplier for a key held for [heldFor]: the highest of the
/// [seekAccelerationTiers] already reached, 1 before the first.
int seekStepMultiplier(Duration heldFor) {
  var multiplier = 1;
  for (final tier in seekAccelerationTiers) {
    if (heldFor >= tier.heldFor) multiplier = tier.multiplier;
  }
  return multiplier;
}
