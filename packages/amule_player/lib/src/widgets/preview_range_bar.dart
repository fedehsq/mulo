import 'dart:math' as math;

import 'package:flutter/services.dart'
    show
        HardwareKeyboard,
        KeyDownEvent,
        KeyEvent,
        KeyRepeatEvent,
        LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../gateway/seek_coalescer.dart';
import '../models/preview_range.dart';
import 'preview_player_style.dart';
import 'snap_to_available.dart';

/// The preview's bar: the track, the stretches already downloaded, the part
/// played and the thumb.
///
/// A tap or the end of a drag calls [onSeek] with a point inside a downloaded
/// stretch ([snapToAvailable]): starting from a missing stretch would only
/// get an error from the server. Without [onSeek] the bar only shows.
///
/// With [keyStep] the bar also takes focus, and the left/right arrows (or the
/// remote's rewind/fast-forward keys) move it by a step, longer the longer
/// the key stays down; close steps, or a held key, add up to a single jump
/// ([SeekCoalescer]), which goes the same way as a tap.
class PreviewRangeBar extends StatefulWidget {
  const PreviewRangeBar({
    super.key,
    required this.position,
    required this.available,
    required this.style,
    this.onSeek,
    this.semanticLabel,
    this.keyStep,
    this.autofocus = false,
    this.testSeekClock,
  });

  /// The played position, as a fraction of the duration (0..1).
  final double position;
  final List<PreviewRange> available;
  final PreviewPlayerStyle style;
  final ValueChanged<double>? onSeek;
  final String? semanticLabel;

  /// How far a key press moves it, as a fraction of the duration (a held
  /// key's repeats are worth a multiple of it, [seekStepMultiplier]); null:
  /// keys move nothing and the bar takes no focus.
  final double? keyStep;
  final bool autofocus;

  /// For tests only: the clock that times a held key, instead of the
  /// system's monotonic one, which the tests' fake time does not move.
  /// Production code does not pass it (guarded).
  final Duration Function()? testSeekClock;

  @override
  State<PreviewRangeBar> createState() => _PreviewRangeBarState();
}

class _PreviewRangeBarState extends State<PreviewRangeBar> {
  /// Where the finger is during a drag: the thumb follows it, and the jump
  /// happens only at release, so as not to reload the file at every frame.
  double? _dragFraction;

  late final _keySeeks = SeekCoalescer(
    onCommit: (target) {
      setState(() {});
      _seek(target);
    },
    elapsed: widget.testSeekClock,
  );
  bool _focused = false;

  @override
  void dispose() {
    _keySeeks.dispose();
    super.dispose();
  }

  void _step(double direction, {bool repeat = false}) {
    final step = widget.keyStep;
    if (step == null) return;
    setState(
      () => _keySeeks.step(
        from: widget.position.clamp(0.0, 1.0),
        delta: direction * step,
        repeat: repeat,
      ),
    );
  }

  double _fractionAt(double dx, double width) {
    final inset = _trackInset(widget.style);
    final track = width - 2 * inset;
    if (track <= 0) return 0;
    return ((dx - inset) / track).clamp(0.0, 1.0);
  }

  void _seek(double fraction) {
    final target = snapToAvailable(fraction, widget.available);
    if (target != null) widget.onSeek?.call(target);
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.style;
    final onSeek = widget.onSeek;
    final keys = onSeek != null && widget.keyStep != null;
    final bar = Semantics(
      label: widget.semanticLabel,
      slider: true,
      // The screen reader (TalkBack, on the TV too, VoiceOver) moves the bar
      // like the arrows: the same steps, the same single jump after the
      // pause. No `increasedValue`/`decreasedValue`: a value to read would be
      // a written time, and the player gets its time texts only from the
      // view.
      onIncrease: keys ? () => _step(1) : null,
      onDecrease: keys ? () => _step(-1) : null,
      child: SizedBox(
        height: style.minTapTarget,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final paint = CustomPaint(
              size: Size(width, style.minTapTarget),
              painter: _RangeBarPainter(
                position:
                    _dragFraction ??
                    _keySeeks.pending ??
                    widget.position.clamp(0.0, 1.0),
                available: widget.available,
                style: style,
                focused: keys && _focused,
              ),
            );
            if (onSeek == null) return paint;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (details) =>
                  _seek(_fractionAt(details.localPosition.dx, width)),
              onHorizontalDragStart: (details) => setState(
                () => _dragFraction = _fractionAt(
                  details.localPosition.dx,
                  width,
                ),
              ),
              onHorizontalDragUpdate: (details) => setState(
                () => _dragFraction = _fractionAt(
                  details.localPosition.dx,
                  width,
                ),
              ),
              onHorizontalDragEnd: (_) {
                final fraction = _dragFraction;
                setState(() => _dragFraction = null);
                if (fraction != null) _seek(fraction);
              },
              onHorizontalDragCancel: () =>
                  setState(() => _dragFraction = null),
              child: paint,
            );
          },
        ),
      ),
    );
    return FocusableActionDetector(
      enabled: keys,
      autofocus: widget.autofocus,
      onFocusChange: (focused) => setState(() => _focused = focused),
      shortcuts: _seekShortcuts,
      actions: {
        _StepIntent: CallbackAction<_StepIntent>(
          onInvoke: (intent) => _step(intent.direction, repeat: intent.repeat),
        ),
      },
      child: bar,
    );
  }
}

/// The up and down arrows stay with focus navigation: they lead to
/// play/pause and out of the player.
///
/// The press and its repeats are two different intents: the press is what
/// restarts the acceleration, so releasing the key and pressing it again
/// goes back to the base step.
const _seekShortcuts = <ShortcutActivator, Intent>{
  _KeyActivator(LogicalKeyboardKey.arrowLeft): _StepIntent(-1),
  _KeyActivator(LogicalKeyboardKey.arrowRight): _StepIntent(1),
  _KeyActivator(LogicalKeyboardKey.mediaRewind): _StepIntent(-1),
  _KeyActivator(LogicalKeyboardKey.mediaFastForward): _StepIntent(1),
  _KeyActivator(LogicalKeyboardKey.arrowLeft, repeat: true): _StepIntent(
    -1,
    repeat: true,
  ),
  _KeyActivator(LogicalKeyboardKey.arrowRight, repeat: true): _StepIntent(
    1,
    repeat: true,
  ),
  _KeyActivator(LogicalKeyboardKey.mediaRewind, repeat: true): _StepIntent(
    -1,
    repeat: true,
  ),
  _KeyActivator(LogicalKeyboardKey.mediaFastForward, repeat: true): _StepIntent(
    1,
    repeat: true,
  ),
};

/// A key without modifiers, on the press only or on its repeats only:
/// `SingleActivator` accepts both together or the press alone, and does not
/// say which one arrived.
class _KeyActivator extends ShortcutActivator {
  const _KeyActivator(this.key, {this.repeat = false});

  final LogicalKeyboardKey key;
  final bool repeat;

  @override
  Iterable<LogicalKeyboardKey> get triggers => [key];

  @override
  bool accepts(KeyEvent event, HardwareKeyboard state) =>
      event.logicalKey == key &&
      (repeat ? event is KeyRepeatEvent : event is KeyDownEvent) &&
      !state.isShiftPressed &&
      !state.isControlPressed &&
      !state.isAltPressed &&
      !state.isMetaPressed;

  @override
  String debugDescribeKeys() => '${key.debugName}${repeat ? ' (repeat)' : ''}';
}

class _StepIntent extends Intent {
  const _StepIntent(this.direction, {this.repeat = false});

  /// -1 back, 1 forward.
  final double direction;

  /// The repeat of a held key.
  final bool repeat;
}

/// How far the track is inset on both sides: the larger thumb radius, so the
/// thumb at either end stays inside the area even when it has focus.
double _trackInset(PreviewPlayerStyle style) =>
    math.max(style.thumbRadius, style.focusedThumbRadius);

class _RangeBarPainter extends CustomPainter {
  _RangeBarPainter({
    required this.position,
    required this.available,
    required this.style,
    required this.focused,
  });

  final double position;
  final List<PreviewRange> available;
  final PreviewPlayerStyle style;
  final bool focused;

  @override
  void paint(Canvas canvas, Size size) {
    // The track is inset by the thumb's radius on both sides, so the thumb at
    // either end stays inside the area: `_fractionAt` uses the same inset.
    final inset = _trackInset(style);
    final track = size.width - 2 * inset;
    if (track <= 0) return;
    final centerY = size.height / 2;
    final radius = Radius.circular(style.barHeight / 2);

    void segment(double from, double to, Color color) {
      final left = inset + from.clamp(0.0, 1.0) * track;
      final right = inset + to.clamp(0.0, 1.0) * track;
      if (right <= left) return;
      canvas.drawRRect(
        RRect.fromLTRBR(
          left,
          centerY - style.barHeight / 2,
          right,
          centerY + style.barHeight / 2,
          radius,
        ),
        Paint()..color = color,
      );
    }

    segment(0, 1, style.unavailableTrack);
    for (final range in available) {
      segment(range.start, range.end, style.availableTrack);
    }
    // The played part only over the stretches on disk: painted up to the
    // position, it would cover the gaps and the bar would say the whole file
    // is there.
    for (final range in available) {
      segment(
        range.start,
        range.end < position ? range.end : position,
        style.played,
      );
    }
    // Focus shows on the thumb, larger and in its own colour, not with a
    // ring: a border around the bar looked like a circle on the line on the
    // TV, and covered the controls below (Fire TV, 2026-11-17).
    canvas.drawCircle(
      Offset(inset + position * track, centerY),
      focused ? style.focusedThumbRadius : style.thumbRadius,
      Paint()..color = focused ? style.focusedThumb : style.thumb,
    );
  }

  @override
  bool shouldRepaint(_RangeBarPainter oldDelegate) =>
      oldDelegate.position != position ||
      oldDelegate.available != available ||
      oldDelegate.style != style ||
      oldDelegate.focused != focused;
}
