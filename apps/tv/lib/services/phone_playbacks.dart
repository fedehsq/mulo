import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:logger/logger.dart';
import 'package:mulo_shared/services/phone_playback_controller.dart';
import 'package:mulo_shared/services/silent_logger.dart';

/// How long the exit waits for the playbacks' teardowns: one that never ends
/// (a player stuck in libmpv) must not hold the exit forever. The phone app's
/// `openPreviewCloseTimeout`, for the same reason.
const Duration phonePlaybacksCloseTimeout = Duration(seconds: 5);

/// The phone's file open in the player, remembered so that the app's
/// lifecycle can stop it even when the screen does not go away.
///
/// On the TV «Home» leaves the player's screen mounted: without this the video
/// would go on behind the launcher, the proxy and the stream would stay open
/// (the phone keeps serving, and its upload stays lowered), and if Android
/// destroys the activity the isolate would die with libmpv alive — the crash
/// the phone app prevents with `OpenPreview` ("Callback invoked after it has
/// been deleted").
///
/// In the background the playback is **closed**, not paused: a pause would
/// keep proxy, stream and player open, i.e. exactly what costs the phone and
/// what brings the app down if the process dies. On return, the screen says it
/// stopped and offers «Riprendi»: a video that restarts by itself when the TV
/// is switched on is worse than one more key.
///
/// Every teardown still running is kept, whoever started it — the screen
/// going, the background — and the exit awaits them all, not only the open
/// one: a release or a suspension still in flight when the isolate dies is
/// a libmpv alive, the same crash (as `OpenPreview` does in the phone app).
class PhonePlaybacks {
  PhonePlaybacks(this._create, {Logger? logger})
    : _logger = logger ?? silentLogger();

  final PhonePlaybackFactory _create;
  final Logger _logger;
  PhonePlaybackController? _current;
  final Set<Future<void>> _pending = {};
  final ValueNotifier<PhonePlaybackController?> _suspended = ValueNotifier(
    null,
  );

  /// The last playback closed because the app went to the background: its
  /// screen, if still there, says so.
  ValueListenable<PhonePlaybackController?> get suspended => _suspended;

  /// Opens [fileId] of the phone [pin] and remembers it. A playback opened
  /// is no longer suspended: the earlier mark goes, with the closed
  /// controller it held.
  PhonePlaybackController open(String pin, String fileId) {
    _suspended.value = null;
    return _current = _create(pin, fileId);
  }

  /// Its screen went away: [controller] closes and is forgotten, so that
  /// neither the background nor the exit holds a closed controller (and the
  /// player and client it kept) for the rest of the process.
  Future<void> release(PhonePlaybackController controller) {
    if (identical(_current, controller)) _current = null;
    if (identical(_suspended.value, controller)) _suspended.value = null;
    return _keep(controller.dispose());
  }

  /// The app went to the background: the open playback closes, and stays
  /// marked as suspended. The mark first, then the teardown: the screen stops
  /// drawing the player before it disappears.
  Future<void> suspend() async {
    final current = _current;
    if (current == null) return;
    _current = null;
    _suspended.value = current;
    await _keep(current.dispose());
  }

  /// The app exits: the open playback closes, before the isolate dies, and
  /// every teardown still running is awaited, up to
  /// [phonePlaybacksCloseTimeout].
  Future<void> close() async {
    final current = _current;
    _current = null;
    if (current != null) unawaited(_keep(current.dispose()));
    await Future.wait(_pending.toList()).timeout(
      phonePlaybacksCloseTimeout,
      onTimeout: () {
        _logger.w('A playback teardown did not finish: exiting without it');
        return const <void>[];
      },
    );
  }

  Future<void> _keep(Future<void> disposal) {
    _pending.add(disposal);
    // Only to forget it once done: the error, if any, is the caller's and
    // [close]'s to see.
    unawaited(
      disposal
          .then<void>((_) {}, onError: (Object _) {})
          .whenComplete(() => _pending.remove(disposal)),
    );
    return disposal;
  }
}
