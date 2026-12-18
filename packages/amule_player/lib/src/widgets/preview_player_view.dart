import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart'
    show
        HardwareKeyboard,
        KeyDownEvent,
        KeyEvent,
        KeyRepeatEvent,
        LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../gateway/controls_auto_hide.dart';
import '../gateway/preview_player_gateway.dart';
import '../models/preview_playback.dart';
import '../models/preview_range.dart';
import 'preview_player_style.dart';
import 'preview_range_bar.dart';

/// The preview player: the video, the wait, play/pause, the time and the bar
/// of downloaded stretches.
///
/// It fills the space it gets: the video takes the height the controls
/// leave, so put it in an area of bounded height. With
/// [PreviewPlayerStyle.controlsScrim] the video takes everything, and the
/// controls sit over its bottom and hide after a few seconds of playback
/// without a key.
///
/// From a keyboard or a remote: the arrows on the bar jump by [seekStep];
/// OK, Enter and Space (which the app already maps to [ActivateIntent]) and
/// the play/pause key play or pause from whichever control of the player has
/// focus.
class PreviewPlayerView extends StatelessWidget {
  const PreviewPlayerView({
    super.key,
    required this.gateway,
    required this.available,
    required this.labels,
    required this.style,
    this.durationHint,
    this.seekStep = const Duration(seconds: 10),
  });

  final PreviewPlayerGateway gateway;
  final List<PreviewRange> available;
  final PreviewPlayerLabels labels;
  final PreviewPlayerStyle style;

  /// The duration known beforehand (from the file's metadata), until the
  /// player reads its own.
  final Duration? durationHint;

  /// How far an arrow on the bar jumps. Ten seconds: enough to look for a
  /// scene with a few presses, and holding the key the repeats add up (about
  /// twenty a second), so a longer step, or a modifier, is not needed.
  final Duration seekStep;

  @override
  Widget build(BuildContext context) {
    final playOrPause = CallbackAction<Intent>(
      onInvoke: (_) => gateway.playOrPause(),
    );
    return Shortcuts(
      // Without it, its `Focus` would make a semantics node that merges the
      // wait, the times and the bar into one.
      includeSemantics: false,
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.mediaPlayPause): ActivateIntent(),
      },
      child: Actions(
        // The play/pause button has its own [ActivateIntent], closer to the
        // focus: this one takes it when the focus is on the bar.
        actions: {ActivateIntent: playOrPause},
        child: _buildPlayer(context),
      ),
    );
  }

  Widget _buildPlayer(BuildContext context) {
    return ColoredBox(
      color: style.background,
      child: ValueListenableBuilder<PreviewPlayback>(
        valueListenable: gateway.playback,
        builder: (context, playback, _) {
          final duration = playback.duration ?? durationHint;
          final known = duration != null && duration > Duration.zero;
          final video = <Widget>[
            // The video takes no keys; the controls do. On Android the
            // surface output's `PlatformViewLink` wraps the video in a
            // full-screen `Focus` of its own, and on the TV the first arrow
            // moved the focus onto it: the bar never got a key again, and
            // seeking with the remote stopped working (2026-12-06).
            ExcludeFocus(child: gateway.buildVideo(context)),
            if (playback.waiting)
              Center(
                child: CircularProgressIndicator(
                  color: style.waitingIndicator,
                  semanticsLabel: labels.waiting,
                ),
              ),
            // Without it, a file the player cannot open would leave only a
            // black box: the wait ends with the error.
            if (playback.error != null)
              Center(
                child: Padding(
                  padding: style.controlsPadding,
                  child: Text(
                    labels.error,
                    style: style.errorTextStyle,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
          ];
          final controls = Padding(
            padding: style.controlsPadding,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                PreviewRangeBar(
                  position: known
                      ? playback.position.inMicroseconds /
                            duration.inMicroseconds
                      : 0,
                  available: available,
                  style: style,
                  semanticLabel: labels.seekBar,
                  keyStep: known
                      ? seekStep.inMicroseconds / duration.inMicroseconds
                      : null,
                  // Without a duration a fraction is not a point in time: the
                  // bar shows the stretches but does not jump.
                  onSeek: known
                      ? (fraction) => gateway.reloadAt(duration * fraction)
                      : null,
                ),
                Row(
                  children: [
                    IconButton(
                      onPressed: gateway.playOrPause,
                      tooltip: playback.playing ? labels.pause : labels.play,
                      iconSize: style.iconSize,
                      color: style.foreground,
                      constraints: BoxConstraints(
                        minWidth: style.minTapTarget,
                        minHeight: style.minTapTarget,
                      ),
                      icon: Icon(
                        playback.playing
                            ? Icons.pause_outlined
                            : Icons.play_arrow_outlined,
                      ),
                    ),
                    SizedBox(width: style.gap),
                    Text(
                      labels.formatTime(playback.position),
                      style: style.timeTextStyle,
                    ),
                    const Spacer(),
                    if (known)
                      Text(
                        labels.formatTime(duration),
                        style: style.timeTextStyle,
                      ),
                  ],
                ),
              ],
            ),
          );
          final scrim = style.controlsScrim;
          if (scrim == null) {
            return Column(
              children: [
                Expanded(
                  child: Stack(fit: StackFit.expand, children: video),
                ),
                controls,
              ],
            );
          }
          return _OverlayControls(
            playback: gateway.playback,
            video: video,
            controls: DecoratedBox(
              // From transparent at the top to dark at the bottom: the video
              // stays visible above the bar, and the time reads over any
              // scene.
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, scrim],
                ),
              ),
              child: controls,
            ),
          );
        },
      ),
    );
  }
}

/// The controls over the video, which hide after a few seconds of playback
/// without a key ([ControlsAutoHide]) and stay while paused, waiting or
/// failed.
///
/// Hidden, the focus moves to a node of this widget: so the key that reveals
/// them does not reach the bar or the button, and an arrow or OK pressed to
/// see where you are neither jumps nor pauses. The play/pause key passes
/// through instead, and does its job too: whoever presses it wants that.
/// Revealed, the focus goes back where it was.
class _OverlayControls extends StatefulWidget {
  const _OverlayControls({
    required this.playback,
    required this.video,
    required this.controls,
  });

  final ValueListenable<PreviewPlayback> playback;
  final List<Widget> video;
  final Widget controls;

  @override
  State<_OverlayControls> createState() => _OverlayControlsState();
}

class _OverlayControlsState extends State<_OverlayControls> {
  final _autoHide = ControlsAutoHide();
  final _catcher = FocusNode(
    debugLabel: 'PreviewPlayerView.hiddenControls',
    skipTraversal: true,
  );

  /// The key that revealed the controls, until it is released.
  LogicalKeyboardKey? _revealKey;

  @override
  void initState() {
    super.initState();
    widget.playback.addListener(_onPlayback);
    _autoHide.visible.addListener(_onVisible);
    // Every key, even the ones the bar or the button consume: an ancestor of
    // the focus would see only the ones nobody took.
    HardwareKeyboard.instance.addHandler(_onAnyKey);
    _onPlayback();
  }

  @override
  void didUpdateWidget(_OverlayControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playback != widget.playback) {
      oldWidget.playback.removeListener(_onPlayback);
      widget.playback.addListener(_onPlayback);
      _onPlayback();
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onAnyKey);
    widget.playback.removeListener(_onPlayback);
    _autoHide.dispose();
    _catcher.dispose();
    super.dispose();
  }

  void _onPlayback() {
    final playback = widget.playback.value;
    _autoHide.hold(
      !playback.playing || playback.waiting || playback.error != null,
    );
  }

  bool _onAnyKey(KeyEvent event) {
    // Repeats too: an arrow held past the delay hid the controls halfway
    // through, and the bar lost focus (Fire TV, 2026-11-17).
    if (event is KeyDownEvent || event is KeyRepeatEvent) _autoHide.nudge();
    return false;
  }

  void _onVisible() {
    if (_autoHide.visible.value) {
      // Revealed by a key, the focus goes back when the key is released: its
      // repeats are still swallowed by [_onCatcherKey].
      if (_revealKey == null) _restoreFocus();
    } else {
      _revealKey = null;
      // Only if the focus is in the player, or above it (on the TV, the whole
      // player just opened): a focus elsewhere is not its to take.
      final primary = FocusManager.instance.primaryFocus;
      if (_catcher.hasFocus ||
          (primary != null && _catcher.ancestors.contains(primary))) {
        _catcher.requestFocus();
      }
    }
    setState(() {});
  }

  /// To the node that had the focus before hiding, or to the scope if nobody
  /// had it (on the TV, the whole player just opened).
  void _restoreFocus() {
    if (_catcher.hasPrimaryFocus) {
      _catcher.unfocus(disposition: UnfocusDisposition.previouslyFocusedChild);
    }
  }

  KeyEventResult _onCatcherKey(FocusNode node, KeyEvent event) {
    final revealing = _revealKey;
    if (revealing != null) {
      // The key that revealed them, held down: otherwise its repeats would
      // reach the bar or the button, and a held arrow would jump, a held OK
      // would pause and play again.
      if (event.logicalKey == revealing && event is KeyRepeatEvent) {
        return KeyEventResult.handled;
      }
      _revealKey = null;
      _restoreFocus();
      // Its release goes where its press went; another key in between is
      // lost, and that is rare: two keys at once on a remote.
      if (event.logicalKey != revealing) return KeyEventResult.handled;
      return _revealOnly.contains(revealing)
          ? KeyEventResult.handled
          : KeyEventResult.ignored;
    }
    if (_autoHide.visible.value) return KeyEventResult.ignored;
    if (event is KeyDownEvent) {
      _revealKey = event.logicalKey;
      _autoHide.reveal();
    }
    return _revealOnly.contains(event.logicalKey)
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final visible = _autoHide.visible.value;
    return Focus(
      focusNode: _catcher,
      onKeyEvent: _onCatcherKey,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ...widget.video,
          Align(
            alignment: Alignment.bottomCenter,
            child: IgnorePointer(
              ignoring: !visible,
              child: Opacity(opacity: visible ? 1 : 0, child: widget.controls),
            ),
          ),
        ],
      ),
    );
  }
}

/// The keys that, with the controls hidden, only reveal them: those that
/// would move the focus, jump or press a control that cannot be seen. The
/// others pass through too (play/pause, «back», the volume).
final _revealOnly = <LogicalKeyboardKey>{
  LogicalKeyboardKey.arrowUp,
  LogicalKeyboardKey.arrowDown,
  LogicalKeyboardKey.arrowLeft,
  LogicalKeyboardKey.arrowRight,
  LogicalKeyboardKey.select,
  LogicalKeyboardKey.enter,
  LogicalKeyboardKey.numpadEnter,
  LogicalKeyboardKey.space,
  LogicalKeyboardKey.gameButtonA,
  LogicalKeyboardKey.mediaRewind,
  LogicalKeyboardKey.mediaFastForward,
};
