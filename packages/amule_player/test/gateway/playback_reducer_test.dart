import 'package:amule_player/amule_player.dart';
import 'package:amule_player/src/gateway/playback_reducer.dart';
import 'package:flutter_test/flutter_test.dart';

PlaybackTracking _run(PlaybackTracking from, List<PlayerSignal> signals) =>
    signals.fold(from, reducePlayback);

void main() {
  const seconds10 = Duration(seconds: 10);
  const minute = Duration(minutes: 1);

  test('an open waits until the first frame, not until the stop', () {
    final opened = PlaybackTracking.opening(
      const PreviewPlayback(),
      start: seconds10,
    );
    expect(opened.playback.waiting, isTrue);
    expect(opened.playback.position, seconds10);

    // media_kit's `stop`: position at zero, buffering false.
    final afterStop = _run(opened, const [
      PositionSignal(Duration.zero),
      BufferingSignal(false),
    ]);
    expect(afterStop.playback.waiting, isTrue);
    expect(afterStop.playback.position, seconds10);

    // The load starts and the first frame arrives.
    final loaded = _run(afterStop, const [
      BufferingSignal(true),
      PositionSignal(seconds10),
      BufferingSignal(false),
    ]);
    expect(loaded.stage, OpeningStage.none);
    expect(loaded.playback.waiting, isFalse);

    // From here on positions go through.
    final playing = reducePlayback(loaded, const PositionSignal(minute));
    expect(playing.playback.position, minute);
  });

  test('a stop\'s zero duration does not clear the known one', () {
    final known = reducePlayback(
      const PlaybackTracking(PreviewPlayback()),
      const DurationSignal(minute),
    );
    expect(known.playback.duration, minute);

    final reloading = PlaybackTracking.opening(
      known.playback,
      start: seconds10,
    );
    expect(
      reducePlayback(
        reloading,
        const DurationSignal(Duration.zero),
      ).playback.duration,
      minute,
    );
    // Outside an open, zero means no file: duration unknown.
    expect(
      reducePlayback(
        known,
        const DurationSignal(Duration.zero),
      ).playback.duration,
      isNull,
    );
  });

  test('paused-for-cache during playback turns the wait on and off', () {
    const idle = PlaybackTracking(PreviewPlayback(playing: true));
    final held = reducePlayback(idle, const BufferingSignal(true));
    expect(held.playback.waiting, isTrue);
    expect(held.stage, OpeningStage.none);
    expect(
      reducePlayback(held, const BufferingSignal(false)).playback.waiting,
      isFalse,
    );
  });

  // The "not here yet" notice stayed on while the video played: what can be
  // seen moving is not a wait, whatever `buffering` says.
  test('a position moving on ends the wait', () {
    const held = PlaybackTracking(
      PreviewPlayback(position: seconds10, playing: true, waiting: true),
    );
    final moving = reducePlayback(
      held,
      const PositionSignal(Duration(seconds: 11)),
    );
    expect(moving.playback.waiting, isFalse);
    expect(moving.playback.position, const Duration(seconds: 11));

    // The same position repeated is not a new frame: the wait stays.
    expect(
      reducePlayback(held, const PositionSignal(seconds10)).playback.waiting,
      isTrue,
    );
  });

  // media_kit delivers `time-pos` and `buffering` with no guaranteed order:
  // the last frame's position arriving after `buffering` true cleared the
  // wait for the whole stall, and the missing-part notice never appeared.
  test('the last frame\'s late position does not end the wait', () {
    const playing = PlaybackTracking(
      PreviewPlayback(position: seconds10, playing: true),
    );
    final stalled = _run(playing, const [
      BufferingSignal(true),
      PositionSignal(Duration(seconds: 10, milliseconds: 40)),
      PositionSignal(Duration(seconds: 10, milliseconds: 80)),
    ]);
    expect(stalled.playback.waiting, isTrue);
    expect(
      stalled.playback.position,
      const Duration(seconds: 10, milliseconds: 80),
    );

    // Frames really move again: past the margin the wait ends.
    final resumed = reducePlayback(
      stalled,
      const PositionSignal(Duration(seconds: 10, milliseconds: 600)),
    );
    expect(resumed.playback.waiting, isFalse);
  });

  test('while opening, a position does not end the wait', () {
    final opened = PlaybackTracking.opening(
      const PreviewPlayback(),
      start: Duration.zero,
    );
    expect(
      reducePlayback(opened, const PositionSignal(minute)).playback.waiting,
      isTrue,
    );
  });

  test('a fatal error ends the wait and stays in the state', () {
    final opened = _run(
      PlaybackTracking.opening(const PreviewPlayback(), start: Duration.zero),
      const [BufferingSignal(true), ErrorSignal('Failed to open', fatal: true)],
    );
    expect(opened.playback.waiting, isFalse);
    expect(opened.playback.opening, isFalse);
    expect(opened.playback.error, 'Failed to open');
    expect(opened.stage, OpeningStage.none);

    // Positions do not clear it: a file that does not open has no frames.
    final later = _run(opened, const [
      PositionSignal(seconds10),
      PositionSignal(minute),
    ]);
    expect(later.playback.error, 'Failed to open');

    // A new open clears it.
    final again = PlaybackTracking.opening(later.playback, start: minute);
    expect(again.playback.error, isNull);
  });

  test('opening lasts until the first frame', () {
    final opened = PlaybackTracking.opening(
      const PreviewPlayback(),
      start: seconds10,
    );
    expect(opened.playback.opening, isTrue);

    // media_kit's `stop` and the start of the load: still opening.
    final loading = _run(opened, const [
      PositionSignal(Duration.zero),
      BufferingSignal(false),
      BufferingSignal(true),
      PositionSignal(Duration(seconds: 12)),
    ]);
    expect(loading.playback.opening, isTrue);

    // The first frame.
    final loaded = reducePlayback(loading, const BufferingSignal(false));
    expect(loaded.playback.opening, isFalse);

    // A stall after the first frame is not an open.
    final stalled = reducePlayback(loaded, const BufferingSignal(true));
    expect(stalled.playback.waiting, isTrue);
    expect(stalled.playback.opening, isFalse);
  });

  // The player's error message stayed over the playing video (Galaxy
  // A15, 2026-11-18): media_kit also sends as errors mpv log lines after which
  // the video plays on.
  group('a non-fatal error', () {
    const playing = PlaybackTracking(
      PreviewPlayback(position: seconds10, playing: true),
    );

    test('stays pending, without touching the published state', () {
      final errored = reducePlayback(
        playing,
        const ErrorSignal('vd: decoder error', fatal: false),
      );
      expect(errored.playback, playing.playback);
      expect(errored.pendingError, 'vd: decoder error');

      // A wait stays as it is, too.
      final stalled = _run(playing, const [
        BufferingSignal(true),
        ErrorSignal('vd: decoder error', fatal: false),
      ]);
      expect(stalled.playback.waiting, isTrue);
      expect(stalled.playback.error, isNull);
    });

    test('followed by a progress is never published', () {
      final moved = _run(playing, const [
        ErrorSignal('vd: decoder error', fatal: false),
        PositionSignal(Duration(seconds: 10, milliseconds: 600)),
        ErrorConfirmedSignal(),
      ]);
      expect(moved.playback.error, isNull);
      expect(moved.pendingError, isNull);
    });

    test('a position a few frames late is not a progress', () {
      final late = _run(playing, const [
        ErrorSignal('vd: decoder error', fatal: false),
        PositionSignal(Duration(seconds: 10, milliseconds: 80)),
        ErrorConfirmedSignal(),
      ]);
      expect(late.playback.error, 'vd: decoder error');
    });

    test('without progress it is published and ends the wait', () {
      final confirmed = _run(playing, const [
        BufferingSignal(true),
        ErrorSignal('vd: decoder error', fatal: false),
        ErrorConfirmedSignal(),
      ]);
      expect(confirmed.playback.error, 'vd: decoder error');
      expect(confirmed.playback.waiting, isFalse);
      expect(confirmed.pendingError, isNull);
    });

    test('once published, frames moving again clear it', () {
      final confirmed = _run(playing, const [
        ErrorSignal('vd: decoder error', fatal: false),
        ErrorConfirmedSignal(),
      ]);
      expect(confirmed.playback.error, 'vd: decoder error');

      final resumed = reducePlayback(
        confirmed,
        const PositionSignal(Duration(seconds: 11)),
      );
      expect(resumed.playback.error, isNull);
    });

    test('does not replace a fatal error', () {
      final fatal = _run(playing, const [
        ErrorSignal('Failed to open', fatal: true),
        ErrorSignal('vd: decoder error', fatal: false),
        PositionSignal(minute),
      ]);
      expect(fatal.playback.error, 'Failed to open');
      expect(fatal.pendingError, isNull);
    });

    // The held read a reload interrupts leaves a late `tcp:`, which arrives
    // when the new open has already started.
    test(
      'a late tcp: after reloadAt ends with no error once frames arrive',
      () {
        final reloading = _run(
          PlaybackTracking.opening(playing.playback, start: minute),
          const [
            BufferingSignal(true),
            ErrorSignal('ffmpeg: tcp: Connection reset by peer', fatal: false),
            BufferingSignal(false),
            ErrorConfirmedSignal(),
          ],
        );
        expect(reloading.playback.error, isNull);
        expect(reloading.playback.waiting, isFalse);
        expect(reloading.playback.opening, isFalse);
      },
    );

    test('a stop clears it, and later ones do not become pending', () {
      final stopped = _run(playing, const [
        ErrorSignal('vd: decoder error', fatal: false),
        StopRequestedSignal(),
        ErrorSignal('ffmpeg: tcp: Connection reset', fatal: false),
        ErrorConfirmedSignal(),
      ]);
      expect(stopped.pendingError, isNull);
      expect(stopped.playback.error, isNull);
    });

    test('the countdown runs only while playing or waiting', () {
      final errored = reducePlayback(
        playing,
        const ErrorSignal('vd: decoder error', fatal: false),
      );
      expect(errored.errorCountdownRuns, isTrue);
      final paused = reducePlayback(errored, const PlayingSignal(false));
      expect(paused.errorCountdownRuns, isFalse);
      expect(paused.pendingError, 'vd: decoder error');
      expect(
        reducePlayback(paused, const BufferingSignal(true)).errorCountdownRuns,
        isTrue,
      );
      expect(playing.errorCountdownRuns, isFalse);
    });

    test('a new open clears it', () {
      final errored = reducePlayback(
        playing,
        const ErrorSignal('vd: decoder error', fatal: false),
      );
      final again = PlaybackTracking.opening(errored.playback, start: minute);
      expect(again.pendingError, isNull);
      expect(
        reducePlayback(again, const ErrorConfirmedSignal()).playback.error,
        isNull,
      );
    });
  });

  test('playing goes through as it arrives', () {
    final state = _run(const PlaybackTracking(PreviewPlayback()), const [
      PlayingSignal(true),
    ]);
    expect(state.playback.playing, isTrue);
  });
}
