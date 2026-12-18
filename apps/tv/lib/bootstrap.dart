import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:amule_lan/amule_lan.dart';
import 'package:amule_player/amule_player.dart';
import 'package:amule_player_media3/amule_player_media3.dart';
import 'package:flutter/widgets.dart';
// `Override` is not in hooks_riverpod's main barrel (3.3): only misc.dart
// exports it.
import 'package:hooks_riverpod/misc.dart';
import 'package:mulo_shared/config/storage_keys.dart';
import 'package:mulo_shared/repositories/paired_phone_repository.dart';
import 'package:mulo_shared/services/paired_phones_service.dart';
import 'package:mulo_shared/services/phone_pairing_session.dart';
import 'package:mulo_shared/services/phone_playback_controller.dart';

import 'config/env.dart';
import 'providers/app_router.dart';
import 'providers/paired_phones_service.dart';
import 'providers/phone_pairing_session_factory.dart';
import 'providers/phone_playbacks.dart';
import 'router/router.dart';
import 'services/app_logger.dart';
import 'services/phone_playbacks.dart';

/// The TV's composition root: builds the dependencies and hands them to
/// Riverpod as overrides.
///
/// Only the client side of home sharing: no engine, no `Dio` (the TV talks to
/// the phones with `amule_lan`'s pinned client, and to nobody else).
Future<List<Override>> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();

  // First: what is built afterwards may want it. Off outside debug by
  // construction — see `buildAppLogger()`.
  final logger = buildAppLogger();

  // libmpv (through media_kit) is initialized once, before building a
  // player: Media3's gateway falls back to it.
  await initializePreviewPlayer();

  const lanClients = PinnedHttpClientFactory();
  final repository = PairedPhoneRepository(key: pairedPhonesKey);
  final phones = PairedPhonesService(
    repository: repository,
    // On demand, not always on: a phone is searched for only when the last
    // address does not answer (protocol, §11). Multicast arrives thanks to the
    // lock `MainActivity` holds in the foreground.
    discovery: PhoneDiscoveryService(
      clients: lanClients,
      browser: const MulticastDnsBrowser(),
    ),
    clients: lanClients,
    logger: logger,
  );
  unawaited(phones.reload());

  // One LAN listener per QR screen, closed with it.
  PhonePairingSession pairingSession() => PhonePairingSession(
    listener: PairingListenerService(
      scheme: Env.pairingScheme,
      deviceName: Env.pairingDeviceName,
      clients: lanClients,
      store: repository,
    ),
    onPaired: () => unawaited(phones.reload()),
  );

  // One player per open file, closed with its screen: it decodes files that
  // came from strangers, and must not stay in memory afterwards. And
  // remembered, so that going to the background and exiting close it even
  // with the screen still mounted (see `PhonePlaybacks`).
  final playbacks = PhonePlaybacks(
    (pin, fileId) => PhonePlaybackController(
      pin: pin,
      fileId: fileId,
      phones: phones,
      // Media3 first, tunneled where the TV allows: on the TCL only a
      // tunneled video reaches the video plane, and with it the TV's own
      // cadence (see `docs/plans/tv_video_plane.md`, sections 10 and 11).
      // A file Media3 refuses falls back to mpv, on a SurfaceView with the
      // content's rate voted on it, not on a texture: through a texture a
      // TV composes the video at its idle rate (50 Hz on the TCL), and 24p
      // files judder. The TV runs on Android only, so no question about the
      // platform: going back to mpv alone is passing the fallback's gateway
      // here instead.
      player: Media3PreviewGateway(
        fallback: () =>
            MediaKitPreviewGateway(output: PreviewVideoOutput.surface),
        // The only trace of which player plays: the person does not need
        // to know.
        onFallback: (reason) => logger.i('Playing with mpv: $reason'),
      ),
      logger: logger,
    ),
    logger: logger,
  );

  // It registers itself with the binding, which keeps it alive as long as the
  // process: that is why nobody keeps it or disposes it.
  listenToAppLifecycle(
    onBackground: () => unawaited(playbacks.suspend()),
    onExit: playbacks.close,
  );

  // The router is born here and not in a provider: it has a lifecycle. No
  // `dispose`: it lives as long as the process.
  final router = createRouter();

  return [
    pairedPhonesServiceProvider.overrideWithValue(phones),
    phonePairingSessionFactoryProvider.overrideWithValue(pairingSession),
    phonePlaybacksProvider.overrideWithValue(playbacks),
    appRouterProvider.overrideWithValue(router),
  ];
}

/// Wires the app's lifecycle to the player.
///
/// `onHide` and not `onPause`, as in the phone app: `hidden` sits between
/// `inactive` and `paused` on every platform, and the remote's «Home» goes
/// through it. [onExit] arrives when Flutter's engine detaches from the
/// activity (`detached`) or the app asks to exit: it is the last chance to
/// close libmpv before the isolate dies.
@visibleForTesting
AppLifecycleListener listenToAppLifecycle({
  required VoidCallback onBackground,
  required Future<void> Function() onExit,
}) => AppLifecycleListener(
  onHide: onBackground,
  onDetach: () => unawaited(onExit()),
  onExitRequested: () async {
    await onExit();
    return AppExitResponse.exit;
  },
);
