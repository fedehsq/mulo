import 'package:flutter/widgets.dart';

import 'media3_decisions.dart';

/// The Kotlin player, as the gateway sees it: the pigeon bridge and the
/// platform view behind one seam, so that the gateway's tests run on a fake
/// (`FakeMedia3Bridge`) with no Android.
abstract interface class Media3Bridge {
  /// A new player, paused, with nothing loaded: its id.
  Future<int> create();

  /// Hands [playerId]'s events to [listener]; null stops them.
  void listen(int playerId, Media3BridgeListener? listener);

  /// Prepares [url] from [start], paused. [request] tags every event that
  /// follows, until the next [open] or [seekTo].
  Future<void> open(int playerId, Uri url, Duration start, int request);

  Future<void> seekTo(int playerId, Duration position, int request);

  /// Media3's `playWhenReady`.
  Future<void> setPlaying(int playerId, bool playing);

  /// Stops loading and playing; the player stays for a new [open].
  Future<void> stop(int playerId);

  Future<void> release(int playerId);

  /// The picture of [playerId]: a `SurfaceView` in a platform view.
  Widget buildView(int playerId);
}

/// The Kotlin player's events, each tagged with the request it answers.
abstract interface class Media3BridgeListener {
  /// Once per open, when the file is prepared.
  void onTracks(int request, Media3Tracks tracks);

  /// At every change, and once a second while playing.
  void onState(
    int request,
    Media3State state, {
    required bool playWhenReady,
    required Duration position,
  });

  /// The view has a surface and Media3 has it: the player may start.
  void onSurfaceReady();

  void onVideoSize(int width, int height, double pixelRatio);

  /// A `PlaybackException` and its `errorCode`.
  void onError(int request, int code, String message);
}
