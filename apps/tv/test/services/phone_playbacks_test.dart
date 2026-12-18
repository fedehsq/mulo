import 'dart:async';

import 'package:amule_player/testing.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mulo_shared/services/phone_playback_controller.dart';
import 'package:mulo_shared/testing.dart';
import 'package:mulo_tv/services/phone_playbacks.dart';

import '../support/fake_proxy.dart';

// A player whose teardown lasts until the test lets it end: what a release or
// a suspension still in flight at exit looks like.
class _SlowTeardownPlayer extends FakePreviewPlayerGateway {
  final Completer<void> teardown = Completer<void>();

  @override
  Future<void> dispose() async {
    await teardown.future;
    await super.dispose();
  }
}

void main() {
  late List<FakePreviewPlayerGateway> players;
  late FakeStreamProxy proxy;
  late PhonePlaybacks playbacks;

  setUp(() {
    players = [];
    proxy = FakeStreamProxy();
    playbacks = PhonePlaybacks((pin, fileId) {
      final player = FakePreviewPlayerGateway();
      players.add(player);
      return PhonePlaybackController(
        pin: pin,
        fileId: fileId,
        phones: FakePairedPhonesService(),
        player: player,
        proxy: proxy,
      );
    });
  });

  test('in the background the open file closes, player and proxy, and stays '
      'marked as suspended', () async {
    final controller = playbacks.open(testPhonePin, testPhoneFile().id);

    await playbacks.suspend();

    expect(players.single.disposed, isTrue);
    expect(proxy.stops, 1);
    expect(playbacks.suspended.value, same(controller));
  });

  test('nothing open: the background touches nothing', () async {
    final controller = playbacks.open(testPhonePin, testPhoneFile().id);
    await playbacks.suspend();
    // Back in the foreground without reopening, and away again: it is already
    // closed.
    await playbacks.suspend();

    expect(proxy.stops, 1);
    expect(playbacks.suspended.value, same(controller));
  });

  test('exiting closes the open file, without marking it suspended', () async {
    playbacks.open(testPhonePin, testPhoneFile().id);

    await playbacks.close();

    expect(players.single.disposed, isTrue);
    expect(playbacks.suspended.value, isNull);
  });

  test('a playback its screen released is forgotten: the background and the '
      'exit hold nothing', () async {
    final controller = playbacks.open(testPhonePin, testPhoneFile().id);

    await playbacks.release(controller);
    await playbacks.suspend();
    await playbacks.close();

    expect(players.single.disposed, isTrue);
    expect(proxy.stops, 1);
    expect(playbacks.suspended.value, isNull);
  });

  test('releasing a suspended playback clears the mark', () async {
    final controller = playbacks.open(testPhonePin, testPhoneFile().id);
    await playbacks.suspend();

    await playbacks.release(controller);

    expect(playbacks.suspended.value, isNull);
  });

  test('opening again clears the suspended mark', () async {
    playbacks.open(testPhonePin, testPhoneFile().id);
    await playbacks.suspend();

    playbacks.open(testPhonePin, testPhoneFile().id);

    expect(playbacks.suspended.value, isNull);
  });

  group('exit with a teardown still running', () {
    late List<_SlowTeardownPlayer> slow;

    setUp(() {
      slow = [];
      playbacks = PhonePlaybacks((pin, fileId) {
        final player = _SlowTeardownPlayer();
        slow.add(player);
        return PhonePlaybackController(
          pin: pin,
          fileId: fileId,
          phones: FakePairedPhonesService(),
          player: player,
          proxy: proxy,
        );
      });
    });

    for (final (what, start)
        in <(String, void Function(PhonePlaybackController))>[
          ('released by its screen', (c) => unawaited(playbacks.release(c))),
          (
            'suspended in the background',
            (c) => unawaited(playbacks.suspend()),
          ),
        ]) {
      test('$what: the exit waits for it to finish', () async {
        final controller = playbacks.open(testPhonePin, testPhoneFile().id);
        start(controller);

        var closed = false;
        final closing = playbacks.close().then((_) => closed = true);
        await pumpEventQueue();
        expect(closed, isFalse);

        slow.single.teardown.complete();
        await closing;
        expect(slow.single.disposed, isTrue);
      });
    }

    test('one that never ends holds the exit for '
        '$phonePlaybacksCloseTimeout at most', () {
      fakeAsync((async) {
        final controller = playbacks.open(testPhonePin, testPhoneFile().id);
        unawaited(playbacks.release(controller));

        var closed = false;
        unawaited(playbacks.close().then((_) => closed = true));
        async.elapse(
          phonePlaybacksCloseTimeout - const Duration(milliseconds: 1),
        );
        expect(closed, isFalse);
        async.elapse(const Duration(milliseconds: 1));
        expect(closed, isTrue);
      });
    });
  });
}
