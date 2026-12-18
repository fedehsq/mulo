import 'dart:async';

import 'package:amule_api/amule_api.dart' show silentLogger;
import 'package:amule_engine/amule_engine.dart';
import 'package:amule_player/amule_player.dart';
import 'package:flutter/foundation.dart';
import 'package:logger/logger.dart';
import 'package:mulo_shared/services/phone_playback_controller.dart';

/// Builds the controller of a download's preview, given its hash. Provided by
/// `bootstrap.dart`, which holds the engine and the real player.
typedef PreviewControllerFactory = PreviewController Function(String hash);

/// The format the player must expect, from the container the engine
/// recognised: it picks the demuxer's options (see `mpvOptionsFor`).
PreviewFormat previewFormatOf(PreviewContainer? container) =>
    switch (container) {
      PreviewContainer.matroska => PreviewFormat.matroska,
      PreviewContainer.mp4 => PreviewFormat.mp4,
      PreviewContainer.mp3 => PreviewFormat.mp3,
      PreviewContainer.avi => PreviewFormat.avi,
      null => PreviewFormat.other,
    };

/// An open preview: the engine's session and the player that reads it.
///
/// It holds together two pieces that do not know each other — the engine does
/// not know the player, the player does not know the engine — and does the one
/// thing that ties them: when the session is ready, it opens the player on its
/// address, once per address; when the session stops (suspended or failed), it
/// stops the player before the address goes away. Whoever builds it closes it
/// with [dispose], which closes both.
class PreviewController {
  PreviewController({
    required this.session,
    required this.player,
    Logger? logger,
  }) : _logger = logger ?? silentLogger() {
    session.state.addListener(_onState);
    player.playback.addListener(_onPlayback);
    _onState();
  }

  final PreviewSession session;
  final PreviewPlayerGateway player;
  final Logger _logger;
  String? _loggedError;
  Uri? _openedUrl;
  bool _disposed = false;

  // The first teardown, returned to the later calls too: quitting the app
  // waits for it to really finish, even if the screen started it (see
  // [OpenPreview]).
  Future<void>? _disposal;

  // Where to resume after a suspension: the server reopens on a new address,
  // and the player restarts from there instead of from the beginning.
  Duration _resumeAt = Duration.zero;

  ValueListenable<PreviewState> get state => session.state;

  void _onState() {
    final state = session.state.value;
    switch (state.phase) {
      case PreviewPhase.suspended || PreviewPhase.failed:
        // A read held still by the server, a file that can no longer be read:
        // the player stops reading instead of hanging or retrying.
        if (_openedUrl == null) return;
        _openedUrl = null;
        _resumeAt = player.playback.value.position;
        unawaited(_guard(player.stop()));
      case PreviewPhase.ready:
        final url = state.url;
        if (url == null || url == _openedUrl) return;
        _openedUrl = url;
        unawaited(
          _guard(
            player.open(
              url,
              format: previewFormatOf(state.container),
              start: _resumeAt,
            ),
          ),
        );
      case PreviewPhase.opening || PreviewPhase.waiting:
        return;
    }
  }

  // The UI shows a text of its own: the player's raw one, the only one that
  // says what went wrong, ends up here or nobody sees it. Once per error, not
  // at every position published while it stays.
  void _onPlayback() {
    final error = player.playback.value.error;
    if (error != null && error != _loggedError) {
      _logger.w('The preview player stopped: $error');
    }
    _loggedError = error;
  }

  // An open or a stop still in flight when the screen goes finds the player
  // already disposed, and media_kit says so by throwing: it is nobody's
  // mistake. Before [dispose] it is, and it goes to the log: the caller does
  // not await the result (`unawaited`), and rethrown it would end up in the
  // zone as an unhandled error, without saying where it comes from.
  Future<void> _guard(Future<void> call) async {
    try {
      await call;
    } on Object catch (error, stackTrace) {
      if (!_disposed) {
        _logger.w(
          'Preview player command failed',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
  }

  /// Reopens the preview suspended while the app was in the background: the
  /// viewer asks for it, tapping «Riprendi».
  void resume() => session.resume();

  /// Once only: the notifier calls it when the screen goes, and [OpenPreview]
  /// when the app quits, and both can arrive. The second call returns the
  /// teardown of the first, still running or finished: whoever quits must not
  /// close the process with the player alive.
  Future<void> dispose() => _disposal ??= _dispose();

  Future<void> _dispose() async {
    _disposed = true;
    session.state.removeListener(_onState);
    player.playback.removeListener(_onPlayback);
    // The session closes even if the player throws while disposing: otherwise
    // the loopback server, the poll and the high priority would remain. The
    // error goes to the log and is not rethrown: the notifier calls `dispose`
    // without awaiting it, and rethrown it would end up in the zone unhandled.
    try {
      await player.dispose();
    } on Object catch (error, stackTrace) {
      _logger.w(
        'Preview player teardown failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
    await session.close();
  }
}

/// How long the exit waits for the previews' teardowns. A teardown that never
/// ends (a player stuck in libmpv, a session whose close hangs) must not hold
/// the exit: after it comes the engine's shutdown, which saves amuled's state
/// and stops the desktop sidecar, and a quit that never reaches it leaves
/// the engine running with nothing to stop it.
const Duration openPreviewCloseTimeout = Duration(seconds: 5);

/// The open preview, so that quitting the app closes it.
///
/// A player alive when the isolate dies takes the process with it: libmpv
/// calls media_kit's wake-up callback after Dart deleted it («Callback invoked
/// after it has been deleted», Cmd-Q with the preview open, 2026-11-14). At
/// exit the screen is not unmounted, and the notifier closes nothing: [close]
/// does, which `bootstrap.dart` calls from `onExitRequested` before stopping
/// the engine. The same goes for a phone's file, which goes through the same
/// player: it is remembered here too ([trackPhone]).
///
/// One is open at a time, like the engine's sessions, but the teardowns of
/// the ones before may still be running: «Riprendi» rebuilds the notifier, and
/// going from one file to another builds the new controller while the old
/// screen's disposal — which the notifier does not await — is still in
/// flight. Remembering only the last one let the exit stop the engine with an
/// older player still alive, so every teardown that has not finished is kept
/// and [close] awaits them all.
class OpenPreview {
  OpenPreview({Logger? logger}) : _logger = logger ?? silentLogger();

  final Logger _logger;
  Future<void> Function()? _current;
  final Set<Future<void>> _pending = {};

  /// Remembers [controller], just built, and returns it.
  PreviewController track(PreviewController controller) {
    _replaceCurrent(controller.dispose);
    return controller;
  }

  /// Remembers [controller], just built, and returns it.
  PhonePlaybackController trackPhone(PhonePlaybackController controller) {
    _replaceCurrent(controller.dispose);
    return controller;
  }

  /// The one before is retired: only one plays at a time, and its screen is
  /// going or gone. Its `dispose` runs once whoever calls it first, so this
  /// returns the teardown its screen already started, or starts it.
  void _replaceCurrent(Future<void> Function() dispose) {
    final previous = _current;
    _current = dispose;
    if (previous != null) _keep(previous());
  }

  void _keep(Future<void> disposal) {
    _pending.add(disposal);
    // Only to forget it once done: the error, if any, is [close]'s to see.
    unawaited(
      disposal
          .then<void>((_) {}, onError: (Object _) {})
          .whenComplete(() => _pending.remove(disposal)),
    );
  }

  /// Closes the remembered preview, if it is still there — one already closed
  /// by its screen does nothing (see [PreviewController.dispose]) — and waits
  /// for every teardown still running, up to [openPreviewCloseTimeout].
  Future<void> close() async {
    final current = _current;
    _current = null;
    if (current != null) _keep(current());
    await Future.wait(_pending.toList()).timeout(
      openPreviewCloseTimeout,
      onTimeout: () {
        _logger.w('A preview teardown did not finish: quitting without it');
        return const <void>[];
      },
    );
  }
}
