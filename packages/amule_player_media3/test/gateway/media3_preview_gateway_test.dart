import 'dart:async';

import 'package:amule_player/amule_player.dart';
import 'package:amule_player/testing.dart';
import 'package:amule_player_media3/amule_player_media3.dart';
import 'package:amule_player_media3/testing.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

final _url = Uri.parse('http://127.0.0.1:40000/abc/media.mkv');

/// A DivX 3 AVI to Media3: its audio only.
const _audioOnly = Media3Tracks(
  hasVideo: false,
  videoSupported: false,
  hasAudio: true,
  audioSupported: true,
  seekable: true,
  duration: Duration(minutes: 40),
);

void main() {
  late FakeMedia3Bridge bridge;
  late List<FakePreviewPlayerGateway> mpvs;
  late List<String> reasons;
  late Media3PreviewGateway gateway;
  late List<PreviewPlayback> published;

  setUp(() {
    bridge = FakeMedia3Bridge();
    mpvs = [];
    reasons = [];
    published = [];
    gateway = Media3PreviewGateway(
      fallback: () {
        final mpv = FakePreviewPlayerGateway();
        mpvs.add(mpv);
        return mpv;
      },
      onFallback: reasons.add,
      testBridge: bridge,
    );
    gateway.playback.addListener(() => published.add(gateway.playback.value));
  });

  Future<void> openFile({Duration start = Duration.zero}) =>
      gateway.open(_url, format: PreviewFormat.matroska, start: start);

  void ready({Duration position = Duration.zero, bool playing = true}) =>
      bridge.listener.onState(
        bridge.lastRequest,
        Media3State.ready,
        playWhenReady: playing,
        position: position,
      );

  test('open creates one player and prepares the file, paused, with the '
      'opening state published', () async {
    await openFile(start: const Duration(seconds: 30));

    expect(bridge.methods, ['create', 'open']);
    expect(bridge.calls.last.$2, [1, _url, const Duration(seconds: 30), 1]);
    expect(gateway.playback.value.opening, isTrue);
    expect(gateway.playback.value.waiting, isTrue);
    expect(gateway.playback.value.position, const Duration(seconds: 30));
  });

  test('playable tracks: Media3 keeps the file, starts it, and the first '
      'ready ends the opening', () async {
    await openFile();
    bridge.listener.onTracks(
      bridge.lastRequest,
      FakeMedia3Bridge.playableTracks,
    );
    await pumpEventQueue();
    // Kept, but not started: the view has no surface yet.
    expect(bridge.methods, isNot(contains('setPlaying')));

    bridge.listener.onSurfaceReady();
    await pumpEventQueue();
    expect(bridge.calls.last.$1, 'setPlaying');
    expect(bridge.calls.last.$2, [1, true]);
    expect(gateway.playback.value.duration, const Duration(minutes: 52));
    expect(gateway.playback.value.opening, isTrue);

    ready(position: const Duration(milliseconds: 400));
    expect(gateway.playback.value.opening, isFalse);
    expect(gateway.playback.value.waiting, isFalse);
    expect(gateway.playback.value.playing, isTrue);
    expect(mpvs, isEmpty, reason: 'no libmpv for a file Media3 plays');
  });

  test('Media3 starts only once its view has a surface, with what the person '
      'asked meanwhile', () async {
    // Tunneled, the video renderer counts as ready without a codec: started
    // before the surface, the sound would run while the picture waited, and
    // the picture would then skip to a keyframe.
    await openFile();
    bridge.listener.onTracks(
      bridge.lastRequest,
      FakeMedia3Bridge.playableTracks,
    );
    await gateway.playOrPause();
    await pumpEventQueue();
    expect(bridge.methods, isNot(contains('setPlaying')));

    bridge.listener.onSurfaceReady();
    await pumpEventQueue();
    expect(bridge.calls.last.$1, 'setPlaying');
    expect(bridge.calls.last.$2, [1, false], reason: 'paused meanwhile');
  });

  test('a surface before the decision starts nothing', () async {
    await openFile();
    bridge.listener.onSurfaceReady();
    await pumpEventQueue();
    expect(bridge.methods, isNot(contains('setPlaying')));
  });

  test(
    'dispose while the player is being created releases it once created',
    () async {
      bridge.holdCreate = Completer<void>();
      final opening = openFile();
      await pumpEventQueue();
      final disposing = gateway.dispose();
      bridge.holdCreate!.complete();
      await opening;
      await disposing;

      expect(bridge.methods, ['create', 'release']);
    },
  );

  test('reloadAt after stop opens the file again, as mpv\'s does, and the '
      'opening can end', () async {
    await openFile();
    bridge.listener.onTracks(
      bridge.lastRequest,
      FakeMedia3Bridge.playableTracks,
    );
    await gateway.stop();
    await gateway.reloadAt(const Duration(minutes: 7));

    expect(bridge.calls.last.$1, 'open');
    expect(bridge.calls.last.$2[2], const Duration(minutes: 7));
    expect(gateway.playback.value.duration, const Duration(minutes: 52));
    bridge.listener.onTracks(
      bridge.lastRequest,
      FakeMedia3Bridge.playableTracks,
    );
    bridge.listener.onSurfaceReady();
    ready(position: const Duration(minutes: 7));
    expect(gateway.playback.value.opening, isFalse);
  });

  test('before the decision Media3\'s state is not published', () async {
    await openFile();
    ready();

    expect(gateway.playback.value.opening, isTrue);
    expect(gateway.playback.value.waiting, isTrue);
  });

  test('a fallback: Media3 released before mpv opens, at the last requested '
      'position, and no published state carries an error', () async {
    await openFile();
    // A seek during the opening counts.
    await gateway.reloadAt(const Duration(minutes: 3));
    bridge.listener.onTracks(bridge.lastRequest, _audioOnly);
    await pumpEventQueue();

    expect(bridge.methods.last, 'release');
    expect(mpvs, hasLength(1));
    expect(mpvs.single.opens.single.start, const Duration(minutes: 3));
    expect(mpvs.single.opens.single.url, _url);
    expect(mpvs.single.opens.single.format, PreviewFormat.matroska);
    expect(reasons.single, contains('video'));
    expect([for (final p in published) p.error], everyElement(isNull));
    expect(
      published,
      everyElement(predicate<PreviewPlayback>((p) => p.opening)),
      reason: 'the opening state lasts until mpv says otherwise',
    );

    // From now on mpv's state is the gateway's, and its calls go there.
    mpvs.single.push(const PreviewPlayback(playing: true));
    expect(gateway.playback.value.playing, isTrue);
    await gateway.reloadAt(const Duration(minutes: 5));
    await gateway.playOrPause();
    expect(mpvs.single.reloads, [const Duration(minutes: 5)]);
    expect(mpvs.single.playOrPauseCalls, 1);
    expect(bridge.methods.where((m) => m == 'seekTo'), hasLength(1));
  });

  test('a parsing error before the first frame falls back; an I/O error does '
      'not', () async {
    await openFile();
    bridge.listener.onError(bridge.lastRequest, 3001, 'malformed');
    await pumpEventQueue();
    expect(mpvs, hasLength(1));
    expect([for (final p in published) p.error], everyElement(isNull));

    // A new gateway, the phone saying stop: an error, as mpv would have.
    final other = Media3PreviewGateway(
      fallback: () => throw StateError('no fallback for an I/O error'),
      testBridge: bridge,
    );
    await other.open(_url, format: PreviewFormat.matroska);
    bridge.listener.onError(bridge.lastRequest, 2004, 'Response code: 409');
    await pumpEventQueue();
    expect(other.playback.value.error, contains('2004'));
    expect(other.playback.value.waiting, isFalse);
  });

  test('an error after the first ready is an error, not a fallback', () async {
    await openFile();
    bridge.listener.onTracks(
      bridge.lastRequest,
      FakeMedia3Bridge.playableTracks,
    );
    ready();
    bridge.listener.onError(bridge.lastRequest, 4001, 'decoder');
    await pumpEventQueue();

    expect(mpvs, isEmpty);
    expect(gateway.playback.value.error, contains('4001'));
  });

  test('a seek is one seekTo with a new request, and a state of the older '
      'request is dropped', () async {
    await openFile();
    bridge.listener.onTracks(
      bridge.lastRequest,
      FakeMedia3Bridge.playableTracks,
    );
    ready(position: const Duration(seconds: 10));
    final before = bridge.lastRequest;

    await gateway.reloadAt(const Duration(minutes: 20));
    expect(bridge.calls.last.$1, 'seekTo');
    expect(bridge.lastRequest, greaterThan(before));
    expect(gateway.playback.value.opening, isTrue);

    // The tick of the old position, sent before Kotlin saw the seek.
    bridge.listener.onState(
      before,
      Media3State.ready,
      playWhenReady: true,
      position: const Duration(seconds: 11),
    );
    expect(gateway.playback.value.opening, isTrue);
    expect(gateway.playback.value.position, const Duration(minutes: 20));

    ready(position: const Duration(minutes: 20));
    expect(gateway.playback.value.opening, isFalse);
  });

  test('stop during the fallback opens nothing', () async {
    await openFile();
    bridge.holdRelease = Completer<void>();
    bridge.listener.onTracks(bridge.lastRequest, _audioOnly);
    await pumpEventQueue();
    await gateway.stop();
    bridge.holdRelease!.complete();
    await pumpEventQueue();

    expect(mpvs, isEmpty);
    expect(reasons, isEmpty);
  });

  test('dispose during the fallback opens nothing', () async {
    await openFile();
    bridge.holdRelease = Completer<void>();
    bridge.listener.onTracks(bridge.lastRequest, _audioOnly);
    await pumpEventQueue();
    final disposing = gateway.dispose();
    bridge.holdRelease!.complete();
    await disposing;
    await pumpEventQueue();

    expect(mpvs, isEmpty);
  });

  test('dispose releases Media3, or the mpv it fell back to', () async {
    await openFile();
    bridge.listener.onTracks(bridge.lastRequest, _audioOnly);
    await pumpEventQueue();
    await gateway.dispose();

    expect(bridge.methods.where((m) => m == 'release'), hasLength(1));
    expect(mpvs.single.disposed, isTrue);
  });

  test('the fallback runs once per open', () async {
    await openFile();
    // Both from Kotlin, before the gateway stops listening.
    final kotlin = bridge.listener;
    kotlin.onTracks(bridge.lastRequest, _audioOnly);
    kotlin.onError(bridge.lastRequest, 3001, 'malformed');
    await pumpEventQueue();

    expect(mpvs, hasLength(1));
  });

  testWidgets('the view: nothing before the decision, Media3\'s in the '
      'video\'s box once kept, mpv\'s after a fallback', (tester) async {
    Future<void> show() => tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Builder(builder: gateway.buildVideo),
      ),
    );
    await show();
    await tester.runAsync(openFile);
    await tester.pump();
    expect(find.byKey(const ValueKey('media3-view-1')), findsNothing);

    bridge.listener.onVideoSize(1280, 544, 1);
    bridge.listener.onTracks(
      bridge.lastRequest,
      FakeMedia3Bridge.playableTracks,
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('media3-view-1')), findsOneWidget);
    final box = tester.widget<AspectRatio>(find.byType(AspectRatio));
    expect(box.aspectRatio, closeTo(1280 / 544, 1e-9));

    // The same file again, refused this time.
    await tester.runAsync(openFile);
    await tester.pump();
    expect(
      find.byKey(const ValueKey('media3-view-1')),
      findsNothing,
      reason: 'a new open shows nothing until it is decided',
    );
    bridge.listener.onTracks(bridge.lastRequest, _audioOnly);
    await tester.runAsync(pumpEventQueue);
    await tester.pump();
    expect(find.byKey(const ValueKey('media3-view-1')), findsNothing);
    expect(mpvs, hasLength(1));
  });
}
