import 'dart:math' as math;

import 'package:amule_player/amule_player.dart';
import 'package:amule_player/testing.dart';
import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/preview_style.dart';

const _duration = Duration(minutes: 10);
const _ranges = [
  PreviewRange(start: 0, end: 0.3),
  PreviewRange(start: 0.6, end: 0.8),
];

Future<FakePreviewPlayerGateway> _pumpView(
  WidgetTester tester, {
  PreviewPlayback playback = const PreviewPlayback(duration: _duration),
  List<PreviewRange> available = _ranges,
  Duration? durationHint,
  PreviewPlayerStyle style = testStyle,
  FakePreviewPlayerGateway? gateway,
}) async {
  gateway ??= FakePreviewPlayerGateway(playback);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: PreviewPlayerView(
          gateway: gateway,
          available: available,
          labels: testLabels,
          style: style,
          durationHint: durationHint,
        ),
      ),
    ),
  );
  // Fixed frames, not `pumpAndSettle`: the wait's spinner never stops.
  await tester.pump();
  return gateway;
}

/// Taps the bar at [fraction] of the track, which is inset by the larger
/// thumb radius on both sides, as the painter draws it.
Future<void> _tapBarAt(WidgetTester tester, double fraction) async {
  final rect = tester.getRect(find.byType(PreviewRangeBar));
  final inset = math.max(testStyle.thumbRadius, testStyle.focusedThumbRadius);
  final dx = rect.left + inset + fraction * (rect.width - 2 * inset);
  await tester.tapAt(Offset(dx, rect.center.dy));
  await tester.pump();
}

/// Moves the focus to the bar as a keyboard does: it is the player's first
/// control in the order.
Future<void> _focusBar(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  await tester.pump();
}

/// Lets the pause after the last key pass, after which the jump goes out.
Future<void> _settleKeys(WidgetTester tester) =>
    tester.pump(const Duration(milliseconds: 700));

Finder get _barPaint => find.descendant(
  of: find.byType(PreviewRangeBar),
  matching: find.byType(CustomPaint),
);

/// The focused thumb, large and in its own colour, among the painter's calls.
PaintPattern _paintsFocusedThumb() => paints
  ..circle(radius: testStyle.focusedThumbRadius, color: testStyle.focusedThumb);

/// Any stroke: focus no longer draws rings around the bar.
PaintPattern _paintsStroke() => paints
  ..something((method, arguments) {
    if (method != #drawRRect && method != #drawCircle) return false;
    final paint = arguments.last as Paint;
    return paint.style == PaintingStyle.stroke;
  });

Matcher _closeToDuration(Duration expected) => predicate<Duration>(
  (actual) => (actual - expected).inMilliseconds.abs() <= 1,
  'about $expected',
);

void main() {
  testWidgets('a tap on a downloaded stretch reloads from that point', (
    tester,
  ) async {
    final gateway = await _pumpView(tester);
    await _tapBarAt(tester, 0.25);
    expect(gateway.reloads, [_closeToDuration(_duration * 0.25)]);
  });

  testWidgets('a tap outside reloads from the edge of the nearest stretch', (
    tester,
  ) async {
    final gateway = await _pumpView(tester);
    await _tapBarAt(tester, 0.5);
    expect(gateway.reloads, [_closeToDuration(_duration * 0.6)]);
  });

  testWidgets('a drag jumps only at release', (tester) async {
    final gateway = await _pumpView(tester);
    final rect = tester.getRect(find.byType(PreviewRangeBar));
    final inset = math.max(testStyle.thumbRadius, testStyle.focusedThumbRadius);
    final track = rect.width - 2 * inset;
    final gesture = await tester.startGesture(
      Offset(rect.left + inset + 0.05 * track, rect.center.dy),
    );
    await gesture.moveTo(
      Offset(rect.left + inset + 0.7 * track, rect.center.dy),
    );
    await tester.pump();
    expect(gateway.reloads, isEmpty);
    await gesture.up();
    await tester.pump();
    expect(gateway.reloads, [_closeToDuration(_duration * 0.7)]);
  });

  testWidgets('without downloaded stretches a tap does not reload', (
    tester,
  ) async {
    final gateway = await _pumpView(tester, available: const []);
    await _tapBarAt(tester, 0.25);
    expect(gateway.reloads, isEmpty);
  });

  testWidgets('without a duration a tap does not reload', (tester) async {
    final gateway = await _pumpView(tester, playback: const PreviewPlayback());
    await _tapBarAt(tester, 0.25);
    expect(gateway.reloads, isEmpty);
  });

  testWidgets('the duration hint is enough until the player has its own', (
    tester,
  ) async {
    final gateway = await _pumpView(
      tester,
      playback: const PreviewPlayback(),
      durationHint: _duration,
    );
    await _tapBarAt(tester, 0.25);
    expect(gateway.reloads, [_closeToDuration(_duration * 0.25)]);
    expect(find.text('T600'), findsOneWidget);
  });

  testWidgets('play/pause asks the gateway, with the labels\' text', (
    tester,
  ) async {
    final gateway = await _pumpView(tester);
    expect(find.byTooltip('PLAY-LABEL'), findsOneWidget);
    await tester.tap(find.byTooltip('PLAY-LABEL'));
    await tester.pump();
    expect(gateway.playOrPauseCalls, 1);

    gateway.push(const PreviewPlayback(duration: _duration, playing: true));
    await tester.pump();
    expect(find.byTooltip('PAUSE-LABEL'), findsOneWidget);
    expect(find.byIcon(Icons.pause_outlined), findsOneWidget);
  });

  testWidgets('the wait shows only while the player waits', (tester) async {
    final gateway = await _pumpView(tester);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    gateway.push(const PreviewPlayback(duration: _duration, waiting: true));
    await tester.pump();
    expect(find.bySemanticsLabel('WAITING-LABEL'), findsOneWidget);
  });

  testWidgets('a player error shows the labels\' text, not its own', (
    tester,
  ) async {
    final gateway = await _pumpView(tester);
    expect(find.text('ERROR-LABEL'), findsNothing);

    gateway.push(
      const PreviewPlayback(duration: _duration, error: 'Failed to open'),
    );
    await tester.pump();
    expect(find.text('ERROR-LABEL'), findsOneWidget);
    expect(find.text('Failed to open'), findsNothing);
  });

  testWidgets('the time and the bar\'s label come from the labels', (
    tester,
  ) async {
    final gateway = await _pumpView(tester);
    gateway.push(
      const PreviewPlayback(
        position: Duration(seconds: 42),
        duration: _duration,
      ),
    );
    await tester.pump();
    expect(find.text('T42'), findsOneWidget);
    expect(find.text('T600'), findsOneWidget);
    expect(find.bySemanticsLabel('SEEK-LABEL'), findsOneWidget);
  });

  group('from a keyboard and a remote', () {
    testWidgets('an arrow jumps ten seconds, after a pause', (tester) async {
      final gateway = await _pumpView(
        tester,
        playback: const PreviewPlayback(
          position: Duration(seconds: 60),
          duration: _duration,
        ),
      );
      await _focusBar(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(gateway.reloads, isEmpty);

      await _settleKeys(tester);
      expect(gateway.reloads, [_closeToDuration(const Duration(seconds: 70))]);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await _settleKeys(tester);
      expect(
        gateway.reloads.last,
        _closeToDuration(const Duration(seconds: 50)),
      );
    });

    testWidgets('a held key is a single jump', (tester) async {
      final gateway = await _pumpView(tester);
      await _focusBar(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(gateway.reloads, isEmpty);

      await _settleKeys(tester);
      expect(gateway.reloads, [_closeToDuration(const Duration(seconds: 60))]);
    });

    testWidgets('at the start of the file the back arrow stops at zero', (
      tester,
    ) async {
      final gateway = await _pumpView(
        tester,
        playback: const PreviewPlayback(
          position: Duration(seconds: 5),
          duration: _duration,
        ),
      );
      await _focusBar(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await _settleKeys(tester);
      expect(gateway.reloads, [Duration.zero]);
    });

    testWidgets('a step into a gap stops at the stretch\'s edge', (
      tester,
    ) async {
      // 0.29 of the file is 174 s; ten seconds later is the gap between 0.3
      // and 0.6, nearer the end of the first stretch.
      final gateway = await _pumpView(
        tester,
        playback: const PreviewPlayback(
          position: Duration(seconds: 174),
          duration: _duration,
        ),
      );
      await _focusBar(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await _settleKeys(tester);
      expect(gateway.reloads, [_closeToDuration(_duration * 0.3)]);
    });

    testWidgets('accumulated steps jump over a gap', (tester) async {
      // 174 s plus fifteen steps is 324 s, 0.54 of the file: in the gap, but
      // nearer the start of the next stretch.
      final gateway = await _pumpView(
        tester,
        playback: const PreviewPlayback(
          position: Duration(seconds: 174),
          duration: _duration,
        ),
      );
      await _focusBar(tester);
      for (var i = 0; i < 15; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump(const Duration(milliseconds: 100));
      }
      await _settleKeys(tester);
      expect(gateway.reloads, [_closeToDuration(_duration * 0.6)]);
    });

    testWidgets('the remote\'s fast-forward and rewind keys jump', (
      tester,
    ) async {
      final gateway = await _pumpView(
        tester,
        playback: const PreviewPlayback(
          position: Duration(seconds: 60),
          duration: _duration,
        ),
      );
      await _focusBar(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.mediaFastForward);
      await _settleKeys(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.mediaRewind);
      await _settleKeys(tester);
      expect(gateway.reloads, [
        _closeToDuration(const Duration(seconds: 70)),
        _closeToDuration(const Duration(seconds: 50)),
      ]);
    });

    testWidgets('OK, Space and play/pause play or pause from the bar', (
      tester,
    ) async {
      final gateway = await _pumpView(tester);
      await _focusBar(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.sendKeyEvent(LogicalKeyboardKey.mediaPlayPause);
      await tester.pump();
      expect(gateway.playOrPauseCalls, 3);
      expect(gateway.reloads, isEmpty);
    });

    testWidgets('play/pause from the focused button counts once', (
      tester,
    ) async {
      final gateway = await _pumpView(tester);
      await _focusBar(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.mediaPlayPause);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(gateway.playOrPauseCalls, 2);
    });

    testWidgets('held, the step grows; pressed again, it goes back to base', (
      tester,
    ) async {
      var clock = Duration.zero;
      final seeks = <double>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PreviewRangeBar(
              position: 0,
              available: const [PreviewRange(start: 0, end: 1)],
              style: testStyle,
              onSeek: seeks.add,
              keyStep: 0.01,
              autofocus: true,
              testSeekClock: () => clock,
            ),
          ),
        ),
      );
      await tester.pump();

      Future<void> at(int ms, Future<void> Function() send) async {
        clock = Duration(milliseconds: ms);
        await send();
        await tester.pump(const Duration(milliseconds: 100));
      }

      const key = LogicalKeyboardKey.arrowRight;
      await at(0, () => tester.sendKeyDownEvent(key)); // 0,01
      await at(500, () => tester.sendKeyRepeatEvent(key)); // +0,01
      await at(1500, () => tester.sendKeyRepeatEvent(key)); // +0,03
      await at(1550, () => tester.sendKeyUpEvent(key));
      await at(1600, () => tester.sendKeyDownEvent(key)); // +0,01
      await at(1700, () => tester.sendKeyRepeatEvent(key)); // +0,01
      await at(1750, () => tester.sendKeyUpEvent(key));
      expect(seeks, isEmpty);
      await _settleKeys(tester);
      expect(seeks, [closeTo(0.07, 1e-9)]);
    });

    testWidgets('the focused bar shows on the thumb, without a ring', (
      tester,
    ) async {
      await _pumpView(tester);
      expect(_barPaint, isNot(_paintsFocusedThumb()));
      expect(
        _barPaint,
        paints..circle(radius: testStyle.thumbRadius, color: testStyle.thumb),
      );

      await _focusBar(tester);
      expect(_barPaint, _paintsFocusedThumb());
      expect(_barPaint, isNot(_paintsStroke()));
    });

    testWidgets('without a duration the bar takes no focus', (tester) async {
      final gateway = await _pumpView(
        tester,
        playback: const PreviewPlayback(),
      );
      await _focusBar(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await _settleKeys(tester);
      expect(gateway.reloads, isEmpty);
      expect(_barPaint, isNot(_paintsFocusedThumb()));
    });

    testWidgets('the screen reader moves the bar like the arrows', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final gateway = await _pumpView(
        tester,
        playback: const PreviewPlayback(
          position: Duration(seconds: 60),
          duration: _duration,
        ),
      );
      final bar = find.bySemanticsLabel('SEEK-LABEL');
      expect(
        tester.getSemantics(bar),
        matchesSemantics(
          label: 'SEEK-LABEL',
          isSlider: true,
          isFocusable: true,
          hasIncreaseAction: true,
          hasDecreaseAction: true,
          hasFocusAction: true,
          hasTapAction: true,
          hasScrollLeftAction: true,
          hasScrollRightAction: true,
          textDirection: TextDirection.ltr,
        ),
      );

      final barNode = find.semantics.byLabel('SEEK-LABEL');
      tester.semantics.increase(barNode);
      tester.semantics.increase(barNode);
      await tester.pump();
      expect(gateway.reloads, isEmpty);
      await _settleKeys(tester);
      expect(gateway.reloads, [_closeToDuration(const Duration(seconds: 80))]);

      tester.semantics.decrease(barNode);
      await _settleKeys(tester);
      expect(
        gateway.reloads.last,
        _closeToDuration(const Duration(seconds: 50)),
      );
      semantics.dispose();
    });

    testWidgets('without a duration the screen reader has no steps', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pumpView(tester, playback: const PreviewPlayback());
      final node = tester.getSemantics(find.bySemanticsLabel('SEEK-LABEL'));
      expect(
        node.getSemanticsData().hasAction(SemanticsAction.increase),
        isFalse,
      );
      expect(
        node.getSemanticsData().hasAction(SemanticsAction.decrease),
        isFalse,
      );
      semantics.dispose();
    });
  });

  group('with the controls over the video', () {
    const playing = PreviewPlayback(
      position: Duration(seconds: 60),
      duration: _duration,
      playing: true,
    );

    Future<FakePreviewPlayerGateway> pumpOverlay(
      WidgetTester tester, {
      PreviewPlayback playback = playing,
    }) => _pumpView(tester, playback: playback, style: testOverlayStyle);

    /// The time after which the controls hide.
    Future<void> waitForHide(WidgetTester tester) =>
        tester.pump(const Duration(seconds: 5));

    bool controlsShown(WidgetTester tester) =>
        tester
            .widget<Opacity>(
              find.ancestor(
                of: find.byType(PreviewRangeBar),
                matching: find.byType(Opacity),
              ),
            )
            .opacity >
        0;

    Rect videoRect(WidgetTester tester) => tester.getRect(
      find
          .descendant(
            of: find.byType(PreviewPlayerView),
            matching: find.byType(Stack),
          )
          .first,
    );

    testWidgets('the video takes everything, and the controls sit over it', (
      tester,
    ) async {
      await pumpOverlay(tester);
      final view = tester.getRect(find.byType(PreviewPlayerView));
      final video = videoRect(tester);
      expect(video, view);
      final bar = tester.getRect(find.byType(PreviewRangeBar));
      expect(video.contains(bar.center), isTrue);
      expect(bar.bottom, greaterThan(view.center.dy));
    });

    testWidgets(
      'without a scrim in the style the controls stay below the video',
      (tester) async {
        await _pumpView(tester, playback: playing);
        final video = videoRect(tester);
        final bar = tester.getRect(find.byType(PreviewRangeBar));
        expect(bar.top, greaterThanOrEqualTo(video.bottom));
        await waitForHide(tester);
        expect(find.byType(Opacity), findsNothing);
      },
    );

    testWidgets('while the video plays they hide after a few seconds', (
      tester,
    ) async {
      await pumpOverlay(tester);
      expect(controlsShown(tester), isTrue);
      await tester.pump(const Duration(seconds: 3));
      expect(controlsShown(tester), isTrue);
      await waitForHide(tester);
      expect(controlsShown(tester), isFalse);
    });

    testWidgets('they stay while paused, waiting and failed', (tester) async {
      for (final held in const [
        PreviewPlayback(duration: _duration),
        PreviewPlayback(duration: _duration, playing: true, waiting: true),
        PreviewPlayback(duration: _duration, playing: true, error: 'x'),
      ]) {
        await pumpOverlay(tester, playback: held);
        await waitForHide(tester);
        expect(controlsShown(tester), isTrue, reason: '$held');
      }
    });

    testWidgets('a key while they show restarts the countdown', (tester) async {
      final gateway = await pumpOverlay(tester);
      await _focusBar(tester);
      await tester.pump(const Duration(seconds: 3));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(seconds: 3));
      expect(controlsShown(tester), isTrue);
      // The key did its job too.
      expect(gateway.reloads, hasLength(1));
      await waitForHide(tester);
      expect(controlsShown(tester), isFalse);
    });

    testWidgets('a video that can take the focus does not take the arrows', (
      tester,
    ) async {
      // On Android the surface output's `PlatformViewLink` wraps the video
      // in a full-screen `Focus` of its own: on the TV the first arrow moved
      // the focus onto it, and the bar never got a key again — seeking with
      // the remote stopped working (2026-12-06).
      final gateway = _FocusableVideoGateway(playing);
      await _pumpView(tester, style: testOverlayStyle, gateway: gateway);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await _settleKeys(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await _settleKeys(tester);
      expect(gateway.reloads, isNotEmpty);
      expect(gateway.videoFocus.hasFocus, isFalse);
    });

    testWidgets('hidden, an arrow only reveals them, with the focus where '
        'it was', (tester) async {
      final gateway = await pumpOverlay(tester);
      await _focusBar(tester);
      await waitForHide(tester);
      expect(controlsShown(tester), isFalse);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await _settleKeys(tester);
      expect(controlsShown(tester), isTrue);
      expect(gateway.reloads, isEmpty);

      // The focus is back on the bar: the next arrow jumps.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await _settleKeys(tester);
      expect(gateway.reloads, [_closeToDuration(const Duration(seconds: 70))]);
    });

    testWidgets('hidden, OK only reveals them; play/pause acts too', (
      tester,
    ) async {
      final gateway = await pumpOverlay(tester);
      await _focusBar(tester);
      await waitForHide(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(controlsShown(tester), isTrue);
      expect(gateway.playOrPauseCalls, 0);

      await waitForHide(tester);
      expect(controlsShown(tester), isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.mediaPlayPause);
      await tester.pump();
      expect(controlsShown(tester), isTrue);
      expect(gateway.playOrPauseCalls, 1);
    });

    testWidgets('hidden, a held key only reveals them: its repeats neither '
        'jump nor pause', (tester) async {
      final gateway = await pumpOverlay(tester);
      await _focusBar(tester);

      for (final key in const [
        LogicalKeyboardKey.select,
        LogicalKeyboardKey.arrowRight,
      ]) {
        await waitForHide(tester);
        expect(controlsShown(tester), isFalse);
        await tester.sendKeyDownEvent(key);
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          await tester.sendKeyRepeatEvent(key);
        }
        await tester.sendKeyUpEvent(key);
        await _settleKeys(tester);
        expect(controlsShown(tester), isTrue);
      }
      expect(gateway.playOrPauseCalls, 0);
      expect(gateway.reloads, isEmpty);

      // Once the key is released, the focus is back on the bar.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await _settleKeys(tester);
      expect(gateway.reloads, [_closeToDuration(const Duration(seconds: 70))]);
    });

    testWidgets('an arrow held for long does not hide them, and jumps to '
        'where the steps got', (tester) async {
      final gateway = await _pumpView(
        tester,
        playback: playing,
        available: const [PreviewRange(start: 0, end: 1)],
        style: testOverlayStyle,
      );
      await _focusBar(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      // Six seconds of repeats, past the four after which they hide.
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 200));
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
        expect(controlsShown(tester), isTrue);
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await _settleKeys(tester);
      // 60 s plus 31 steps of at least ten seconds (the acceleration here runs
      // on the real clock, which fake time does not move): with the controls
      // hidden halfway, the steps after the fourth second were lost, ~270 s.
      expect(gateway.reloads, hasLength(1));
      expect(
        gateway.reloads.single,
        greaterThanOrEqualTo(const Duration(seconds: 369)),
      );
    });

    testWidgets('once unmounted, keys no longer reach it', (tester) async {
      await pumpOverlay(tester);
      await tester.pumpWidget(const SizedBox.shrink());
      // With the keyboard handler still registered, the key would restart the
      // countdown on an unmounted state, and the timer would fire on a
      // notifier already disposed.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await waitForHide(tester);
      expect(tester.takeException(), isNull);
    });
  });
}

/// A gateway whose video is focusable, as the surface output's platform view
/// is: `PlatformViewLink` puts a `Focus` around it.
class _FocusableVideoGateway extends FakePreviewPlayerGateway {
  _FocusableVideoGateway(super.initial);

  final FocusNode videoFocus = FocusNode(debugLabel: 'video');

  @override
  Widget buildVideo(BuildContext context) =>
      Focus(focusNode: videoFocus, child: const SizedBox.expand());
}
