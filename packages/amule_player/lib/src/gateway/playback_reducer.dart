import '../models/preview_playback.dart';

/// A value that arrived on one of the player's streams.
sealed class PlayerSignal {
  const PlayerSignal();
}

final class PositionSignal extends PlayerSignal {
  const PositionSignal(this.position);
  final Duration position;
}

final class DurationSignal extends PlayerSignal {
  const DurationSignal(this.duration);
  final Duration duration;
}

final class PlayingSignal extends PlayerSignal {
  const PlayingSignal(this.playing);
  final bool playing;
}

final class BufferingSignal extends PlayerSignal {
  const BufferingSignal(this.buffering);
  final bool buffering;
}

final class ErrorSignal extends PlayerSignal {
  const ErrorSignal(this.error, {required this.fatal});
  final String error;

  /// Fatal: the file could not be opened (mpv's options did not take, `open`
  /// failed) and nothing clears it until the next open. Non-fatal: an mpv log
  /// line at level `error`, which media_kit forwards as an error even while
  /// the video plays on (see [reducePlayback]).
  final bool fatal;
}

/// A non-fatal error has seen no progress for [errorConfirmDelay]: it counts
/// now.
final class ErrorConfirmedSignal extends PlayerSignal {
  const ErrorConfirmedSignal();
}

/// The gateway stopped the player: a pending error no longer counts. Without
/// this, three seconds after the stop the error was published on a stopped
/// player.
final class StopRequestedSignal extends PlayerSignal {
  const StopRequestedSignal();
}

/// How far the opening of a file has got.
enum OpeningStage {
  /// No open in progress: signals pass through as they arrive.
  none,

  /// Opened by us; the player has not started loading it yet.
  requested,

  /// The player has started (`buffering` true): the first `buffering` false
  /// from here on is the first frame.
  loading,
}

/// How far the position must pass the one the wait began at for the wait to
/// count as over.
///
/// media_kit delivers `time-pos` and `buffering` as separate events, with no
/// guaranteed order: after `buffering` true, the position of the last frame
/// shown can arrive late, a few hundredths ahead. Ending the wait at any
/// greater position cleared it for the whole stall, and the missing-part
/// notice never appeared. Half a second is far more than a few late frames,
/// and far less than it takes to notice a notice left on after the video
/// restarted.
const waitingClearsAfter = Duration(milliseconds: 500);

/// How long a non-fatal error waits for progress before it counts.
///
/// A real error leaves the player stuck: three seconds are enough to tell,
/// and short for someone watching a spinner. One that is not (a hardware
/// decoder falling back to software, a damaged frame in a half-downloaded
/// file, a held read a reload interrupts) is followed by frames moving, much
/// sooner.
const errorConfirmDelay = Duration(seconds: 3);

/// The published state, plus the opening stage and the pending error needed
/// to interpret it.
class PlaybackTracking {
  const PlaybackTracking(
    this.playback, {
    this.stage = OpeningStage.none,
    this.waitingFrom,
    this.pendingError,
    this.errorFrom,
  });

  /// A file (or the same file from another time) just requested from the
  /// player.
  PlaybackTracking.opening(PreviewPlayback from, {required Duration start})
    : playback = from.copyWith(
        position: start,
        waiting: true,
        opening: true,
        error: () => null,
      ),
      stage = OpeningStage.requested,
      // While opening, positions do not count: the first frame ends the wait,
      // that is `buffering` false.
      waitingFrom = null,
      // A new open clears every error, the pending one too.
      pendingError = null,
      errorFrom = null;

  final PreviewPlayback playback;
  final OpeningStage stage;

  /// The position the wait began at, while it lasts: positions end it only
  /// when they pass it by [waitingClearsAfter]. Null if the wait did not go
  /// through a `buffering` true: then the published position applies.
  final Duration? waitingFrom;

  /// A non-fatal error that arrived and is not published yet:
  /// [ErrorConfirmedSignal] publishes it, a progress clears it.
  final String? pendingError;

  /// The position at which the current non-fatal error arrived, pending or
  /// already published: a progress is a position that passes it by
  /// [waitingClearsAfter], or the first frame. Null without an error, or with
  /// a fatal error, which no progress clears.
  final Duration? errorFrom;

  /// The [errorConfirmDelay] countdown is running: an error is pending and the
  /// player is trying to move on. While paused no progress is possible, and
  /// the error would count only because the person paused: the countdown
  /// stops, and starts over on resume.
  bool get errorCountdownRuns =>
      pendingError != null && (playback.playing || playback.waiting);
}

/// Applies a player signal to the state.
///
/// media_kit 1.2.6 sends on `stream.error` every mpv log line at level
/// `error` with certain prefixes, and many are not fatal: the video played
/// on, and the error message stayed over the frames until the
/// next reload (Galaxy A15, 2026-11-18). So a non-fatal error is not
/// published at once: it stays pending, [ErrorConfirmedSignal] publishes it
/// (the gateway sends it after [errorConfirmDelay]) and a progress — the
/// position moving on, the first frame — clears it, pending or already
/// published. A fatal error is published at once and stays.
PlaybackTracking reducePlayback(
  PlaybackTracking previous,
  PlayerSignal signal,
) {
  final playback = previous.playback;
  switch (signal) {
    case ErrorSignal(:final error, fatal: true):
      // A file that does not open leaves `buffering` true for good: the error
      // ends the wait, or the UI would show an endless spinner.
      return PlaybackTracking(
        playback.copyWith(waiting: false, opening: false, error: () => error),
      );
    case ErrorSignal(:final error):
      // An error already in progress (fatal, or non-fatal pending or
      // published) stays the one: the three-second countdown starts from the
      // first.
      if (playback.error != null || previous.errorFrom != null) {
        return previous;
      }
      return PlaybackTracking(
        playback,
        stage: previous.stage,
        waitingFrom: previous.waitingFrom,
        pendingError: error,
        errorFrom: playback.position,
      );
    case StopRequestedSignal():
      // [PlaybackTracking.errorFrom] stays: the errors the stopped player still
      // sends do not restart the countdown. The next open resets everything.
      return PlaybackTracking(
        playback,
        stage: previous.stage,
        waitingFrom: previous.waitingFrom,
        errorFrom: previous.errorFrom,
      );
    case ErrorConfirmedSignal():
      final pending = previous.pendingError;
      if (pending == null) return previous;
      // Like a fatal error it ends the wait and the opening, but keeps
      // [PlaybackTracking.errorFrom]: frames moving again clear it.
      return PlaybackTracking(
        playback.copyWith(waiting: false, opening: false, error: () => pending),
        errorFrom: previous.errorFrom,
      );
    default:
      final next = _reduceStream(previous, signal);
      final errorFrom = previous.errorFrom;
      if (errorFrom == null) return next;
      final firstFrame =
          previous.stage != OpeningStage.none &&
          next.stage == OpeningStage.none;
      final advanced =
          signal is PositionSignal &&
          previous.stage == OpeningStage.none &&
          signal.position - errorFrom >= waitingClearsAfter;
      final progress = firstFrame || advanced;
      return PlaybackTracking(
        progress ? next.playback.copyWith(error: () => null) : next.playback,
        stage: next.stage,
        waitingFrom: next.waitingFrom,
        pendingError: progress ? null : previous.pendingError,
        errorFrom: progress ? null : errorFrom,
      );
  }
}

/// Applies a signal from the position, duration, `playing` and `buffering`
/// streams; errors are handled by [reducePlayback].
///
/// While opening, media_kit first does a `stop`, which emits position and
/// duration at zero and `buffering` false, and only then loads the new file.
/// If they went through, the bar would jump back to the start and the wait
/// would vanish before the first frame: so, until the open is done, the
/// position stays the requested one, a zero duration does not clear the
/// known one, and `waiting` drops only on the `buffering` false that follows
/// the load's `buffering` true.
PlaybackTracking _reduceStream(PlaybackTracking previous, PlayerSignal signal) {
  final playback = previous.playback;
  final opening = previous.stage != OpeningStage.none;
  final next = switch (signal) {
    PositionSignal() when opening => previous,
    // A position moving on means frames are moving: the wait is over, even
    // if `buffering` false has not arrived yet (media_kit derives it from two
    // mpv properties, `core-idle` and `paused-for-cache`, which can arrive in
    // any order). But it must move past [waitingClearsAfter]: a shorter step
    // is the late position of the last frame before the stall.
    PositionSignal(:final position) when playback.waiting =>
      position - (previous.waitingFrom ?? playback.position) >=
              waitingClearsAfter
          ? PlaybackTracking(
              playback.copyWith(position: position, waiting: false),
            )
          : PlaybackTracking(
              playback.copyWith(position: position),
              waitingFrom: previous.waitingFrom ?? playback.position,
            ),
    PositionSignal(:final position) => PlaybackTracking(
      playback.copyWith(position: position),
    ),
    // media_kit sets the duration to zero when there is no file: for us it
    // is "unknown".
    DurationSignal(:final duration) when duration > Duration.zero =>
      PlaybackTracking(
        playback.copyWith(duration: () => duration),
        stage: previous.stage,
        waitingFrom: previous.waitingFrom,
      ),
    DurationSignal() =>
      opening
          ? previous
          : PlaybackTracking(
              playback.copyWith(duration: () => null),
              waitingFrom: previous.waitingFrom,
            ),
    PlayingSignal(:final playing) => PlaybackTracking(
      playback.copyWith(playing: playing),
      stage: previous.stage,
      waitingFrom: previous.waitingFrom,
    ),
    // A wait already in progress keeps the position it began at.
    BufferingSignal(buffering: true) => PlaybackTracking(
      playback.copyWith(waiting: true),
      stage: previous.stage == OpeningStage.requested
          ? OpeningStage.loading
          : previous.stage,
      waitingFrom: playback.waiting
          ? previous.waitingFrom ?? playback.position
          : playback.position,
    ),
    // A `buffering` false before the load starts comes from the `stop` or
    // from the previous file.
    BufferingSignal() when previous.stage == OpeningStage.requested => previous,
    BufferingSignal() => PlaybackTracking(playback.copyWith(waiting: false)),
    ErrorSignal() ||
    ErrorConfirmedSignal() ||
    StopRequestedSignal() => previous,
  };
  // The published opening ends with the stage: at the first frame.
  final opened = next.stage != OpeningStage.none;
  return next.playback.opening == opened
      ? next
      : PlaybackTracking(
          next.playback.copyWith(opening: opened),
          stage: next.stage,
          waitingFrom: next.waitingFrom,
        );
}
