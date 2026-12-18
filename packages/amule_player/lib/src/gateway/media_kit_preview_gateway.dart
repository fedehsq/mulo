import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../bridges/player_surface.g.dart';
import '../models/preview_format.dart';
import '../models/preview_playback.dart';
import 'error_confirmation.dart';
import 'mpv_options.dart';
import 'playback_reducer.dart';
import 'preview_load.dart';
import 'preview_player_gateway.dart';
import 'surface_output.dart';

/// Loads the player's native libraries. Call it once, at startup, before
/// building a [MediaKitPreviewGateway].
///
/// It lives here so that `package:media_kit` is imported only inside this
/// package.
Future<void> initializePreviewPlayer() async => MediaKit.ensureInitialized();

/// Where the player draws the video.
enum PreviewVideoOutput {
  /// media_kit_video's `VideoController`: a Flutter texture, composed with
  /// the rest of the frame. Every platform; the default.
  texture,

  /// Android only: a `SurfaceView` in a platform view (Hybrid Composition),
  /// with the content's frame rate voted on it. SurfaceFlinger shows mpv's
  /// frames without waiting for a Flutter frame: on a TCL Google TV a
  /// 23.976 fps file went from an irregular cadence to the best 50 Hz allows
  /// (2026-12-06). The vote may move a TV to the content's rate; that TCL
  /// did once (a 3:2 at 60 Hz) and then no longer (see
  /// `docs/plans/tv_video_plane.md`, section 9). Chosen by the composition root of an
  /// app that runs on Android only, never by a question about the platform.
  surface,
}

/// The platform view's type: the Kotlin side registers the same string
/// (`AmulePlayerPlugin.VIEW_TYPE`).
const playerSurfaceViewType = 'amule_player/surface';

/// The real player: a media_kit `Player` (libmpv + FFmpeg), drawing on a
/// `VideoController`'s texture or on an Android surface ([output]).
class MediaKitPreviewGateway implements PreviewPlayerGateway {
  MediaKitPreviewGateway({this.output = PreviewVideoOutput.texture})
    : _player = Player() {
    switch (output) {
      case PreviewVideoOutput.texture:
        _video = VideoController(_player);
      case PreviewVideoOutput.surface:
        // No `VideoController`: it would make a texture of its own. What it
        // sets on mpv is set here instead (`surfaceOutputSetup`), before the
        // first load, in the same queue.
        unawaited(_loads.run(() => _setAll(surfaceOutputSetup)));
        // Every load reports the file's rate (a reload the same one): the
        // vote is decided by `reduceSurface`, once per surface and rate.
        unawaited(
          _native.observeProperty('container-fps', (value) async {
            // Not awaited: media_kit waits for this callback before handling
            // its next event, and the queue may be waiting on media_kit.
            unawaited(_surfaceEvent(ContentRateChanged(value)));
          }),
        );
    }
    // Before opening each file, after mpv has read media_kit's playlist:
    // references are closed again for the real file (see `_load`). The
    // `on_load` hook runs before the demuxer opens, and media_kit waits for
    // it before letting mpv go on.
    _native.onLoadHooks.add(
      () => _native.setProperty(
        'access-references',
        'no',
        waitForInitialization: false,
      ),
    );
    final stream = _player.stream;
    _subscriptions = [
      stream.position.listen((value) => _apply(PositionSignal(value))),
      stream.duration.listen((value) => _apply(DurationSignal(value))),
      stream.playing.listen((value) => _apply(PlayingSignal(value))),
      stream.buffering.listen((value) => _apply(BufferingSignal(value))),
      // Non-fatal: media_kit also sends us mpv log lines after which the
      // video plays on (see `reducePlayback`).
      stream.error.listen((value) => _apply(ErrorSignal(value, fatal: false))),
    ];
  }

  final PreviewVideoOutput output;
  final Player _player;

  /// The texture output's controller; null with the surface output.
  VideoController? _video;

  /// The surface output's state, changed only inside [_loads].
  SurfaceLink _surfaceLink = const SurfaceLink();
  final PlayerSurfaceHostApi _surfaceHost = PlayerSurfaceHostApi();

  /// The last `setKeepScreenOn` sent (see [keepScreenOnCall]).
  (int, bool)? _screenOnSent;

  /// The platform views this gateway listens to, by id.
  final Set<int> _surfaceViews = {};
  late final List<StreamSubscription<Object?>> _subscriptions;
  final ValueNotifier<PreviewPlayback> _playback = ValueNotifier(
    const PreviewPlayback(),
  );
  PlaybackTracking _tracking = const PlaybackTracking(PreviewPlayback());
  late final ErrorConfirmation _errorConfirmation = ErrorConfirmation(
    onConfirm: () => _apply(const ErrorConfirmedSignal()),
  );
  Uri? _url;
  PreviewFormat? _format;

  // Grows at every open, reloadAt, stop and dispose: a load in flight that
  // finds it changed has been superseded, and opens nothing (see
  // `loadPreview`).
  int _generation = 0;

  // One load at a time: see [LoadQueue]. The surface output's property
  // changes go through the same queue, so that an attach or a detach never
  // falls between a load's options and its open, and every surface event is
  // applied in the order it arrived.
  final LoadQueue _loads = LoadQueue();

  @override
  ValueListenable<PreviewPlayback> get playback => _playback;

  @override
  Future<void> open(
    Uri url, {
    required PreviewFormat format,
    Duration start = Duration.zero,
    // Ignored: mpv plays whatever tracks it finds.
    bool expectsVideo = true,
  }) async {
    _url = url;
    _format = format;
    _publish(PlaybackTracking.opening(const PreviewPlayback(), start: start));
    await _load(url, format, start);
  }

  @override
  Future<void> reloadAt(Duration position) async {
    final url = _url;
    final format = _format;
    // Before an `open` there is nothing to reload.
    if (url == null || format == null) return;
    _publish(PlaybackTracking.opening(_tracking.playback, start: position));
    await _load(url, format, position);
  }

  @override
  Future<void> playOrPause() => _player.playOrPause();

  @override
  Future<void> stop() {
    _generation++;
    _apply(const StopRequestedSignal());
    return _player.stop();
  }

  @override
  Widget buildVideo(BuildContext context) => switch (_video) {
    final video? => Video(
      controller: video,
      // Null: no media_kit controls, `PreviewPlayerView` draws its own.
      // (`NoVideoControls` is null, but it is declared without a type.)
      controls: null,
      fill: Colors.transparent,
    ),
    null => PlatformViewLink(
      viewType: playerSurfaceViewType,
      surfaceFactory: (context, controller) => AndroidViewSurface(
        controller: controller as AndroidViewController,
        gestureRecognizers: const {},
        // Touches go to the Flutter controls above it, not to the view.
        hitTestBehavior: PlatformViewHitTestBehavior.transparent,
      ),
      onCreatePlatformView: (params) {
        _listenToSurface(params.id);
        // Hybrid Composition chosen, not fallen back to: the SurfaceView
        // stays a real layer of SurfaceFlinger, which is the whole point.
        return PlatformViewsService.initExpensiveAndroidView(
            id: params.id,
            viewType: playerSurfaceViewType,
            layoutDirection: TextDirection.ltr,
            creationParamsCodec: const StandardMessageCodec(),
          )
          ..addOnPlatformViewCreatedListener(params.onPlatformViewCreated)
          ..create();
      },
    ),
  };

  @override
  Future<void> dispose() async {
    _generation++;
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    // After the streams: a signal that arrived while they were closing could
    // still start the countdown.
    _errorConfirmation.dispose();
    if (output == PreviewVideoOutput.surface) await _closeSurfaceOutput();
    await _player.dispose();
    _playback.dispose();
  }

  /// Opens [url] from [start], with [format]'s options.
  ///
  /// The URL and the time are fixed here, at the call, and not read again
  /// after the awaits: a superseded load must not open with another one's
  /// values.
  ///
  /// `Player.open` with `Media.start`, not a hand-written
  /// `loadfile ... replace`: in media_kit 1.2.6 `open` does a `stop` (which
  /// also interrupts a read the server is holding) and then loads the file,
  /// and the `on_load` hook sets `start` for that file only — the same effect
  /// as the command, but with media_kit's internal state (the playlist, the
  /// flags that filter `playing` and `buffering`) consistent. A direct
  /// `loadfile` would bypass it. `open` always restarts playing: paused,
  /// `buffering` would stay true, and the wait would never end.
  ///
  /// But `open` does not hand the URL to mpv: it writes it into a temporary
  /// playlist and loads it with `loadlist`, and mpv with
  /// `access-references=no` does not read a playlist — "Unable to load
  /// playlist", and no preview started, on any platform (found on macOS on
  /// 2026-11-14). So references are opened again right before `open`, for
  /// that playlist only (it is media_kit's and holds our URL and nothing
  /// else), and the `on_load` hook registered in the constructor closes them
  /// before the real file opens. Tried on media_kit's libmpv: this way the
  /// hostile playlist still opens nothing.
  ///
  /// Loads are queued ([LoadQueue]): overlapping, one's `yes` and the other's
  /// (or its hook's) `no` interleaved. The generation is taken at the call,
  /// not at the turn: a load superseded while it waits opens nothing.
  Future<void> _load(Uri url, PreviewFormat format, Duration start) async {
    final generation = ++_generation;
    final error = await _loads.run(
      () => loadPreview(
        options: mpvOptionsFor(format),
        // `setProperty` waits by default (`waitForInitialization`) for the
        // `VideoController` to be ready: that alone is why our options arrive
        // after its own, and our `hwdec-codecs` replaces the one media_kit
        // sets on Android instead of being overwritten by it.
        setProperty: (name, value) => _native.setProperty(name, value),
        getProperty: (name) => _native.getProperty(name),
        // `loadPreview` opens references right before this, and checks for
        // a stop in between.
        open: () => _player.open(Media(url.toString(), start: start)),
        superseded: () => generation != _generation,
      ),
    );
    // Checked again after the await: a stop or a `dispose` that arrived
    // meanwhile (a notifier already disposed is not touched) ends the
    // story.
    if (error != null && generation == _generation) {
      _apply(ErrorSignal(error, fatal: true));
    }
  }

  /// Listens to the surface events of the platform view [viewId], on its
  /// own channel (suffixed with the id: see the pigeon schema).
  void _listenToSurface(int viewId) {
    _surfaceViews.add(viewId);
    PlayerSurfaceEvents.setUp(
      _SurfaceEvents(
        _surfaceEvent,
        // A picture that cannot be drawn is the player's error, as a file
        // that cannot be opened is: the person sees `labels.error`.
        onUnavailable: (reason) =>
            _apply(ErrorSignal('surface output: $reason', fatal: true)),
      ),
      messageChannelSuffix: '$viewId',
    );
  }

  /// Applies [event] in [_loads], in arrival order: the decision is
  /// [reduceSurface]'s, the effects are applied here, a release only after
  /// the detach before it has been set.
  Future<void> _surfaceEvent(SurfaceEvent event) => _loads.run(() async {
    final transition = reduceSurface(_surfaceLink, event);
    _surfaceLink = transition.link;
    // A new surface gets the current wish.
    _syncKeepScreenOn();
    var detachFailed = false;
    for (final effect in transition.effects) {
      try {
        switch (effect) {
          case SetMpvProperties(:final properties):
            await _setAll(properties);
          case VoteFrameRate(:final surfaceId, :final rate):
            await _surfaceHost.voteFrameRate(surfaceId, rate);
          case ReleaseSurface(:final surfaceId):
            // After a detach that failed, `wid` may still name the
            // reference: it is left to leak, which is safe, rather than
            // deleted, which is not. Disposing, the player goes next and
            // takes `wid` with it.
            if (!detachFailed || event is SurfaceOutputDisposed) {
              await _surfaceHost.releaseSurface(surfaceId);
            }
        }
      } on Object {
        if (effect case SetMpvProperties(
          :final properties,
        ) when properties == surfaceDetachSequence) {
          detachFailed = true;
        }
        // A bridge that fails (an engine going away) leaves the reference
        // in Kotlin, which is safe.
      }
    }
  });

  /// Before the player goes: mpv stops naming a surface, the references are
  /// released, and the views hand out no more (with no player behind them
  /// nobody would release them).
  Future<void> _closeSurfaceOutput() async {
    await _surfaceEvent(const SurfaceOutputDisposed());
    for (final viewId in _surfaceViews) {
      PlayerSurfaceEvents.setUp(null, messageChannelSuffix: '$viewId');
      try {
        await _surfaceHost.releaseView(viewId);
      } on Object {
        // As above: a reference left in Kotlin is a leak, not a crash.
      }
    }
    _surfaceViews.clear();
  }

  Future<void> _setAll(List<MpvProperty> properties) async {
    for (final (name, value) in properties) {
      await _native.setProperty(name, value);
    }
  }

  // Native only: the package does not run on the web, where `platform` would
  // be an HTML player without mpv properties.
  NativePlayer get _native => _player.platform! as NativePlayer;

  void _apply(PlayerSignal signal) =>
      _publish(reducePlayback(_tracking, signal));

  void _publish(PlaybackTracking tracking) {
    _tracking = tracking;
    // Over a surface, a position that stays in the same second is not
    // published: see [publishesOverSurface].
    if (output == PreviewVideoOutput.texture ||
        publishesOverSurface(_playback.value, tracking.playback)) {
      _playback.value = tracking.playback;
    }
    _errorConfirmation.watch(pending: tracking.errorCountdownRuns);
    _syncKeepScreenOn();
  }

  /// Keeps the screen on while mpv plays on the surface, and lets it sleep
  /// otherwise: the decision is [keepScreenOnCall]'s.
  void _syncKeepScreenOn() {
    if (output != PreviewVideoOutput.surface) return;
    final call = keepScreenOnCall(
      sent: _screenOnSent,
      surfaceId: _surfaceLink.attached?.id,
      playback: _tracking.playback,
    );
    if (call == null) return;
    _screenOnSent = call;
    unawaited(
      _surfaceHost.setKeepScreenOn(call.$1, call.$2).catchError((Object _) {
        // A view already gone: there is no screen to keep on.
      }),
    );
  }
}

/// The view's surface events, handed to the gateway.
class _SurfaceEvents implements PlayerSurfaceEvents {
  _SurfaceEvents(this._onEvent, {required this.onUnavailable});

  final Future<void> Function(SurfaceEvent event) _onEvent;
  final void Function(String reason) onUnavailable;

  @override
  void onSurfaceUnavailable(String reason) => onUnavailable(reason);

  @override
  void onSurfaceChanged(int surfaceId, int wid, int width, int height) =>
      unawaited(
        _onEvent(
          SurfaceChanged(
            SurfaceRef(id: surfaceId, wid: wid, width: width, height: height),
          ),
        ),
      );

  @override
  void onSurfaceDestroyed(int surfaceId) =>
      unawaited(_onEvent(SurfaceDestroyed(surfaceId)));
}
