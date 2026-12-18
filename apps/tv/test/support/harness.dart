import 'package:amule_lan/amule_lan.dart' show LanStreamProxy;
import 'package:amule_player/amule_player.dart';
import 'package:amule_player/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hooks_riverpod/misc.dart';
import 'package:material_ui/material_ui.dart' show Size;
import 'package:mulo_shared/services/paired_phones_service.dart';
import 'package:mulo_shared/services/phone_pairing_session.dart';
import 'package:mulo_shared/services/phone_playback_controller.dart';
import 'package:mulo_shared/testing.dart';
import 'package:mulo_tv/providers/paired_phones_service.dart';
import 'package:mulo_tv/providers/phone_pairing_session_factory.dart';
import 'package:mulo_tv/providers/phone_playbacks.dart';
import 'package:mulo_tv/providers/retry_policy.dart';
import 'package:mulo_tv/router/router.dart';
import 'package:mulo_tv/services/phone_playbacks.dart';

import 'localization.dart';
import 'pump.dart';

/// The TV's overrides, written once: the fake phones, a pairing on the fake
/// listener and a playback on the fake player (or [playbacks], if the test
/// wants to hold them).
List<Override> tvOverrides({
  required PairedPhonesService phones,
  FakePairingListener? listener,
  PreviewPlayerGateway? player,
  LanStreamProxy? proxy,
  PhonePlaybacks? playbacks,
  DateTime Function()? now,
}) => [
  pairedPhonesServiceProvider.overrideWithValue(phones),
  phonePairingSessionFactoryProvider.overrideWithValue(
    () => PhonePairingSession(
      listener: listener ?? FakePairingListener(),
      onPaired: () {},
      now: now,
    ),
  ),
  phonePlaybacksProvider.overrideWithValue(
    playbacks ??
        PhonePlaybacks(
          (pin, fileId) => PhonePlaybackController(
            pin: pin,
            fileId: fileId,
            phones: phones,
            player: player ?? FakePreviewPlayerGateway(),
            proxy: proxy,
          ),
        ),
  ),
];

/// The TV with the real router, the destinations in [stubs] replaced, open at
/// [location]. The test that built the router disposes it.
Future<GoRouter> pumpTv(
  WidgetTester tester, {
  required List<Override> overrides,
  Map<String, GoRouterWidgetBuilder> stubs = const {},
  String? location,
}) async {
  // A 1080p TV's screen: 960×540 dp. The tests' default surface (800×600) is
  // not a TV, and a layout that fits there may not fit here.
  tester.view
    ..physicalSize = const Size(1920, 1080)
    ..devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final router = createRouter(stubs: stubs);
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      retry: noAutomaticRetry,
      child: localizedRouterApp(router),
    ),
  );
  await pumpFrames(tester);
  if (location != null) {
    router.go(location);
    await pumpFrames(tester);
  }
  return router;
}
