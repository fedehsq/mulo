import 'package:flutter/foundation.dart';

/// The playback state, as the UI sees it.
@immutable
class PreviewPlayback {
  const PreviewPlayback({
    this.position = Duration.zero,
    this.duration,
    this.playing = false,
    this.waiting = false,
    this.opening = false,
    this.error,
  });

  final Duration position;

  /// Null until the player knows it: the bar cannot be dragged then, because
  /// a fraction without a duration is not a point in time.
  final Duration? duration;

  final bool playing;

  /// The player is waiting for data: it is opening the file, or a read is
  /// held on a stretch that has not arrived yet.
  final bool waiting;

  /// The player is opening the file (an `open` or a `reloadAt`) and the first
  /// frame is not there yet. In this phase mpv reads ahead, and its read can
  /// already stop on the gap after the requested point: whoever watches held
  /// reads must know, because the point that will be shown is on disk.
  final bool opening;

  /// The player's raw text, for the log: the UI shows a text of its own.
  final String? error;

  /// Fields that can go back to null are passed as a function, because a
  /// plain `null` would mean "leave it as it was".
  PreviewPlayback copyWith({
    Duration? position,
    ValueGetter<Duration?>? duration,
    bool? playing,
    bool? waiting,
    bool? opening,
    ValueGetter<String?>? error,
  }) => PreviewPlayback(
    position: position ?? this.position,
    duration: duration != null ? duration() : this.duration,
    playing: playing ?? this.playing,
    waiting: waiting ?? this.waiting,
    opening: opening ?? this.opening,
    error: error != null ? error() : this.error,
  );

  @override
  bool operator ==(Object other) =>
      other is PreviewPlayback &&
      other.position == position &&
      other.duration == duration &&
      other.playing == playing &&
      other.waiting == waiting &&
      other.opening == opening &&
      other.error == error;

  @override
  int get hashCode =>
      Object.hash(position, duration, playing, waiting, opening, error);

  @override
  String toString() =>
      'PreviewPlayback(position: $position, duration: $duration, '
      'playing: $playing, waiting: $waiting, opening: $opening, '
      'error: $error)';
}
