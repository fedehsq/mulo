import 'package:amule_player/amule_player.dart';
import 'package:amule_player_media3/src/gateway/media3_decisions.dart';
import 'package:flutter_test/flutter_test.dart';

const _playable = Media3Tracks(
  hasVideo: true,
  videoSupported: true,
  hasAudio: true,
  audioSupported: true,
  seekable: true,
  duration: Duration(minutes: 52),
);

Media3Tracks _with({
  bool hasVideo = true,
  bool videoSupported = true,
  bool hasAudio = true,
  bool audioSupported = true,
  bool seekable = true,
  Duration? duration = const Duration(minutes: 52),
}) => Media3Tracks(
  hasVideo: hasVideo,
  videoSupported: videoSupported,
  hasAudio: hasAudio,
  audioSupported: audioSupported,
  seekable: seekable,
  duration: duration,
);

void main() {
  group('decideMedia3 on the tracks', () {
    test('a playable, seekable video stays on Media3', () {
      expect(
        decideMedia3(const TracksReport(_playable, expectsVideo: true)),
        isA<Media3Keep>(),
      );
    });

    test('a DivX 3 AVI — a video the extractor dropped, so an audio-only '
        'file to Media3 — falls back', () {
      // `AviExtractor` ignores a `DIV3` stream: the file reaches the player
      // with its audio alone, and only the phone's word that it is a video
      // tells.
      expect(
        decideMedia3(TracksReport(_with(hasVideo: false), expectsVideo: true)),
        isA<Media3FallBack>(),
      );
    });

    test('a video track Media3 cannot decode falls back', () {
      expect(
        decideMedia3(
          TracksReport(_with(videoSupported: false), expectsVideo: true),
        ),
        isA<Media3FallBack>(),
      );
    });

    test('an audio file without video stays on Media3', () {
      expect(
        decideMedia3(
          TracksReport(
            _with(hasVideo: false, videoSupported: false),
            expectsVideo: false,
          ),
        ),
        isA<Media3Keep>(),
      );
    });

    test('a DTS-only file on a device without DTS — audio present, not '
        'supported — falls back instead of playing silent', () {
      final decision = decideMedia3(
        TracksReport(_with(audioSupported: false), expectsVideo: true),
      );
      expect(decision, isA<Media3FallBack>());
      expect((decision as Media3FallBack).reason, contains('audio'));
    });

    test('a file with no audio track at all falls back', () {
      expect(
        decideMedia3(
          TracksReport(
            _with(hasAudio: false, audioSupported: false),
            expectsVideo: true,
          ),
        ),
        isA<Media3FallBack>(),
      );
    });

    test('an MKV without cues — unseekable, with a duration — falls back: '
        'Media3 would take every seek to the start', () {
      expect(
        decideMedia3(TracksReport(_with(seekable: false), expectsVideo: true)),
        isA<Media3FallBack>(),
      );
    });

    test('unseekable without a duration stays: there is no bar to seek '
        'with', () {
      expect(
        decideMedia3(
          TracksReport(
            _with(seekable: false, duration: null),
            expectsVideo: true,
          ),
        ),
        isA<Media3Keep>(),
      );
    });
  });

  group('decideMedia3 on an error', () {
    test('parsing, decoding and audio-track errors before the first frame '
        'fall back', () {
      for (final code in [3001, 3999, 4001, 4999, 5001, 5999]) {
        expect(
          decideMedia3(ErrorReport(code, 'x', readySeen: false)),
          isA<Media3FallBack>(),
          reason: '$code',
        );
      }
    });

    test('a 409 playback_stopped (an I/O code) is an error, not a fallback: '
        'mpv would meet the same phone', () {
      // ERROR_CODE_IO_BAD_HTTP_STATUS.
      final decision = decideMedia3(
        const ErrorReport(2004, 'Response code: 409', readySeen: false),
      );
      expect(decision, isA<Media3Fail>());
    });

    test('every other family before the first frame is an error', () {
      for (final code in [1000, 1001, 1003, 2000, 2001, 2007, 2999, 6000]) {
        expect(
          decideMedia3(ErrorReport(code, 'x', readySeen: false)),
          isA<Media3Fail>(),
          reason: '$code',
        );
      }
    });

    test('an error after the first frame is an error, even a decoding '
        'one', () {
      expect(
        decideMedia3(const ErrorReport(4001, 'x', readySeen: true)),
        isA<Media3Fail>(),
      );
    });
  });

  group('media3Signals', () {
    const position = Duration(seconds: 42);

    test('playWhenReady, not isPlaying, drives playing: a rebuffer does not '
        'flip the play/pause icon', () {
      final signals = media3Signals(
        Media3State.buffering,
        playWhenReady: true,
        position: position,
      );
      expect(
        signals.whereType<PlayingSignal>().single.playing,
        isTrue,
        reason: 'buffering while playWhenReady is still playing',
      );
      expect(signals.whereType<BufferingSignal>().single.buffering, isTrue);
    });

    test('ready ends the wait, then publishes playing and the position', () {
      final signals = media3Signals(
        Media3State.ready,
        playWhenReady: false,
        position: position,
      );
      expect(signals.first, isA<BufferingSignal>());
      expect((signals.first as BufferingSignal).buffering, isFalse);
      expect(signals.whereType<PlayingSignal>().single.playing, isFalse);
      expect(signals.whereType<PositionSignal>().single.position, position);
    });

    test('ready, through the reducer, ends an opening at the reported '
        'position', () {
      var tracking = PlaybackTracking.opening(
        const PreviewPlayback(),
        start: position,
      );
      tracking = reducePlayback(tracking, const BufferingSignal(true));
      for (final signal in media3Signals(
        Media3State.ready,
        playWhenReady: true,
        position: position + const Duration(milliseconds: 300),
      )) {
        tracking = reducePlayback(tracking, signal);
      }
      expect(tracking.playback.opening, isFalse);
      expect(tracking.playback.waiting, isFalse);
      expect(tracking.playback.playing, isTrue);
      expect(
        tracking.playback.position,
        position + const Duration(milliseconds: 300),
      );
    });

    test('ended stops playing although playWhenReady stays true', () {
      final signals = media3Signals(
        Media3State.ended,
        playWhenReady: true,
        position: position,
      );
      expect(signals.whereType<PlayingSignal>().single.playing, isFalse);
    });

    test('idle tells nothing', () {
      expect(
        media3Signals(
          Media3State.idle,
          playWhenReady: true,
          position: position,
        ),
        isEmpty,
      );
    });
  });

  group('videoBoxFor', () {
    test('the picture\'s ratio, with its pixel aspect ratio', () {
      expect(videoBoxFor(1920, 1080, 1), closeTo(16 / 9, 1e-9));
      // An anamorphic DVD rip: 720×576 shown at 16:9.
      expect(videoBoxFor(720, 576, 64 / 45), closeTo(16 / 9, 1e-9));
    });

    test('no size yet: no box, the view fills its space', () {
      expect(videoBoxFor(0, 0, 1), isNull);
      expect(videoBoxFor(1920, 0, 1), isNull);
    });

    test('a pixel ratio that is not one counts as square', () {
      expect(videoBoxFor(1280, 720, 0), closeTo(16 / 9, 1e-9));
      expect(videoBoxFor(1280, 720, double.nan), closeTo(16 / 9, 1e-9));
    });
  });
}
