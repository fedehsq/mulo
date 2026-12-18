/// The Media3 gateway's decisions: whether a file stays on Media3 or falls
/// back to mpv, what Media3's state means for the shared reducer, and the
/// box the picture is drawn in.
///
/// Pure, and without the bridge: the gateway applies what these functions
/// return (see `docs/plans/tv_video_plane.md`, section 11).
library;

import 'package:amule_player/amule_player.dart';
import 'package:flutter/foundation.dart';

/// Media3's `Player.STATE_*`.
enum Media3State { idle, buffering, ready, ended }

/// What Media3 found in a file once it was prepared.
@immutable
class Media3Tracks {
  const Media3Tracks({
    required this.hasVideo,
    required this.videoSupported,
    required this.hasAudio,
    required this.audioSupported,
    required this.seekable,
    this.duration,
  });

  /// A video track was extracted at all. A codec the extractor does not map
  /// (an AVI's `DIV3`) is dropped before Media3's `Tracks`: the file then
  /// looks like an audio file, and only [Media3Report]'s `expectsVideo` can
  /// tell.
  final bool hasVideo;

  /// One of the video tracks can be decoded.
  final bool videoSupported;
  final bool hasAudio;

  /// One of the audio tracks can be decoded or passed through. A DTS track
  /// on a device with neither is extracted but not supported: Media3 would
  /// play the picture with no sound and no error.
  final bool audioSupported;

  /// False for an MKV without cues, an AVI without `idx1`: Media3 would take
  /// every seek back to the start, where mpv seeks.
  final bool seekable;

  /// Null when unknown.
  final Duration? duration;
}

/// What Media3 reported, for [decideMedia3].
sealed class Media3Report {
  const Media3Report();
}

/// The file is prepared: its tracks.
final class TracksReport extends Media3Report {
  const TracksReport(this.tracks, {required this.expectsVideo});
  final Media3Tracks tracks;

  /// Whether the file is a video, as its source says (`PhoneFile.kind`).
  final bool expectsVideo;
}

/// A `PlaybackException`.
final class ErrorReport extends Media3Report {
  const ErrorReport(this.code, this.message, {required this.readySeen});

  /// Its `errorCode`.
  final int code;
  final String message;

  /// Media3 had reached `STATE_READY` once since the file was opened.
  final bool readySeen;
}

/// What to do with the file.
sealed class Media3Decision {
  const Media3Decision();
}

/// Media3 plays it.
final class Media3Keep extends Media3Decision {
  const Media3Keep();
}

/// mpv plays it, from the last requested position: [reason] goes to the log
/// only.
final class Media3FallBack extends Media3Decision {
  const Media3FallBack(this.reason);
  final String reason;
}

/// An error, as mpv's own would be: mpv would meet the same phone, or the
/// file already played.
final class Media3Fail extends Media3Decision {
  const Media3Fail(this.error);
  final String error;
}

/// Media3's error families that mean «this file is not for Media3»:
/// parsing (`ERROR_CODE_PARSING_*`, 3000–3999), decoding (4000–4999) and the
/// audio track (5000–5999). Ranges of Media3's public, stable error codes,
/// not a list of codecs. I/O (2000–2999: the phone unreachable, `409
/// playback_stopped`, cleartext refused), the unspecified, remote and timeout
/// codes (1000–1999) and the rest are not: mpv would meet the same.
bool _refusesFile(int code) => code >= 3000 && code < 6000;

/// Whether the file stays on Media3, decided by trying it, never by a list
/// of codecs or extensions.
///
/// - Tracks: a video file without a playable video track, any file without a
///   playable audio track (a truly silent video loses the plane, nothing
///   else), or a file that cannot seek but has a duration fall back; the rest
///   stays.
/// - An error before the first `STATE_READY` in a family that refuses the
///   file falls back; any other error, or one after the first `READY`, is an
///   error.
///
/// A selected text track does not fall back: mpv draws no subtitle on the
/// TV either (B0, section 12 of the plan).
Media3Decision decideMedia3(Media3Report report) => switch (report) {
  TracksReport(:final tracks, :final expectsVideo)
      when expectsVideo && !(tracks.hasVideo && tracks.videoSupported) =>
    const Media3FallBack('no playable video track'),
  TracksReport(:final tracks)
      when !(tracks.hasAudio && tracks.audioSupported) =>
    const Media3FallBack('no playable audio track'),
  TracksReport(:final tracks)
      when !tracks.seekable && tracks.duration != null =>
    const Media3FallBack('not seekable'),
  TracksReport() => const Media3Keep(),
  ErrorReport(:final code, :final message, readySeen: false)
      when _refusesFile(code) =>
    Media3FallBack('error $code before the first frame: $message'),
  ErrorReport(:final code, :final message) => Media3Fail(
    'media3 error $code: $message',
  ),
};

/// Media3's state, for the shared reducer (`reducePlayback`).
///
/// [playWhenReady] drives `playing`, not Media3's `isPlaying`, which is false
/// while buffering: it would flip the play/pause icon and hold the controls
/// at every rebuffer. The position goes before `buffering` true, so that a
/// wait begins at the position Media3 reports.
List<PlayerSignal> media3Signals(
  Media3State state, {
  required bool playWhenReady,
  required Duration position,
}) => switch (state) {
  // After `stop` or an error: nothing to tell the reducer that the gateway
  // has not already told it.
  Media3State.idle => const [],
  Media3State.buffering => [
    PlayingSignal(playWhenReady),
    PositionSignal(position),
    const BufferingSignal(true),
  ],
  // The first `buffering` false after a request ends the opening; the
  // position then counts.
  Media3State.ready => [
    const BufferingSignal(false),
    PlayingSignal(playWhenReady),
    PositionSignal(position),
  ],
  Media3State.ended => [
    const BufferingSignal(false),
    const PlayingSignal(false),
    PositionSignal(position),
  ],
};

/// The aspect ratio the picture is drawn in: [width] × [height] pixels with
/// a pixel aspect ratio of [pixelRatio]. Null when the size is not known
/// yet (or not a size): the view then fills its space.
///
/// Media3 scales the decoder's output to fill its surface, where mpv
/// letterboxes inside it: without the box a 2.35:1 film is stretched to the
/// screen.
double? videoBoxFor(int width, int height, double pixelRatio) {
  if (width <= 0 || height <= 0) return null;
  final ratio = pixelRatio.isFinite && pixelRatio > 0 ? pixelRatio : 1.0;
  return width * ratio / height;
}
