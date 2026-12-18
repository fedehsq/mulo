import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' show AppExitResponse;

import 'package:amule_engine/amule_engine.dart';
import 'package:amule_lan/amule_lan.dart';
import 'package:amule_player/amule_player.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';
// `Override` is not in hooks_riverpod's main barrel (3.3): it is exported only
// by misc.dart.
import 'package:hooks_riverpod/misc.dart';
import 'package:logger/logger.dart';
import 'package:mulo_shared/config/storage_keys.dart';
import 'package:mulo_shared/repositories/paired_phone_repository.dart';
import 'package:mulo_shared/services/paired_phones_service.dart';
import 'package:mulo_shared/services/phone_pairing_session.dart';
import 'package:mulo_shared/services/phone_playback_controller.dart';

import 'config/engine_config.dart';
import 'config/env.dart';
import 'config/third_party_licenses.dart';
import 'providers/amule_providers.dart';
import 'providers/app_router.dart';
import 'providers/engine_gateway.dart';
import 'providers/engine_sync_service.dart';
import 'providers/paired_phones_service.dart';
import 'providers/pairing_offer_service.dart';
import 'providers/phone_pairing_session_factory.dart';
import 'providers/phone_playback_factory.dart';
import 'providers/preview_controller_factory.dart';
import 'providers/preview_service.dart';
import 'providers/search_service.dart';
import 'router/router.dart';
import 'services/app_logger.dart';
import 'services/desktop_shell_gateway.dart';
import 'services/lan_share_host.dart';
import 'services/preview_controller.dart';

/// Composition root: builds the dependencies and hands them to Riverpod as
/// overrides.
///
/// Everything with a lifecycle, a startup order, or that must exist before the
/// first frame goes here: the HTTP client, the engine with the services that
/// talk to it (`AmuleEngine.start` wires them, in the plugin), the router.
///
/// Asynchronous on purpose: it waits for `AmuleEngine.start`, because the first
/// frame must already know whether the engine is stopped.
Future<List<Override>> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();

  // First: what is built afterwards may want it. It is off outside debug by
  // construction — see `buildAppLogger()`.
  final logger = buildAppLogger();

  // The licence page lists the Dart packages by itself; what the app ships
  // beyond them — its own licence, the engine, libmpv and FFmpeg, the font —
  // comes from the bundled texts. Read only when the page is opened.
  LicenseRegistry.addLicense(() async* {
    for (final licence in thirdPartyLicenses) {
      for (final file in licence.files) {
        yield LicenseEntryWithLineBreaks(
          licence.packages,
          await rootBundle.loadString('$licensesAssetDir/$file'),
        );
      }
    }
  });

  // The preview's player (libmpv, through media_kit) is prepared once, before
  // building one.
  await initializePreviewPlayer();

  final httpClient = Dio(
    BaseOptions(
      // One source for the port: the one the engine receives with its
      // configuration.
      baseUrl: Env.apiBaseUrl ?? engineConfig.apiOrigin,
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
    ),
  );

  // The desktop's native shell: announces finished files with a system
  // notification, and opens the picker of the copies' folder. The engine
  // calls it only where there is no foreground service to do it.
  final desktopShell = DesktopShellGateway(logger: logger);

  // The engine, and the services that talk to it: the startup order and the
  // question about the platform live in the plugin. It adds authentication to
  // `httpClient`; a logging interceptor, when one arrives, is registered here
  // **after** this line, i.e. last (CLAUDE.md, *Logging*).
  final engine = await AmuleEngine.start(
    config: engineConfig,
    httpClient: httpClient,
    logger: logger,
    onDownloadFinished: (file) =>
        unawaited(desktopShell.notifyDownloadFinished(file)),
    chooseDesktopFolder: desktopShell.chooseFolder,
    // Home sharing where the native side is only its TLS front (the
    // iPhone): the server is `amule_lan`'s, which the plugin does not know.
    lanServer: (context) => buildLanShareHost(context, logger: logger),
  );

  // The open preview, which the exit closes before stopping the engine: a
  // player still alive when the isolate dies brings the app down (see
  // `OpenPreview`).
  final openPreview = OpenPreview(logger: logger);

  // It registers itself with the binding, which keeps it alive as long as the
  // process: that is why nobody keeps it or disposes it.
  listenToAppLifecycle(
    onBackground: engine.onAppPaused,
    onForeground: engine.onAppResumed,
    onExit: () => closeThenShutdown(
      closePreview: openPreview.close,
      shutdown: engine.shutdown,
      logger: logger,
    ),
  );

  // The router is born here and not in a provider: it has a lifecycle, and a
  // service that must signal a route change receives a callback wired in this
  // function — with the router shut inside a provider there would be no way to
  // reach it. No `dispose`: it lives as long as the process.
  //
  // The QR's pairing link arrives from the platform whenever it likes: the
  // `/pair` redirect hands the offer to this service, which holds it and its
  // 120 s clock (a timer does not belong in the UI). Built also where sharing
  // does not exist: the confirmation says so.
  final pairingOffers = PairingOfferService(
    cancelPairing: engine.gateway.cancelPairing,
  );

  // The client side of home sharing: the paired phones, the QR to pair one,
  // their files in the player. By capability, not by platform: where the
  // gateway says this device is a client (the desktop), it acts as one; a
  // phone serves instead — Android natively, the iPhone through `lanServer`
  // above — so no «Sul telefono», no listener on the LAN, and the
  // router sends whoever looks for those routes back home.
  PairedPhonesService? pairedPhones;
  PhonePairingSessionFactory pairingSessions = () =>
      throw StateError('no home sharing client');
  PhonePlaybackFactory phonePlayback = (_, _) =>
      throw StateError('no home sharing client');
  if (engine.gateway.lanClientAvailable) {
    const lanClients = PinnedHttpClientFactory();
    final repository = PairedPhoneRepository(key: pairedPhonesKey);
    final phones = PairedPhonesService(
      repository: repository,
      // On demand, not always on: a phone is looked for only when its last
      // address does not answer (protocol, §11).
      discovery: PhoneDiscoveryService(
        clients: lanClients,
        browser: const MulticastDnsBrowser(),
      ),
      clients: lanClients,
      logger: logger,
    );
    unawaited(phones.reload());
    pairedPhones = phones;
    // One listener on the LAN per QR screen, closed with it.
    pairingSessions = () => PhonePairingSession(
      listener: PairingListenerService(
        scheme: Env.pairingScheme,
        deviceName: pairingDeviceName(Platform.localHostname),
        clients: lanClients,
        store: repository,
      ),
      onPaired: () => unawaited(phones.reload()),
    );
    // The same player as the preview, remembered like it: closed at exit
    // before the isolate dies.
    phonePlayback = (pin, fileId) => openPreview.trackPhone(
      PhonePlaybackController(
        pin: pin,
        fileId: fileId,
        phones: phones,
        player: MediaKitPreviewGateway(),
        logger: logger,
      ),
    );
  }

  final router = createRouter(
    onPairingLink: pairingOffers.receive,
    phoneClient: pairedPhones != null,
  );

  return [
    amuleRepositoryProvider.overrideWithValue(engine.repository),
    engineGatewayProvider.overrideWithValue(engine.gateway),
    engineSyncServiceProvider.overrideWithValue(engine.sync),
    searchServiceProvider.overrideWithValue(engine.search),
    previewServiceProvider.overrideWithValue(engine.preview),
    // One player per open preview, closed with it: it decodes files that came
    // from strangers, and must not stay in memory afterwards.
    previewControllerFactoryProvider.overrideWithValue(
      (hash) => openPreview.track(
        PreviewController(
          session: engine.preview.open(hash),
          player: MediaKitPreviewGateway(),
          logger: logger,
        ),
      ),
    ),
    pairingOfferServiceProvider.overrideWithValue(pairingOffers),
    pairedPhonesServiceProvider.overrideWithValue(pairedPhones),
    phonePairingSessionFactoryProvider.overrideWithValue(pairingSessions),
    phonePlaybackFactoryProvider.overrideWithValue(phonePlayback),
    appRouterProvider.overrideWithValue(router),
  ];
}

/// The exit: the open preview first, then the engine.
///
/// The engine stops even when closing the preview throws: otherwise the
/// desktop daemon would outlive the app with today's secrets. The error goes
/// to the log and is not rethrown, so the exit still goes ahead.
@visibleForTesting
Future<void> closeThenShutdown({
  required Future<void> Function() closePreview,
  required Future<void> Function() shutdown,
  required Logger logger,
}) async {
  try {
    await closePreview();
  } on Object catch (error, stackTrace) {
    logger.w(
      'Closing the preview at exit failed',
      error: error,
      stackTrace: stackTrace,
    );
  } finally {
    await shutdown();
  }
}

/// Connects the app's lifecycle to the engine.
///
/// `onHide`/`onShow` and not `onPause`/`onResume`: Flutter goes through
/// `paused` only on iOS and Android (its documentation says so), and on macOS
/// the preview was never suspended, not even with the window hidden. And
/// `resumed` arrives at every return from `inactive`, i.e. on macOS at every
/// Cmd-Tab: the stream reopened and everything was re-read at every window
/// switch. `hidden` sits on every platform between `inactive` and `paused`, in
/// both directions: on Android the two callbacks fall where they fell before,
/// once per transition.
///
/// [onExit] arrives on the desktop when the app asks to quit (Cmd-Q, «Esci» in
/// the menu bar; on Windows «Esci» in the notification area, and a logoff or
/// a shutdown; not the window closed, which hides it on both): there the
/// daemon is stopped, which otherwise stays on with today's secrets.
@visibleForTesting
AppLifecycleListener listenToAppLifecycle({
  required VoidCallback onBackground,
  required VoidCallback onForeground,
  required Future<void> Function() onExit,
}) => AppLifecycleListener(
  onHide: onBackground,
  onShow: onForeground,
  onExitRequested: () async {
    await onExit();
    return AppExitResponse.exit;
  },
);
