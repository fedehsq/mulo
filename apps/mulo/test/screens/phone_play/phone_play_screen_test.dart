import 'package:amule_player/amule_player.dart';
import 'package:amule_player/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mule/providers/amule_providers.dart';
import 'package:mule/providers/retry_policy.dart';
import 'package:mule/router/router.dart';
import 'package:mule/router/routes.dart';
import 'package:mulo_shared/models/phone_playback_state.dart';
import 'package:mulo_shared/testing.dart';

import '../../support/harness.dart';
import '../../support/localization.dart';
import '../../support/pump.dart';

/// The playback held in a state the test chooses, with the fake player: the
/// real path (proxy, phone) is tested in the controller's test.
class _FixedPlayback extends PhonePlayback {
  _FixedPlayback(this._state, this._player, [this._builds]);

  final PhonePlaybackState _state;
  final PreviewPlayerGateway _player;
  final List<void>? _builds;

  @override
  PhonePlaybackState build(String pin, String fileId) {
    _builds?.add(null);
    return _state;
  }

  @override
  PreviewPlayerGateway get player => _player;
}

void main() {
  Future<void> pumpPlay(
    WidgetTester tester,
    PhonePlaybackState state, {
    List<void>? builds,
  }) async {
    final router = createRouter(
      phoneClient: true,
      stubs: {Routes.home: (context, state) => const Text('stub casa')},
    );
    addTearDown(router.dispose);
    final player = FakePreviewPlayerGateway();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...engineOverrides(),
          phonePlaybackProvider.overrideWith2(
            (_) => _FixedPlayback(state, player, builds),
          ),
        ],
        retry: noAutomaticRetry,
        child: localizedRouterApp(router),
      ),
    );
    router.go(Routes.phonePlayOf(testPhonePin, testPhoneFile().id));
    await pumpFrames(tester);
  }

  testWidgets('the file in the player, with the whole bar available', (
    tester,
  ) async {
    await pumpPlay(
      tester,
      PhonePlaybackState(
        phase: PhonePlaybackPhase.playing,
        file: testPhoneFile(),
      ),
    );

    expect(find.text('Film.mkv'), findsOneWidget);
    final view = tester.widget<PreviewPlayerView>(
      find.byType(PreviewPlayerView),
    );
    expect(view.available, const [PreviewRange(start: 0, end: 1)]);
  });

  testWidgets('while opening, says so', (tester) async {
    await pumpPlay(
      tester,
      const PhonePlaybackState(phase: PhonePlaybackPhase.opening),
    );

    expect(find.text('Apro il file dal telefono…'), findsOneWidget);
    expect(find.byType(PreviewPlayerView), findsNothing);
  });

  testWidgets('a vanished file or a lost phone do not open the player', (
    tester,
  ) async {
    await pumpPlay(
      tester,
      const PhonePlaybackState(phase: PhonePlaybackPhase.fileGone),
    );
    expect(find.text('Il file non è più sul telefono.'), findsOneWidget);

    await pumpPlay(
      tester,
      const PhonePlaybackState(phase: PhonePlaybackPhase.notFound),
    );
    expect(find.textContaining('Non trovo il telefono:'), findsOneWidget);
    expect(find.byType(PreviewPlayerView), findsNothing);

    await pumpPlay(
      tester,
      const PhonePlaybackState(phase: PhonePlaybackPhase.failed),
    );
    expect(
      find.textContaining('Non riesco ad aprire il file dal telefono'),
      findsOneWidget,
    );
  });

  testWidgets('the phone stopped it: says so, and «Riprendi» reopens a '
      'new playback', (tester) async {
    final builds = <void>[];
    await pumpPlay(
      tester,
      PhonePlaybackState(
        phase: PhonePlaybackPhase.stoppedByPhone,
        file: testPhoneFile(),
      ),
      builds: builds,
    );

    expect(
      find.text('Il telefono ha interrotto la riproduzione.'),
      findsOneWidget,
    );
    expect(find.byType(PreviewPlayerView), findsNothing);
    expect(builds, hasLength(1));

    await tester.tap(find.text('Riprendi'));
    await pumpFrames(tester);

    expect(builds, hasLength(2));
  });
}
