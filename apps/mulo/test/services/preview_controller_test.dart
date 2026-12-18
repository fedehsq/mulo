import 'dart:async';

import 'package:amule_engine/models.dart';
import 'package:amule_engine/testing.dart';
import 'package:amule_player/amule_player.dart';
import 'package:amule_player/testing.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:mule/services/preview_controller.dart';
import 'package:mulo_shared/services/phone_playback_controller.dart';
import 'package:mulo_shared/testing.dart';

final Uri _url = Uri.parse('http://127.0.0.1:5000/token/media.mp4');

PreviewState _ready({PreviewContainer container = PreviewContainer.mp4}) =>
    PreviewState(
      phase: PreviewPhase.ready,
      url: _url,
      container: container,
      sizeBytes: 100,
      available: const [ByteRange(0, 50)],
    );

void main() {
  test('opens the player on the session address when it is ready, and '
      'only once', () {
    final session = FakePreviewSession();
    final player = FakePreviewPlayerGateway();
    PreviewController(session: session, player: player);

    expect(player.opens, isEmpty);
    session.stateNotifier.value = const PreviewState(
      phase: PreviewPhase.waiting,
      missingParts: [0],
    );
    expect(player.opens, isEmpty);

    session.stateNotifier.value = _ready();
    // Growing ranges do not reopen the player: that would restart it.
    session.stateNotifier.value = _ready().copyWith(
      available: const [ByteRange(0, 80)],
    );

    expect(player.opens, [
      PreviewOpenCall(_url, PreviewFormat.mp4, Duration.zero),
    ]);
  });

  test('a session already ready opens at once', () {
    final player = FakePreviewPlayerGateway();
    PreviewController(
      session: FakePreviewSession(_ready(container: PreviewContainer.mp3)),
      player: player,
    );
    expect(player.opens.single.format, PreviewFormat.mp3);
  });

  test('dispose closes the player and the session', () async {
    final session = FakePreviewSession();
    final player = FakePreviewPlayerGateway();
    await PreviewController(session: session, player: player).dispose();

    expect(player.disposed, isTrue);
    expect(session.closed, isTrue);
    // And it no longer listens: a session ready afterwards opens nothing.
    session.stateNotifier.value = _ready();
    expect(player.opens, isEmpty);
  });

  test('dispose a second time no longer touches the player', () async {
    // Both the notifier and the app exit call it: media_kit throws on a
    // player disposed twice.
    final player = _CountingPlayer();
    final controller = PreviewController(
      session: FakePreviewSession(),
      player: player,
    );

    await controller.dispose();
    await controller.dispose();

    expect(player.disposals, 1);
  });

  test('the exit waits for the teardown the screen already started', () async {
    // The notifier calls dispose without awaiting it; the exit that comes
    // later must await that one, or the process dies with the player still
    // alive.
    final player = _GatedDisposePlayer();
    final session = FakePreviewSession(_ready());
    final open = OpenPreview();
    final controller = open.track(
      PreviewController(session: session, player: player),
    );

    unawaited(controller.dispose());
    var closed = false;
    unawaited(open.close().then((_) => closed = true));
    await pumpEventQueue();
    expect(closed, isFalse, reason: 'the player is still being disposed');

    player.disposeGate.complete();
    await pumpEventQueue();
    expect(closed, isTrue);
    expect(session.closed, isTrue);
  });

  test('the exit also waits for the teardown of a preview tracked before the '
      'open one', () async {
    // «Riprendi» rebuilds the notifier, and moving from one file to another
    // builds the new controller while the old screen's disposal, not awaited
    // by anyone, is still running: remembering only the last one let the
    // exit stop the engine with the older player alive.
    final oldPlayer = _GatedDisposePlayer();
    final oldSession = FakePreviewSession(_ready());
    final open = OpenPreview();
    final old = open.track(
      PreviewController(session: oldSession, player: oldPlayer),
    );
    unawaited(old.dispose());
    final current = _CountingPlayer();
    open.track(
      PreviewController(session: FakePreviewSession(_ready()), player: current),
    );

    var closed = false;
    unawaited(open.close().then((_) => closed = true));
    await pumpEventQueue();
    expect(current.disposals, 1);
    expect(closed, isFalse, reason: 'the older player is still disposing');

    oldPlayer.disposeGate.complete();
    await pumpEventQueue();
    expect(closed, isTrue);
    expect(oldSession.closed, isTrue);
  });

  test(
    'the exit stops waiting for a teardown that never ends, and logs it',
    () {
      // After the teardowns comes the engine's shutdown: a player stuck in its
      // dispose held the quit, and the engine was never stopped.
      fakeAsync((async) {
        final log = _RecordingOutput();
        final player = _GatedDisposePlayer();
        final open = OpenPreview(logger: _recordingLogger(log));
        open.track(
          PreviewController(
            session: FakePreviewSession(_ready()),
            player: player,
          ),
        );

        var closed = false;
        unawaited(open.close().then((_) => closed = true));
        async.elapse(openPreviewCloseTimeout - const Duration(milliseconds: 1));
        expect(closed, isFalse, reason: 'the teardown still has time');

        async.elapse(const Duration(milliseconds: 1));
        expect(closed, isTrue);
        expect(
          log.lines.where((line) => line.contains('did not finish')),
          hasLength(1),
        );
      });
    },
  );

  test('the app exit closes the open preview, once', () async {
    final player = _CountingPlayer();
    final session = FakePreviewSession(_ready());
    final open = OpenPreview();
    final controller = open.track(
      PreviewController(session: session, player: player),
    );

    await open.close();
    await open.close();
    await controller.dispose();

    expect(player.disposals, 1);
    expect(session.closed, isTrue);
  });

  test('suspended: stops the player, and on resume reopens it on the new '
      'address from where it was', () {
    final session = FakePreviewSession(_ready());
    final player = FakePreviewPlayerGateway();
    final controller = PreviewController(session: session, player: player);
    player.push(const PreviewPlayback(position: Duration(seconds: 42)));

    session.stateNotifier.value = const PreviewState(
      phase: PreviewPhase.suspended,
    );
    expect(player.stops, 1);

    controller.resume();
    expect(session.resumes, 1);
    final again = Uri.parse('http://127.0.0.1:6000/altro/media.mp4');
    session.stateNotifier.value = _ready().copyWith(url: again);
    expect(
      player.opens.last,
      PreviewOpenCall(again, PreviewFormat.mp4, const Duration(seconds: 42)),
    );
    expect(player.opens, hasLength(2));
  });

  test('failed: the player stops reading, and does not restart', () {
    final session = FakePreviewSession(_ready());
    final player = FakePreviewPlayerGateway();
    PreviewController(session: session, player: player);

    session.stateNotifier.value = _ready().copyWith(
      phase: PreviewPhase.failed,
      failure: PreviewFailure.notFound,
    );
    expect(player.stops, 1);
    // Another notification of the same end does not stop it twice.
    session.stateNotifier.value = session.state.value.copyWith(
      heldPart: () => null,
    );
    expect(player.stops, 1);
    expect(player.opens, hasLength(1));
  });

  test('an open that fails after dispose reaches no one', () async {
    final session = FakePreviewSession();
    final player = _ThrowingAfterDispose();
    final controller = PreviewController(session: session, player: player);
    session.stateNotifier.value = _ready();
    await controller.dispose();
    player.openGate.complete();
    // If the error propagated, the test would fail on an unhandled exception.
    await Future<void>.delayed(Duration.zero);
    expect(player.disposed, isTrue);
  });

  test(
    'dispose closes the session even if the player throws while being '
    'disposed, and the error goes to the log instead of propagating',
    () async {
      final log = _RecordingOutput();
      final session = FakePreviewSession(_ready());
      final player = _ThrowingOnDispose();
      final controller = PreviewController(
        session: session,
        player: player,
        logger: _recordingLogger(log),
      );

      // The caller does not await (`unawaited`): a rethrow would be an
      // unhandled error in the zone.
      await expectLater(controller.dispose(), completes);
      expect(session.closed, isTrue);
      expect(log.lines.join('\n'), contains('dispose failed'));
    },
  );

  test('a player error ends up in the log, once, with its text', () {
    final log = _RecordingOutput();
    final player = FakePreviewPlayerGateway();
    PreviewController(
      session: FakePreviewSession(_ready()),
      player: player,
      logger: _recordingLogger(log),
    );

    player.push(const PreviewPlayback(error: 'Failed to open'));
    // The position changing while the error stays does not write it again.
    player.push(
      const PreviewPlayback(
        position: Duration(seconds: 1),
        error: 'Failed to open',
      ),
    );
    expect(
      log.lines.where((line) => line.contains('Failed to open')),
      hasLength(1),
    );
  });

  test('a player command that throws before dispose goes to the log, not '
      'to the zone', () async {
    final log = _RecordingOutput();
    final player = _ThrowingOpen();
    PreviewController(
      session: FakePreviewSession(_ready()),
      player: player,
      logger: _recordingLogger(log),
    );
    // If the error propagated, the test would fail on an unhandled exception.
    await Future<void>.delayed(Duration.zero);
    expect(log.lines.join('\n'), contains('libmpv missing'));
  });

  test('every container has its format', () {
    expect(previewFormatOf(PreviewContainer.matroska), PreviewFormat.matroska);
    expect(previewFormatOf(PreviewContainer.avi), PreviewFormat.avi);
    expect(previewFormatOf(null), PreviewFormat.other);
  });

  test('the app exit also closes an open phone file', () async {
    // The same player as the preview, and the same crash if it stays alive
    // when the isolate dies (see `OpenPreview`).
    final player = FakePreviewPlayerGateway();
    final open = OpenPreview();
    open.trackPhone(
      PhonePlaybackController(
        pin: testPhonePin,
        fileId: testPhoneFile().id,
        phones: FakePairedPhonesService(),
        player: player,
      ),
    );

    await open.close();

    expect(player.disposed, isTrue);
  });
}

/// A player that, like media_kit, throws if asked anything after `dispose`:
/// the open stays in flight until the test opens [openGate].
class _ThrowingAfterDispose extends FakePreviewPlayerGateway {
  final Completer<void> openGate = Completer<void>();

  @override
  Future<void> open(
    Uri url, {
    required PreviewFormat format,
    Duration start = Duration.zero,
    bool expectsVideo = true,
  }) async {
    await openGate.future;
    if (disposed) throw StateError('player disposed');
  }
}

/// A player that throws while being disposed, like media_kit with an already
/// broken player.
class _ThrowingOnDispose extends FakePreviewPlayerGateway {
  @override
  Future<void> dispose() async {
    await super.dispose();
    throw StateError('dispose failed');
  }
}

/// A player whose open throws at once, with the screen still open.
class _ThrowingOpen extends FakePreviewPlayerGateway {
  @override
  Future<void> open(
    Uri url, {
    required PreviewFormat format,
    Duration start = Duration.zero,
    bool expectsVideo = true,
  }) async => throw StateError('libmpv missing');
}

/// The lines written by the logger, errors included.
class _RecordingOutput extends LogOutput {
  final List<String> lines = [];

  @override
  void output(OutputEvent event) => lines.addAll(event.lines);
}

/// A logger that always writes, even outside debug, into [output].
Logger _recordingLogger(_RecordingOutput output) => Logger(
  filter: _EverythingFilter(),
  printer: SimplePrinter(printTime: false),
  output: output,
);

class _EverythingFilter extends LogFilter {
  @override
  bool shouldLog(LogEvent event) => true;
}

class _CountingPlayer extends FakePreviewPlayerGateway {
  int disposals = 0;

  @override
  Future<void> dispose() async {
    disposals += 1;
    await super.dispose();
  }
}

/// A player that keeps disposing until the test opens [disposeGate].

class _GatedDisposePlayer extends FakePreviewPlayerGateway {
  final Completer<void> disposeGate = Completer<void>();

  @override
  Future<void> dispose() async {
    await disposeGate.future;
    await super.dispose();
  }
}
