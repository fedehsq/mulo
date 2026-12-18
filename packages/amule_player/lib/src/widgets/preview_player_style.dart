import 'package:flutter/widgets.dart';

/// The player's colours and measures: all from the host app, none by default,
/// because the package has no theme of its own and a value written here would
/// be a second design system.
@immutable
class PreviewPlayerStyle {
  const PreviewPlayerStyle({
    required this.background,
    required this.foreground,
    required this.unavailableTrack,
    required this.availableTrack,
    required this.played,
    required this.thumb,
    required this.waitingIndicator,
    required this.focusedThumb,
    required this.barHeight,
    required this.thumbRadius,
    required this.focusedThumbRadius,
    required this.controlsPadding,
    required this.gap,
    required this.iconSize,
    required this.minTapTarget,
    required this.timeTextStyle,
    required this.errorTextStyle,
    this.controlsScrim,
  });

  final Color background;

  /// The controls' icons and text.
  final Color foreground;
  final Color unavailableTrack;
  final Color availableTrack;
  final Color played;
  final Color thumb;
  final Color waitingIndicator;

  /// The bar's thumb when it has focus, with [focusedThumbRadius]: from a
  /// keyboard or a remote it is the only sign of where the arrows go, and
  /// three metres from the screen Material's highlight cannot be seen.
  final Color focusedThumb;

  final double barHeight;
  final double thumbRadius;

  /// The thumb's radius with focus: larger than [thumbRadius], and the track
  /// is inset by the larger of the two.
  final double focusedThumbRadius;
  final EdgeInsetsGeometry controlsPadding;
  final double gap;
  final double iconSize;

  /// The minimum height of the touch target, for the bar and the buttons.
  final double minTapTarget;
  final TextStyle timeTextStyle;

  /// The text over the video when the player stops with an error.
  final TextStyle errorTextStyle;

  /// Null: the controls sit below the video. A colour: the video takes all
  /// the space, and the controls sit over its bottom, on a gradient to this
  /// colour, and hide after a few seconds of playback without a key. Once
  /// hidden only a key brings them back, not a tap: it is for a screen
  /// watched from afar with a remote, where every line taken from the video
  /// shows.
  final Color? controlsScrim;
}

/// The player's texts, already translated by the host app.
@immutable
class PreviewPlayerLabels {
  const PreviewPlayerLabels({
    required this.play,
    required this.pause,
    required this.waiting,
    required this.seekBar,
    required this.error,
    required this.formatTime,
  });

  final String play;
  final String pause;
  final String waiting;

  /// The bar's label for screen reader users.
  final String seekBar;

  /// Over the video when the player stops with an error: the player's raw
  /// text goes to the log, not to the viewer.
  final String error;
  final String Function(Duration) formatTime;
}
