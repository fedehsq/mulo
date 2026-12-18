import 'package:amule_player/amule_player.dart';
import 'package:amule_player/src/gateway/surface_output.dart';
import 'package:flutter_test/flutter_test.dart';

const _surface = SurfaceRef(id: 1, wid: 0x7f001, width: 1920, height: 1080);
const _other = SurfaceRef(id: 2, wid: 0x7f002, width: 1920, height: 1080);

/// Runs [events] from [from], and returns the last state with every effect.
SurfaceTransition _run(List<SurfaceEvent> events, {SurfaceLink? from}) {
  var link = from ?? const SurfaceLink();
  final effects = <SurfaceEffect>[];
  for (final event in events) {
    final transition = reduceSurface(link, event);
    link = transition.link;
    effects.addAll(transition.effects);
  }
  return SurfaceTransition(link, effects);
}

/// Every mpv property set by [effects], in order.
List<MpvProperty> _properties(List<SurfaceEffect> effects) => [
  for (final effect in effects)
    if (effect is SetMpvProperties) ...effect.properties,
];

List<double> _votes(List<SurfaceEffect> effects) => [
  for (final effect in effects)
    if (effect is VoteFrameRate) effect.rate,
];

/// Each effect as a short word, to compare orders.
List<String> _shape(List<SurfaceEffect> effects) => [
  for (final effect in effects)
    switch (effect) {
      SetMpvProperties(:final properties)
          when properties == surfaceDetachSequence =>
        'detach',
      SetMpvProperties() => 'attach',
      VoteFrameRate(:final surfaceId) => 'vote $surfaceId',
      ReleaseSurface(:final surfaceId) => 'release $surfaceId',
    },
];

void main() {
  group('the mpv properties', () {
    test('the setup nulls the VO before anything, and selects the video', () {
      // media_kit's `Player` starts mpv with `vid=no`: without `vid=auto`
      // the surface output had no picture at all.
      expect(surfaceOutputSetup.first, ('vo', 'null'));
      expect(surfaceOutputSetup, contains(('vid', 'auto')));
      expect(surfaceOutputSetup, contains(('gpu-context', 'android')));
      // The decoders are `mpvOptionsFor`'s, at every load: a second writer
      // here would put back media_kit's list, with `mpeg4` in it.
      final names = [for (final (name, _) in surfaceOutputSetup) name];
      expect(names, isNot(contains('hwdec')));
      expect(names, isNot(contains('hwdec-codecs')));
    });

    test('attach: no VO, the size, the reference, then the VO', () {
      // A VO initialized before `wid` names a surface crashes libmpv, and the
      // size is read when the VO is created: the order is the contract.
      expect(surfaceAttachSequence(wid: 4242, width: 1280, height: 720), [
        ('vo', 'null'),
        ('android-surface-size', '1280x720'),
        ('wid', '4242'),
        ('vo', 'gpu'),
      ]);
    });

    test('attach with no size yet sends 1x1, as media_kit does', () {
      expect(surfaceAttachSequence(wid: 1, width: 0, height: -3)[1], (
        'android-surface-size',
        '1x1',
      ));
    });

    test('detach: the VO goes before the reference', () {
      expect(surfaceDetachSequence, [('vo', 'null'), ('wid', '0')]);
    });
  });

  group('the frame-rate vote', () {
    test('a video rate is voted as it is', () {
      expect(frameRateToVote('23.976024'), closeTo(23.976, 0.001));
      expect(frameRateToVote('30.000000'), 30);
      expect(frameRateToVote('10'), 10);
      expect(frameRateToVote('120'), 120);
    });

    test('no vote for what is not a video rate', () {
      for (final value in [
        null,
        '',
        'none',
        '0',
        '0.000000',
        '9.99',
        '-24',
        'nan',
        'NaN',
        'inf',
        '120.01',
        '250',
      ]) {
        expect(frameRateToVote(value), isNull, reason: '$value');
      }
    });
  });

  group('what reaches the UI over a surface', () {
    const playing = PreviewPlayback(
      position: Duration(milliseconds: 12100),
      duration: Duration(minutes: 57),
      playing: true,
    );

    test('a position in the same second is not published', () {
      // A Flutter frame per video frame over the SurfaceView cost the TCL
      // its cadence and two thirds of a core.
      expect(
        publishesOverSurface(
          playing,
          playing.copyWith(position: const Duration(milliseconds: 12999)),
        ),
        isFalse,
      );
    });

    test('a position in another second is', () {
      expect(
        publishesOverSurface(
          playing,
          playing.copyWith(position: const Duration(seconds: 13)),
        ),
        isTrue,
      );
      // Backwards too: a reload to an earlier point.
      expect(
        publishesOverSurface(
          playing,
          playing.copyWith(position: const Duration(seconds: 3)),
        ),
        isTrue,
      );
    });

    test('anything else always is, even within the second', () {
      for (final next in [
        playing.copyWith(playing: false),
        playing.copyWith(waiting: true),
        playing.copyWith(opening: true),
        playing.copyWith(error: () => 'failed'),
        playing.copyWith(duration: () => null),
      ]) {
        expect(publishesOverSurface(playing, next), isTrue, reason: '$next');
      }
    });
  });

  group('the surface lifecycle', () {
    test('a surface is attached, then the file\'s rate voted on it', () {
      final result = _run(const [
        SurfaceChanged(_surface),
        ContentRateChanged('23.976024'),
      ]);
      expect(_shape(result.effects), ['attach', 'vote 1']);
      expect(result.link.attached, _surface);
    });

    test('a rate known before the surface is voted when it arrives', () {
      // The file can open before the platform view has a surface.
      final result = _run(const [
        ContentRateChanged('25.000000'),
        SurfaceChanged(_surface),
      ]);
      expect(_shape(result.effects), ['attach', 'vote 1']);
      expect(_votes(result.effects), [25]);
    });

    test('a reload of the same file votes nothing again', () {
      // Each vote may switch the display mode, and blank the screen: 50
      // `reloadAt` in a row must not be 50 switches.
      final result = _run(const [
        SurfaceChanged(_surface),
        ContentRateChanged('23.976024'),
        ContentRateChanged('23.976024'),
        ContentRateChanged('23.976024'),
      ]);
      expect(_votes(result.effects), hasLength(1));
    });

    test('a resize of the same surface attaches again, and does not vote', () {
      final result = _run(const [
        SurfaceChanged(_surface),
        ContentRateChanged('23.976024'),
        SurfaceChanged(
          SurfaceRef(id: 1, wid: 0x7f001, width: 1280, height: 720),
        ),
      ]);
      expect(_shape(result.effects), ['attach', 'vote 1', 'attach']);
      expect(
        _properties(result.effects),
        contains(('android-surface-size', '1280x720')),
      );
    });

    test('another rate is voted; an invalid one votes nothing', () {
      final result = _run(const [
        SurfaceChanged(_surface),
        ContentRateChanged('23.976024'),
        ContentRateChanged(null),
        ContentRateChanged('250'),
        ContentRateChanged('30.000000'),
      ]);
      expect(_votes(result.effects), [closeTo(23.976, 0.001), 30]);
    });

    test('a new surface after a teardown votes again', () {
      final result = _run(const [
        SurfaceChanged(_surface),
        ContentRateChanged('23.976024'),
        SurfaceDestroyed(1),
        SurfaceChanged(_other),
      ]);
      expect(_shape(result.effects), [
        'attach',
        'vote 1',
        'detach',
        'release 1',
        'attach',
        'vote 2',
      ]);
    });

    test('a destroyed surface is released only after its detach', () {
      // Deleting the global reference while `wid` names it is a JNI
      // use-after-free the next time libmpv creates a VO.
      final result = _run(const [
        SurfaceChanged(_surface),
        SurfaceDestroyed(1),
      ]);
      expect(_shape(result.effects), ['attach', 'detach', 'release 1']);
      expect(result.link.attached, isNull);
    });

    test('a surface replaced without its destroy is detached and released', () {
      final result = _run(const [
        SurfaceChanged(_surface),
        SurfaceChanged(_other),
      ]);
      expect(_shape(result.effects), [
        'attach',
        'detach',
        'release 1',
        'attach',
      ]);
      expect(result.link.attached, _other);
    });

    test('a surface already released is never attached again', () {
      // Its view may still hold it (replaced by another view's surface, then
      // resized): its reference is deleted, and `wid` naming it would be a
      // use-after-free in libmpv.
      final result = _run(const [
        SurfaceChanged(_surface),
        SurfaceChanged(_other),
        SurfaceChanged(
          SurfaceRef(id: 1, wid: 0x7f001, width: 1280, height: 720),
        ),
      ]);
      expect(_shape(result.effects), [
        'attach',
        'detach',
        'release 1',
        'attach',
      ]);
      expect(result.link.attached, _other);
    });

    test('a surface mpv does not name is released at once, no detach', () {
      final result = _run(const [SurfaceChanged(_other), SurfaceDestroyed(1)]);
      expect(_shape(result.effects), ['attach', 'release 1']);
      expect(result.link.attached, _other);
    });

    test('the dispose detaches and releases, and nothing attaches after', () {
      final result = _run(const [
        SurfaceChanged(_surface),
        SurfaceOutputDisposed(),
        SurfaceChanged(_other),
        ContentRateChanged('24.000000'),
      ]);
      expect(_shape(result.effects), [
        'attach',
        'detach',
        'release 1',
        'release 2',
      ]);
      expect(result.link.attached, isNull);
    });

    test('a dispose with no surface sets nothing', () {
      final result = _run(const [SurfaceOutputDisposed()]);
      expect(result.effects, isEmpty);
      expect(result.link.disposed, isTrue);
    });

    test('in every sequence, mpv\'s surface is released after a detach', () {
      // The rule above, over a longer story: whenever the surface mpv draws
      // on is released, a detach came right before it. A release of one it
      // no longer names (1, destroyed after its replacement) needs none.
      var link = const SurfaceLink();
      var released = 0;
      for (final event in const [
        SurfaceChanged(_surface),
        ContentRateChanged('23.976024'),
        SurfaceChanged(_other),
        ContentRateChanged('30'),
        SurfaceDestroyed(1),
        SurfaceDestroyed(2),
        SurfaceChanged(SurfaceRef(id: 3, wid: 3, width: 1, height: 1)),
        SurfaceOutputDisposed(),
      ]) {
        final drawingOn = link.attached?.id;
        final transition = reduceSurface(link, event);
        final shape = _shape(transition.effects);
        final release = shape.indexOf('release $drawingOn');
        if (release >= 0) {
          released++;
          expect(release, greaterThan(0), reason: '$shape');
          expect(shape[release - 1], 'detach', reason: '$shape');
        }
        link = transition.link;
      }
      // 1 by its replacement, 2 by its destroy, 3 by the dispose.
      expect(released, 3);
      expect(link.attached, isNull);
    });
  });

  group('keep the screen on', () {
    const playing = PreviewPlayback(playing: true);
    const paused = PreviewPlayback();

    test('on while playing, off when paused or failed', () {
      // media_kit's wakelock lives in its `Video` widget, which the surface
      // output does not build: a film on the TV ended in the screensaver.
      expect(keepsScreenOnFor(playing), isTrue);
      expect(keepsScreenOnFor(paused), isFalse);
      expect(
        keepsScreenOnFor(const PreviewPlayback(playing: true, error: 'x')),
        isFalse,
      );
    });

    test('sent once per change, and again for a new surface', () {
      final on = keepScreenOnCall(sent: null, surfaceId: 1, playback: playing);
      expect(on, (1, true));
      expect(
        keepScreenOnCall(sent: on, surfaceId: 1, playback: playing),
        isNull,
      );
      expect(keepScreenOnCall(sent: on, surfaceId: 1, playback: paused), (
        1,
        false,
      ));
      expect(keepScreenOnCall(sent: on, surfaceId: 2, playback: playing), (
        2,
        true,
      ));
    });

    test('nothing without a surface, and no «off» for a view never on', () {
      expect(
        keepScreenOnCall(sent: null, surfaceId: null, playback: playing),
        isNull,
      );
      expect(
        keepScreenOnCall(sent: null, surfaceId: 1, playback: paused),
        isNull,
      );
    });
  });
}
