import 'dart:async';

import 'package:amule_player/amule_player.dart';
import 'package:amule_player/src/gateway/mpv_options.dart';
import 'package:amule_player/src/gateway/preview_load.dart';
import 'package:flutter_test/flutter_test.dart';

/// A fake mpv: keeps the properties set, and can ignore one (like a property
/// mpv rejects without media_kit saying so) or stop on a `setProperty` until
/// the test opens [gate].
class _FakeMpv {
  _FakeMpv({this.ignored, this.gate});

  final String? ignored;
  final Completer<void>? gate;
  final Map<String, String> properties = {
    // media_kit's defaults, the ones the options must replace.
    'access-references': 'yes',
    'demuxer-lavf-o': 'allowed_extensions=ALL,protocol_whitelist=[file,http]',
  };
  final List<String> opened = [];

  Future<void> setProperty(String name, String value) async {
    await gate?.future;
    if (name != ignored) properties[name] = value;
  }

  Future<String> getProperty(String name) async => properties[name] ?? '';
}

Future<String?> _load(
  _FakeMpv mpv, {
  String opens = 'media',
  bool Function()? superseded,
  Future<void> Function()? open,
}) => loadPreview(
  options: mpvOptionsFor(PreviewFormat.mp4),
  setProperty: mpv.setProperty,
  getProperty: mpv.getProperty,
  open: open ?? () async => mpv.opened.add(opens),
  superseded: superseded ?? () => false,
);

void main() {
  test('with the options in effect it opens, with no errors', () async {
    final mpv = _FakeMpv();
    expect(await _load(mpv), isNull);
    expect(mpv.opened, ['media']);
  });

  for (final name in mpvGuardedProperties) {
    test('$name ignored by mpv: it does not open, and says so', () async {
      final mpv = _FakeMpv(ignored: name);
      final error = await _load(mpv);
      expect(mpv.opened, isEmpty);
      expect(error, contains('mpv options not applied'));
    });
  }

  test('a player that throws becomes an error, not an exception', () async {
    final mpv = _FakeMpv();
    final error = await _load(
      mpv,
      open: () async => throw StateError('libmpv missing'),
    );
    expect(error, contains('libmpv missing'));
  });

  test('a stop between two awaits: no open, no error', () async {
    final gate = Completer<void>();
    final mpv = _FakeMpv(gate: gate);
    var stopped = false;
    final load = _load(mpv, superseded: () => stopped);
    stopped = true;
    gate.complete();
    expect(await load, isNull);
    expect(mpv.opened, isEmpty);
  });

  test(
    'references are opened for the playlist right before the open',
    () async {
      final mpv = _FakeMpv();
      String? atOpen;
      await _load(
        mpv,
        open: () async => atOpen = mpv.properties['access-references'],
      );
      expect(atOpen, 'yes');
    },
  );

  test('a stop while references are being opened: no open, and references '
      'closed again', () async {
    // The open used to set `yes` itself and then call `Player.open` with no
    // check in between: a stop arriving during that `setProperty` still
    // opened the file.
    final mpv = _FakeMpv();
    var stopped = false;
    final load = loadPreview(
      options: mpvOptionsFor(PreviewFormat.mp4),
      setProperty: (name, value) async {
        await mpv.setProperty(name, value);
        if (name == 'access-references' && value == 'yes') stopped = true;
      },
      getProperty: mpv.getProperty,
      open: () async => mpv.opened.add('media'),
      superseded: () => stopped,
    );
    expect(await load, isNull);
    expect(mpv.opened, isEmpty);
    expect(mpv.properties['access-references'], 'no');
  });

  test('an open that fails closes references again', () async {
    final mpv = _FakeMpv();
    final error = await _load(
      mpv,
      open: () async => throw StateError('libmpv missing'),
    );
    expect(error, contains('libmpv missing'));
    expect(mpv.properties['access-references'], 'no');
  });

  test('an old load finishing after a new one does not open at its stale '
      'time', () async {
    final oldGate = Completer<void>();
    final slow = _FakeMpv(gate: oldGate);
    final fast = _FakeMpv();
    final opened = <String>[];
    var generation = 0;

    final first = ++generation;
    final older = loadPreview(
      options: mpvOptionsFor(PreviewFormat.mp4),
      setProperty: slow.setProperty,
      getProperty: slow.getProperty,
      open: () async => opened.add('from 10 s'),
      superseded: () => first != generation,
    );
    final second = ++generation;
    await loadPreview(
      options: mpvOptionsFor(PreviewFormat.mp4),
      setProperty: fast.setProperty,
      getProperty: fast.getProperty,
      open: () async => opened.add('from 20 s'),
      superseded: () => second != generation,
    );
    oldGate.complete();
    await older;

    expect(opened, ['from 20 s']);
  });

  test('a superseded load\'s error reaches no one', () async {
    var superseded = false;
    final error = await _load(
      _FakeMpv(),
      superseded: () => superseded,
      open: () async {
        superseded = true;
        throw StateError('player disposed');
      },
    );
    expect(error, isNull);
  });

  group('LoadQueue', () {
    test('a load does not touch mpv until the previous one has finished '
        'opening', () async {
      // The gateway's case: A's `yes` and B's `no` (or A's hook's) must not
      // interleave. Every step goes into the log, in order.
      final queue = LoadQueue();
      final log = <String>[];
      final openGate = Completer<void>();
      final mpv = _FakeMpv();

      Future<String?> load(String name, {Completer<void>? gate}) => queue.run(
        () => loadPreview(
          options: mpvOptionsFor(PreviewFormat.mp4),
          setProperty: (key, value) async {
            if (key == 'access-references') log.add('$name set $value');
            await mpv.setProperty(key, value);
          },
          getProperty: mpv.getProperty,
          open: () async {
            await gate?.future;
            log.add('$name opened');
          },
          superseded: () => false,
        ),
      );

      final first = load('A', gate: openGate);
      final second = load('B');
      await pumpEventQueue();
      expect(log, [
        'A set no',
        'A set yes',
      ], reason: 'B waits for A to finish opening');

      openGate.complete();
      expect(await first, isNull);
      expect(await second, isNull);
      expect(log, [
        'A set no',
        'A set yes',
        'A opened',
        'B set no',
        'B set yes',
        'B opened',
      ]);
    });

    test('superseded while waiting for its turn: it opens nothing', () async {
      final queue = LoadQueue();
      final gate = Completer<void>();
      final mpv = _FakeMpv();
      var stopped = false;

      final first = queue.run(() => _load(mpv, open: () => gate.future));
      final queued = queue.run(
        () => _load(mpv, opens: 'queued', superseded: () => stopped),
      );
      stopped = true;
      gate.complete();

      expect(await first, isNull);
      expect(await queued, isNull);
      expect(mpv.opened, isEmpty);
    });

    test('a load that throws does not stop the queue', () async {
      final queue = LoadQueue();
      final failed = queue.run<String?>(() async => throw StateError('broken'));
      final next = queue.run(() async => 'next');

      await expectLater(failed, throwsStateError);
      expect(await next, 'next');
    });
  });
}
