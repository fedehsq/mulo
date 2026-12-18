import 'dart:async';

import 'package:amule_player/amule_player.dart';
import 'package:amule_player/testing.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Opacity;
import 'package:mulo_shared/models/phone_playback_state.dart';
import 'package:mulo_shared/services/phone_playback_controller.dart';
import 'package:mulo_shared/testing.dart';
import 'package:mulo_tv/models/tv_playback.dart';
import 'package:mulo_tv/providers/tv_providers.dart';
import 'package:mulo_tv/router/routes.dart';
import 'package:mulo_tv/services/phone_playbacks.dart';

import '../../support/fake_proxy.dart';
import '../../support/focus.dart';
import '../../support/harness.dart';
import '../../support/pump.dart';

/// The playback held in a state the test picks, with the fake player: the
/// real path (proxy, phone) is tried in the controller's test, in
/// `mulo_shared`.
class _FixedPlayback extends PhonePlayback {
  _FixedPlayback(this._state, this._player);

  final PhonePlaybackState _state;
  final PreviewPlayerGateway _player;

  @override
  TvPlayback build(String pin, String fileId) => TvPlayback(_state);

  @override
  PreviewPlayerGateway get player => _player;
}

void main() {
  final location = Routes.phonePlayOf(testPhonePin, testPhoneFile().id);

  testWidgets('a phone that does not answer says so', (tester) async {
    await pumpTv(
      tester,
      overrides: tvOverrides(phones: FakePairedPhonesService()),
      location: location,
    );

    expect(find.textContaining('Non trovo il telefono'), findsOneWidget);
    expect(find.byType(PreviewPlayerView), findsNothing);
  });

  testWidgets('right after the player opens, OK and the play/pause key pause '
      'and resume', (tester) async {
    final player = FakePreviewPlayerGateway();
    await pumpTv(
      tester,
      overrides: [
        ...tvOverrides(phones: FakePairedPhonesService()),
        phonePlaybackProvider.overrideWith2(
          (_) => _FixedPlayback(
            PhonePlaybackState(
              phase: PhonePlaybackPhase.playing,
              file: testPhoneFile(),
            ),
            player,
          ),
        ),
      ],
      location: location,
    );

    expect(find.byType(PreviewPlayerView), findsOneWidget);

    // No control of the player has the focus yet: the whole player has it.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.sendKeyEvent(LogicalKeyboardKey.mediaPlayPause);
    await tester.pump();

    expect(player.playOrPauseCalls, 2);
  });

  testWidgets('the controls disappear while the video plays; OK brings them '
      'back without pausing, and the second OK pauses', (tester) async {
    final player = FakePreviewPlayerGateway(
      const PreviewPlayback(duration: Duration(minutes: 10), playing: true),
    );
    await pumpTv(
      tester,
      overrides: [
        ...tvOverrides(phones: FakePairedPhonesService()),
        phonePlaybackProvider.overrideWith2(
          (_) => _FixedPlayback(
            PhonePlaybackState(
              phase: PhonePlaybackPhase.playing,
              file: testPhoneFile(),
            ),
            player,
          ),
        ),
      ],
      location: location,
    );
    bool controlsShown() =>
        tester
            .widget<Opacity>(
              find.ancestor(
                of: find.byType(PreviewRangeBar),
                matching: find.byType(Opacity),
              ),
            )
            .opacity >
        0;
    expect(controlsShown(), isTrue);

    await tester.pump(const Duration(seconds: 5));
    expect(controlsShown(), isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(controlsShown(), isTrue);
    expect(player.playOrPauseCalls, 0);

    // The focus is back on the whole player: OK plays/pauses.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(player.playOrPauseCalls, 1);
  });

  testWidgets('"back" closes the player and the proxy', (tester) async {
    final player = FakePreviewPlayerGateway();
    final proxy = FakeStreamProxy();
    final router = await pumpTv(
      tester,
      overrides: tvOverrides(
        phones: FakePairedPhonesService(phones: [testPhone()]),
        player: player,
        proxy: proxy,
      ),
    );
    unawaited(router.push<void>(location));
    await pumpFrames(tester);
    expect(player.disposed, isFalse);

    await tester.binding.handlePopRoute();
    await pumpFrames(tester);

    expect(find.text('Galaxy di casa'), findsOneWidget);
    expect(player.disposed, isTrue);
    expect(proxy.stops, greaterThan(0));
  });

  testWidgets(
    'closed in the background: says so, and OK reopens it from the start',
    (tester) async {
      final players = <FakePreviewPlayerGateway>[];
      final phones = FakePairedPhonesService();
      final playbacks = PhonePlaybacks((pin, fileId) {
        final player = FakePreviewPlayerGateway();
        players.add(player);
        return PhonePlaybackController(
          pin: pin,
          fileId: fileId,
          phones: phones,
          player: player,
          proxy: FakeStreamProxy(),
        );
      });
      await pumpTv(
        tester,
        overrides: tvOverrides(phones: phones, playbacks: playbacks),
        location: location,
      );
      expect(players, hasLength(1));

      await playbacks.suspend();
      await pumpFrames(tester);

      expect(players.single.disposed, isTrue);
      expect(
        find.textContaining('quando sei uscito dall\'app'),
        findsOneWidget,
      );
      expect(focusedText(), 'Riprendi');

      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await pumpFrames(tester);

      expect(players, hasLength(2));
      expect(players.last.disposed, isFalse);
      expect(find.textContaining('quando sei uscito dall\'app'), findsNothing);
    },
  );

  testWidgets('the phone stopped it: says so, the player stops, and OK '
      'reopens from the start', (tester) async {
    final players = <FakePreviewPlayerGateway>[];
    final proxies = <FakeStreamProxy>[];
    final phones = FakePairedPhonesService();
    final playbacks = PhonePlaybacks((pin, fileId) {
      final player = FakePreviewPlayerGateway();
      final proxy = FakeStreamProxy();
      players.add(player);
      proxies.add(proxy);
      return PhonePlaybackController(
        pin: pin,
        fileId: fileId,
        phones: phones,
        player: player,
        proxy: proxy,
      );
    });
    await pumpTv(
      tester,
      overrides: tvOverrides(phones: phones, playbacks: playbacks),
      location: location,
    );
    expect(players, hasLength(1));

    proxies.single.stopByPhone();
    await pumpFrames(tester);

    expect(players.single.stops, 1);
    expect(
      find.text('Il telefono ha interrotto la riproduzione.'),
      findsOneWidget,
    );
    expect(focusedText(), 'Riprendi');

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await pumpFrames(tester);

    expect(players, hasLength(2));
    expect(players.first.disposed, isTrue);
    expect(
      find.text('Il telefono ha interrotto la riproduzione.'),
      findsNothing,
    );
  });
}
