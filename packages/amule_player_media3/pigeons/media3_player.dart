// Pigeon's input: the contract between the Kotlin player (Media3's ExoPlayer)
// and its gateway. Regenerate from `packages/amule_player_media3/` with
// `fvm dart run pigeon --input pigeons/media3_player.dart`.
// Outside lib/: it is not the package's code, and nobody must import it.
import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/src/bridges/media3_player.g.dart',
    dartPackageName: 'amule_player_media3',
    kotlinOut:
        'android/src/main/kotlin/amule/player/media3/Media3PlayerBridge.g.kt',
    kotlinOptions: KotlinOptions(package: 'amule.player.media3'),
  ),
)
/// Media3's `Player.STATE_*`.
enum Media3PlaybackState { idle, buffering, ready, ended }

/// What Media3 found in a file, once prepared: what the fallback decision
/// reads.
class Media3TrackFacts {
  Media3TrackFacts({
    required this.hasVideo,
    required this.videoSupported,
    required this.hasAudio,
    required this.audioSupported,
    required this.seekable,
    this.durationMs,
  });

  /// A video track was extracted at all: a codec the extractor does not map
  /// (an AVI's `DIV3`) is dropped before this.
  bool hasVideo;

  /// One of them can be decoded (`Tracks.isTypeSupported(video, true)`).
  bool videoSupported;
  bool hasAudio;

  /// One of them can be decoded or passed through: a DTS track on a device
  /// with neither is not.
  bool audioSupported;

  /// False for an MKV without cues, an AVI without `idx1`: every seek would
  /// go back to the start.
  bool seekable;

  /// Null when unknown.
  int? durationMs;
}

/// Dart → Kotlin, one instance for every player.
@HostApi()
abstract class Media3PlayerHostApi {
  /// A new player, paused, with nothing loaded: its id.
  int create();

  /// Prepares [url] from [startMs], paused: nothing plays before
  /// [setPlaying]. [request] tags every event that follows.
  void open(int playerId, String url, int startMs, int request);

  void seekTo(int playerId, int positionMs, int request);

  /// Media3's `playWhenReady`.
  void setPlaying(int playerId, bool playing);

  /// Stops loading and playing; the player stays for a new [open].
  void stop(int playerId);

  /// The player is gone: its view, if still there, shows nothing.
  void release(int playerId);
}

/// Kotlin → Dart, on a channel suffixed with the player's id, so that each
/// gateway hears only its own player.
@FlutterApi()
abstract class Media3PlayerEvents {
  /// Once per [Media3PlayerHostApi.open], when the file is prepared.
  void onTracks(int request, Media3TrackFacts facts);

  /// At every change of state or of `playWhenReady`, and once a second while
  /// playing.
  void onState(
    int request,
    Media3PlaybackState state,
    bool playWhenReady,
    int positionMs,
  );

  /// The player's view has a surface, and Media3 has been given it. The
  /// gateway starts the player only after this: tunneled, the video renderer
  /// counts as ready without a codec, and the sound would start while the
  /// picture waits for a surface and then skips to a keyframe.
  void onSurfaceReady();

  /// The picture's size in pixels and its pixel aspect ratio.
  void onVideoSize(int width, int height, double pixelRatio);

  /// A `PlaybackException`: [code] is its `errorCode`.
  void onError(int request, int code, String message);
}
