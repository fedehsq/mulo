import 'dart:async';

import 'package:amule_player/amule_player.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../bridges/media3_player.g.dart';
import 'media3_bridge.dart';
import 'media3_decisions.dart';

/// The platform view's type: the Kotlin side registers the same string
/// (`AmuleMedia3Plugin.VIEW_TYPE`).
const media3SurfaceViewType = 'amule_player_media3/surface';

/// A preview player over Android's Media3 (ExoPlayer, tunneled where the
/// device allows), which hands a file it refuses to another player.
///
/// Media3 is tried first on every file. What it cannot play — a video track
/// it does not extract or decode, an audio track it can neither decode nor
/// pass through, a file it cannot seek, a parsing or decoding error before
/// the first frame — is opened again, once, with the gateway `fallback`
/// builds (mpv), at the last requested position, without asking the person:
/// see [decideMedia3]. Media3 is prepared paused and shows nothing before the
/// decision, so a file that falls back flashes no picture and no sound; the
/// published state stays the opening one until the player that keeps the
/// file says otherwise.
///
/// The gateway built by `fallback` exists only once a file falls back: a file
/// Media3 plays never creates it. After a fallback every call goes to it,
/// later [open]s included.
class Media3PreviewGateway implements PreviewPlayerGateway {
  Media3PreviewGateway({
    required this._fallback,
    this._onFallback,
    @visibleForTesting Media3Bridge? testBridge,
  }) : _bridge = testBridge ?? _PigeonMedia3Bridge();

  final PreviewPlayerGateway Function() _fallback;
  final void Function(String reason)? _onFallback;
  final Media3Bridge _bridge;

  final ValueNotifier<PreviewPlayback> _playback = ValueNotifier(
    const PreviewPlayback(),
  );
  PlaybackTracking _tracking = const PlaybackTracking(PreviewPlayback());

  /// What [buildVideo] shows.
  final ValueNotifier<_Picture> _picture = ValueNotifier(const _NoPicture());

  /// The Kotlin player, once created; null again once released.
  int? _playerId;
  Future<int>? _creating;

  /// The mpv gateway, once a file fell back.
  PreviewPlayerGateway? _mpv;

  /// A fallback is releasing Media3 and building mpv.
  bool _fallingBack = false;

  // Grows at every open, stop and dispose: an open or a fallback that finds
  // it changed is over, and goes no further.
  int _generation = 0;

  // Grows at every open and seek sent to Kotlin: an event tagged with an
  // older one answers a request that no longer counts.
  int _request = 0;

  /// The request of the current open: the tracks and errors of an older
  /// open are dropped, those of a seek after it are not.
  int _openRequest = 0;

  /// The current open has been sent to Kotlin.
  bool _opened = false;

  /// The current open has been decided on (kept, fallen back, failed).
  bool _decided = false;
  bool _kept = false;
  bool _readySeen = false;
  bool _playWhenReady = false;

  /// The kept file's view has a surface, and Media3 has it.
  bool _surfaceReady = false;

  /// `stop` was the last call: a `reloadAt` opens the file again, as mpv's
  /// does.
  bool _stopped = false;
  bool _disposed = false;

  Uri? _url;
  PreviewFormat? _format;
  bool _expectsVideo = true;
  Duration _lastRequested = Duration.zero;
  double? _aspectRatio;

  @override
  ValueListenable<PreviewPlayback> get playback => _playback;

  @override
  Future<void> open(
    Uri url, {
    required PreviewFormat format,
    Duration start = Duration.zero,
    bool expectsVideo = true,
  }) async {
    if (_mpv case final mpv?) {
      return mpv.open(
        url,
        format: format,
        start: start,
        expectsVideo: expectsVideo,
      );
    }
    return _open(url, format, start, expectsVideo, const PreviewPlayback());
  }

  /// [from]: the state the opening is published over, as mpv's `open`
  /// (nothing) or its `reloadAt` (what was shown).
  Future<void> _open(
    Uri url,
    PreviewFormat format,
    Duration start,
    bool expectsVideo,
    PreviewPlayback from,
  ) async {
    final generation = ++_generation;
    _stopped = false;
    _url = url;
    _format = format;
    _expectsVideo = expectsVideo;
    _lastRequested = start;
    _opened = false;
    _decided = false;
    _kept = false;
    _readySeen = false;
    _playWhenReady = false;
    _surfaceReady = false;
    _aspectRatio = null;
    _picture.value = const _NoPicture();
    _publishOpening(from, start);
    try {
      final playerId = await _ensurePlayer();
      if (generation != _generation) return;
      final request = ++_request;
      _openRequest = request;
      _opened = true;
      // [_lastRequested], not [start]: a `reloadAt` while the player was
      // being created moved it.
      await _bridge.open(playerId, url, _lastRequested, request);
    } on Object catch (error) {
      if (generation == _generation) {
        _apply(ErrorSignal('media3: $error', fatal: true));
      }
    }
  }

  @override
  Future<void> reloadAt(Duration position) async {
    if (_mpv case final mpv?) return mpv.reloadAt(position);
    // Before an `open` there is nothing to reload.
    final url = _url;
    final format = _format;
    if (url == null || format == null) return;
    // After a `stop` Media3 has nothing loaded: the file opens again from
    // [position], as mpv's reload does. Only seeking would leave the opening
    // state up for good.
    if (_stopped) {
      return _open(url, format, position, _expectsVideo, _tracking.playback);
    }
    _lastRequested = position;
    _publishOpening(_tracking.playback, position);
    final playerId = _playerId;
    // Not sent yet, or falling back: whoever opens next starts from here.
    if (!_opened || _fallingBack || playerId == null) return;
    final request = ++_request;
    try {
      await _bridge.seekTo(playerId, position, request);
    } on Object catch (error) {
      if (request == _request) {
        _apply(ErrorSignal('media3: $error', fatal: true));
      }
    }
  }

  @override
  Future<void> playOrPause() async {
    if (_mpv case final mpv?) return mpv.playOrPause();
    final playerId = _playerId;
    // Before the decision Media3 stays paused, whatever is pressed.
    if (!_kept || playerId == null) return;
    _playWhenReady = !_playWhenReady;
    // Before the surface the wish waits: [_onSurfaceReady] sends it.
    if (_surfaceReady) await _bridge.setPlaying(playerId, _playWhenReady);
  }

  @override
  Future<void> stop() async {
    if (_mpv case final mpv?) return mpv.stop();
    _generation++;
    _request++;
    _opened = false;
    _stopped = true;
    _apply(const StopRequestedSignal());
    final playerId = _playerId;
    if (playerId != null) await _bridge.stop(playerId);
  }

  @override
  Widget buildVideo(BuildContext context) => ValueListenableBuilder(
    valueListenable: _picture,
    builder: (context, picture, _) => switch (picture) {
      _NoPicture() => const SizedBox.expand(),
      _Media3Picture(:final playerId, aspectRatio: null) => _bridge.buildView(
        playerId,
      ),
      _Media3Picture(:final playerId, :final aspectRatio?) => Center(
        child: AspectRatio(
          aspectRatio: aspectRatio,
          child: _bridge.buildView(playerId),
        ),
      ),
      _MpvPicture(:final gateway) => gateway.buildVideo(context),
    },
  );

  @override
  Future<void> dispose() async {
    _disposed = true;
    _generation++;
    _request++;
    final mpv = _mpv;
    _mpv = null;
    await _releasePlayer();
    if (mpv != null) {
      mpv.playback.removeListener(_republishMpv);
      await mpv.dispose();
    }
    _picture.dispose();
    _playback.dispose();
  }

  Future<int> _ensurePlayer() async {
    if (_playerId case final playerId?) return playerId;
    final creating = _creating ??= _bridge.create();
    final playerId = await creating;
    _creating = null;
    // Disposed while Kotlin was creating it: nobody else would release it.
    if (_disposed) {
      await _bridge.release(playerId);
      throw StateError('disposed');
    }
    if (_playerId == null) {
      _playerId = playerId;
      _bridge.listen(playerId, _Events(this));
    }
    return _playerId!;
  }

  Future<void> _releasePlayer() async {
    final playerId = _playerId;
    _playerId = null;
    if (playerId == null) return;
    _bridge.listen(playerId, null);
    try {
      await _bridge.release(playerId);
    } on Object {
      // A bridge that fails (an engine going away) leaves the player to the
      // plugin, which releases it with the engine.
    }
  }

  void _onTracks(int request, Media3Tracks tracks) {
    if (request < _openRequest || _decided || !_opened || _fallingBack) return;
    final decision = decideMedia3(
      TracksReport(tracks, expectsVideo: _expectsVideo),
    );
    _decided = true;
    switch (decision) {
      case Media3Keep():
        _keep(tracks);
      case Media3FallBack(:final reason):
        unawaited(_fallBack(reason));
      case Media3Fail(:final error):
        _apply(ErrorSignal(error, fatal: true));
    }
  }

  void _keep(Media3Tracks tracks) {
    final playerId = _playerId;
    if (playerId == null) return;
    _kept = true;
    if (tracks.duration case final duration?) _apply(DurationSignal(duration));
    // The view only now: before the decision Media3 has no surface to show
    // a frame on, so a file that falls back cannot flash one.
    _picture.value = _Media3Picture(playerId, _aspectRatio);
    // And the start only once Media3 has that surface ([_onSurfaceReady]):
    // tunneled, the video renderer counts as ready without a codec, and the
    // sound would start while the picture waits, then skips to a keyframe.
    _playWhenReady = true;
  }

  void _onSurfaceReady() {
    final playerId = _playerId;
    if (!_kept || _fallingBack || playerId == null) return;
    _surfaceReady = true;
    unawaited(
      _bridge.setPlaying(playerId, _playWhenReady).catchError((Object error) {
        _apply(ErrorSignal('media3: $error', fatal: true));
      }),
    );
  }

  void _onState(
    int request,
    Media3State state, {
    required bool playWhenReady,
    required Duration position,
  }) {
    if (request < _request || _fallingBack) return;
    if (state == Media3State.ready) _readySeen = true;
    // Before the decision the published state stays the opening one.
    if (!_kept) return;
    for (final signal in media3Signals(
      state,
      playWhenReady: playWhenReady,
      position: position,
    )) {
      _apply(signal);
    }
  }

  void _onVideoSize(int width, int height, double pixelRatio) {
    _aspectRatio = videoBoxFor(width, height, pixelRatio);
    if (_picture.value case _Media3Picture(:final playerId)) {
      _picture.value = _Media3Picture(playerId, _aspectRatio);
    }
  }

  void _onError(int request, int code, String message) {
    if (request < _openRequest || !_opened || _fallingBack) return;
    final decision = decideMedia3(
      ErrorReport(code, message, readySeen: _readySeen),
    );
    _decided = true;
    switch (decision) {
      case Media3FallBack(:final reason):
        unawaited(_fallBack(reason));
      case Media3Fail(:final error):
        _apply(ErrorSignal(error, fatal: true));
      case Media3Keep():
        break;
    }
  }

  /// Media3 is released (its connection to the server closes), then mpv
  /// opens the same URL at the last requested position. Nothing is
  /// published here: mpv's own `open` publishes the same opening state.
  Future<void> _fallBack(String reason) async {
    final generation = _generation;
    _fallingBack = true;
    _kept = false;
    _picture.value = const _NoPicture();
    try {
      await _releasePlayer();
      // A stop or a dispose meanwhile: the request is over, mpv opens
      // nothing.
      if (generation != _generation) return;
      _onFallback?.call(reason);
      final mpv = _fallback();
      _mpv = mpv;
      mpv.playback.addListener(_republishMpv);
      _picture.value = _MpvPicture(mpv);
      await mpv.open(
        _url!,
        format: _format!,
        start: _lastRequested,
        expectsVideo: _expectsVideo,
      );
    } finally {
      _fallingBack = false;
    }
  }

  void _republishMpv() {
    if (_mpv case final mpv?) _playback.value = mpv.playback.value;
  }

  /// A file, or the same file from another time, just requested. Media3 has
  /// none of media_kit's stop-then-load noise, so the «requested» stage is
  /// skipped at once.
  void _publishOpening(PreviewPlayback from, Duration start) {
    _publish(PlaybackTracking.opening(from, start: start));
    _apply(const BufferingSignal(true));
  }

  void _apply(PlayerSignal signal) =>
      _publish(reducePlayback(_tracking, signal));

  void _publish(PlaybackTracking tracking) {
    _tracking = tracking;
    _playback.value = tracking.playback;
  }
}

/// What the gateway shows.
sealed class _Picture {
  const _Picture();
}

final class _NoPicture extends _Picture {
  const _NoPicture();
}

final class _Media3Picture extends _Picture {
  const _Media3Picture(this.playerId, this.aspectRatio);
  final int playerId;
  final double? aspectRatio;
}

final class _MpvPicture extends _Picture {
  const _MpvPicture(this.gateway);
  final PreviewPlayerGateway gateway;
}

/// The bridge's events, handed to the gateway.
class _Events implements Media3BridgeListener {
  _Events(this._gateway);
  final Media3PreviewGateway _gateway;

  @override
  void onTracks(int request, Media3Tracks tracks) =>
      _gateway._onTracks(request, tracks);

  @override
  void onState(
    int request,
    Media3State state, {
    required bool playWhenReady,
    required Duration position,
  }) => _gateway._onState(
    request,
    state,
    playWhenReady: playWhenReady,
    position: position,
  );

  @override
  void onSurfaceReady() => _gateway._onSurfaceReady();

  @override
  void onVideoSize(int width, int height, double pixelRatio) =>
      _gateway._onVideoSize(width, height, pixelRatio);

  @override
  void onError(int request, int code, String message) =>
      _gateway._onError(request, code, message);
}

/// The real bridge: pigeon's channels and the platform view.
class _PigeonMedia3Bridge implements Media3Bridge {
  final Media3PlayerHostApi _host = Media3PlayerHostApi();

  @override
  Future<int> create() => _host.create();

  @override
  void listen(int playerId, Media3BridgeListener? listener) =>
      Media3PlayerEvents.setUp(
        listener == null ? null : _PigeonEvents(listener),
        // Suffixed with the player's id: each gateway hears its own player.
        messageChannelSuffix: '$playerId',
      );

  @override
  Future<void> open(int playerId, Uri url, Duration start, int request) =>
      _host.open(playerId, url.toString(), start.inMilliseconds, request);

  @override
  Future<void> seekTo(int playerId, Duration position, int request) =>
      _host.seekTo(playerId, position.inMilliseconds, request);

  @override
  Future<void> setPlaying(int playerId, bool playing) =>
      _host.setPlaying(playerId, playing);

  @override
  Future<void> stop(int playerId) => _host.stop(playerId);

  @override
  Future<void> release(int playerId) => _host.release(playerId);

  @override
  Widget buildView(int playerId) => PlatformViewLink(
    // One view per player: a new player gets a new view.
    key: ValueKey(playerId),
    viewType: media3SurfaceViewType,
    surfaceFactory: (context, controller) => AndroidViewSurface(
      controller: controller as AndroidViewController,
      gestureRecognizers: const {},
      // Touches go to the Flutter controls above it, not to the view.
      hitTestBehavior: PlatformViewHitTestBehavior.transparent,
    ),
    onCreatePlatformView: (params) =>
        // Hybrid Composition, as the mpv surface: the SurfaceView stays a
        // real layer, which is what reaches the video plane.
        PlatformViewsService.initExpensiveAndroidView(
            id: params.id,
            viewType: media3SurfaceViewType,
            layoutDirection: TextDirection.ltr,
            creationParams: playerId,
            creationParamsCodec: const StandardMessageCodec(),
          )
          ..addOnPlatformViewCreatedListener(params.onPlatformViewCreated)
          ..create(),
  );
}

class _PigeonEvents implements Media3PlayerEvents {
  _PigeonEvents(this._listener);
  final Media3BridgeListener _listener;

  @override
  void onTracks(int request, Media3TrackFacts facts) => _listener.onTracks(
    request,
    Media3Tracks(
      hasVideo: facts.hasVideo,
      videoSupported: facts.videoSupported,
      hasAudio: facts.hasAudio,
      audioSupported: facts.audioSupported,
      seekable: facts.seekable,
      duration: switch (facts.durationMs) {
        final ms? => Duration(milliseconds: ms),
        null => null,
      },
    ),
  );

  @override
  void onState(
    int request,
    Media3PlaybackState state,
    bool playWhenReady,
    int positionMs,
  ) => _listener.onState(
    request,
    Media3State.values.byName(state.name),
    playWhenReady: playWhenReady,
    position: Duration(milliseconds: positionMs),
  );

  @override
  void onSurfaceReady() => _listener.onSurfaceReady();

  @override
  void onVideoSize(int width, int height, double pixelRatio) =>
      _listener.onVideoSize(width, height, pixelRatio);

  @override
  void onError(int request, int code, String message) =>
      _listener.onError(request, code, message);
}
