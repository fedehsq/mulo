import 'dart:async';
import 'dart:io';

import 'package:amule_api/amule_api.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:logger/logger.dart';

import 'config/amule_engine_config.dart';
import 'repositories/engine_secret_repository.dart';
import 'services/desktop_daemon_service.dart';
import 'services/engine_gateway.dart';
import 'services/engine_lifecycle_wiring.dart';
import 'services/lan_serve_host.dart';
import 'services/preview_service.dart';

/// The engine, started and wired: the side that starts it, the client that
/// talks to it and the services that follow its state.
///
/// Built by [start], once, from the app's composition root. The app keeps
/// what is its own: the `Dio` with its configuration, the router, the
/// Riverpod overrides and the lifecycle listener, which forwards here.
final class AmuleEngine {
  AmuleEngine._({
    required this.gateway,
    required this.repository,
    required this.sync,
    required this.search,
    required this.preview,
    required this._lifecycleWiring,
    required this._desktopDaemon,
    required this._desktopGateway,
    required this._syncWhileHidden,
  });

  final EngineGateway gateway;
  final AmuleRepository repository;
  final EngineSyncService sync;
  final SearchService search;
  final PreviewService preview;
  final EngineLifecycleWiring _lifecycleWiring;

  // The desktop sidecar; null on Android, on iOS and with a `testGateway`,
  // where nothing starts it.
  final DesktopDaemonService? _desktopDaemon;

  // The desktop gateway, which copies the finished files; null on Android and
  // iOS.
  final NeutralEngineGateway? _desktopGateway;

  // Desktop: closing the window does not quit the app, which stays in the menu
  // bar for hours. See [onAppPaused].
  final bool _syncWhileHidden;

  /// Starts the engine with [config] and wires the services on top of it.
  ///
  /// Asynchronous on purpose: it awaits `gateway.start()`, because the first
  /// frame must already know whether the engine is stopped.
  ///
  /// [httpClient] is the app's client, with its `baseUrl`: authentication is
  /// added to it here. A logging interceptor, when one arrives, is registered
  /// by the app **after** this call, i.e. last: that way it sees the URL after
  /// every other interceptor rewrote it and the headers after authentication
  /// set them, i.e. what actually goes on the wire.
  ///
  /// [testGateway] is for tests only: it takes the place of the question about
  /// the platform, and the desktop daemon is not started. Without it, a test
  /// on the host (macOS, Linux) would start the real engine and write into the
  /// data folder and the Downloads of whoever runs it.
  ///
  /// [onDownloadFinished] is called for every file that finishes while the
  /// app is open, on the desktop only: on Android the foreground service
  /// announces it, and it exists even without Dart. Whoever passes it decides
  /// how to say it (the app: a system notification).
  ///
  /// [chooseDesktopFolder] is the system folder picker, for the desktop only:
  /// it returns the chosen path, or null if the person cancels. It is UI, and
  /// the plugin draws none: the app provides it (on macOS an `NSOpenPanel`).
  /// Without it, the copies folder cannot be chosen. On Android the picker is
  /// the plugin's native side.
  ///
  /// [lanServer] builds home sharing's server where the native side is only
  /// its TLS front (iOS, docs/plans/ios.md, phase 6): the server is
  /// `amule_lan`'s, which the plugin does not know, so the app builds it. It
  /// is asked only where the native side says it has a front, and only with
  /// `config.lanShare`: no question about the platform here.
  static Future<AmuleEngine> start({
    required AmuleEngineConfig config,
    required Dio httpClient,
    Logger? logger,
    void Function(DownloadItem file)? onDownloadFinished,
    Future<String?> Function()? chooseDesktopFolder,
    LanServeHostFactory? lanServer,
    @visibleForTesting EngineGateway? testGateway,
  }) async {
    // The port is chosen in two places, the app's `baseUrl` and [config]: a
    // client calling the loopback on another port finds nobody, and only says
    // so through an engine that never answers.
    assert(
      _callsConfiguredPort(httpClient.options.baseUrl, config.apiPort),
      'The baseUrl ${httpClient.options.baseUrl} does not call amuleapi on '
      'port ${config.apiPort}: use config.apiOrigin',
    );
    // Desktop only: on Android and iOS the native side generates and keeps
    // the secrets. One instance for the daemon and the login: the password one
    // applies is the one the other sends.
    final engineSecrets = EngineSecretRepository(key: config.secretsKey);

    // The one question about the platform is here: whoever uses this does not
    // worry about it. Awaited because the first frame must already tell the
    // truth about a stopped engine. The desktop one is kept at hand: it shows
    // the folders `DesktopDaemonService` picks and copies the finished files.
    // The phones have a native side, the foreground service on Android and
    // the engine's threads on iOS: the gateway is native on both.
    final desktopGateway =
        testGateway != null || Platform.isAndroid || Platform.isIOS
        ? null
        : NeutralEngineGateway(
            password: engineSecrets.apiPassword,
            chooseFolder: chooseDesktopFolder,
            logger: logger,
          );
    final EngineGateway engineGateway =
        testGateway ??
        desktopGateway ??
        NativeEngineGateway(config: config, logger: logger);
    await engineGateway.start();

    final authInterceptor = AmuleAuthInterceptor(
      dio: httpClient,
      passwordProvider: engineGateway.apiPassword,
      logger: logger,
    );
    httpClient.interceptors.add(authInterceptor);

    // On the desktop (macOS/Linux/Windows) starts the `amuled` + `amuleapi`
    // sidecar in the background. On Android AmuleForegroundService does it,
    // on iOS the plugin's Swift side, on two threads of the app.
    // Not awaited, and it does not throw: it logs its own errors. After the
    // interceptor: a new daemon resets the wait between the logins the old one
    // rejected. It completes when amuleapi listens: the reads start from
    // there, at the bottom. Built only beside the desktop gateway: on Android,
    // on iOS and with a `testGateway` there is nothing for it to start.
    final desktopDaemon = desktopGateway == null
        ? null
        : DesktopDaemonService(
            config: config,
            secrets: engineSecrets,
            onEngineStarted: authInterceptor.resetLoginBackoff,
            onFolders: desktopGateway.onFoldersResolved,
            onFailure: desktopGateway.onEngineFailed,
            logger: logger,
          );
    final desktopStarted = desktopDaemon?.ensureStarted();

    // The repository here: the services below must exist before the first
    // frame, and there stays one instance.
    final repository = AmuleRepository(
      apiClient: AmuleApiClient(httpClient),
      dio: httpClient,
      logger: logger,
    );

    // Home sharing served from Dart, behind the native TLS front: started
    // here, like every service that hears events from outside (the Wi-Fi,
    // the app's state), and not awaited — the first frame does not wait for
    // the TLS key.
    if (lanServer != null &&
        config.lanShare != null &&
        engineGateway is NativeEngineGateway) {
      final front = await engineGateway.lanTlsFront();
      if (front != null) {
        final host = lanServer(
          LanServeContext(
            front: front,
            config: config.lanShare!,
            repository: repository,
            lifecycle: engineGateway.lifecycle,
          ),
        );
        engineGateway.attachLanHost(host);
        unawaited(host.start());
      }
    }

    // They start here and not from a provider: a `build()` is lazy, and what
    // arrives from the engine before a widget looks would be lost.
    final search = SearchService(repository: repository, logger: logger);
    // Steers amuled's autoconnect towards the best servers. Nobody above reads
    // it, and `engineSync` gives it its heartbeat.
    final serverPriority = ServerPriorityService(
      repository: repository,
      logger: logger,
    );
    final engineSync = EngineSyncService(
      repository: repository,
      onSearchEvent: search.onEngineEvent,
      refreshSearch: search.refresh,
      confirmExported: engineGateway.confirmExported,
      onStatus: serverPriority.onEngineStatus,
      diskCopiesPerDownload: _diskCopiesPerDownloadFor(config.export),
      logger: logger,
    );

    // The preview watches the list `engineSync` keeps: at every read it says
    // which files can already be watched. Its loopback server listens only
    // while a session is open. It lives as long as the process.
    final preview = PreviewService(repository: repository, logger: logger);
    engineSync.downloads.addListener(
      () => preview.onSyncedDownloads(engineSync.downloads.value),
    );

    // Desktop: the Mac stays awake while downloading, a finished file is
    // copied into the person's folder and announced. On Android the
    // foreground service does it. At every read, so the first one too: it
    // also copies what finished while the app was closed. The announcement
    // does not wait for the copy: a click on the notification reopens the
    // app, not the file.
    if (desktopGateway != null && desktopDaemon != null) {
      void keepAwakeWhileDownloading() {
        final downloads = engineSync.downloads.value.valueOrNull;
        desktopDaemon.keepSystemAwake(
          !engineGateway.lifecycle.value.isHeld &&
              downloads != null &&
              downloadsInProgress(downloads),
        );
      }

      var unfinished = <String>{};
      void announceFinished() {
        final downloads = engineSync.downloads.value.valueOrNull;
        if (downloads == null) return;
        final step = downloadCompletions(
          unfinished: unfinished,
          downloads: downloads,
        );
        unfinished = step.unfinished;
        for (final file in step.finished) {
          onDownloadFinished?.call(file);
        }
      }

      void exportFinished() {
        final downloads = engineSync.downloads.value.valueOrNull;
        if (downloads != null) {
          unawaited(desktopGateway.exportFinished(downloads));
        }
      }

      engineSync.downloads
        ..addListener(keepAwakeWhileDownloading)
        ..addListener(announceFinished)
        ..addListener(exportFinished);
      // An engine that exited is not downloading: the list stays the previous
      // one, but the Mac must not stay awake for it.
      engineGateway.lifecycle.addListener(keepAwakeWhileDownloading);
    }

    // Before `start`: with the engine already stopped not a single read must
    // start. It lives as long as the process: nobody tears it down.
    final lifecycleWiring = wireEngineLifecycle(
      gateway: engineGateway,
      sync: engineSync,
      search: search,
      // Android: an engine that restarts resets the wait between rejected logins.
      onEngineCameBack: authInterceptor.resetLoginBackoff,
    );
    final engine = AmuleEngine._(
      gateway: engineGateway,
      repository: repository,
      sync: engineSync,
      search: search,
      preview: preview,
      lifecycleWiring: lifecycleWiring,
      desktopDaemon: desktopDaemon,
      desktopGateway: desktopGateway,
      syncWhileHidden: desktopGateway != null,
    );
    if (desktopGateway == null) {
      engine._startSync();
    } else {
      // On the desktop reading starts when amuleapi listens: before, every
      // login and every stream ended on a closed port (see `ensureStarted`).
      // Until then the UI shows loading, as for the start.
      // An exit during the wait ends it (`stop` stops the daemon), and the
      // reads must not start on an engine that is shutting down.
      unawaited(
        desktopStarted!.whenComplete(() {
          if (!engine._shuttingDown) engine._startSync();
        }),
      );
    }
    return engine;
  }

  // True once [sync] reads: on the desktop not right away, see [start].
  bool _syncStarted = false;

  // True from [shutdown] on: see [start].
  bool _shuttingDown = false;

  void _startSync() {
    _syncStarted = true;
    sync.start();
  }

  /// The app comes back to the foreground: an event lost while nobody was
  /// looking must not leave a stale state on screen. Before the reads start
  /// there is nothing to resume: the stream would open on a port still
  /// closed.
  void onAppResumed() {
    if (_syncStarted) _lifecycleWiring.onAppResumed();
  }

  /// The app goes to the background: the engine reads stop, and an open
  /// preview is suspended — its server stops listening and the file goes back
  /// to its priority.
  ///
  /// Not the reads on the desktop: a closed window leaves the app running in
  /// the menu bar, for hours too, and it is by reading that a finished file
  /// is noticed (see `onDownloadFinished` in [start]). On a phone with the
  /// screen off they serve nobody, and drain the battery.
  void onAppPaused() {
    if (!_syncWhileHidden) _lifecycleWiring.onAppPaused();
    preview.onAppPaused();
  }

  /// The app asks to quit (desktop: Cmd-Q, the window closed): the daemon is
  /// stopped, which otherwise stays up with today's secrets. An abrupt exit
  /// (SIGKILL, a crash, `flutter run`'s stop) does not come through here: the
  /// decision at start, `desktopStartAction`, covers it. On Android it does
  /// nothing: the engine lives in the foreground service; on iOS neither: the
  /// engine ends with the app's process.
  Future<void> shutdown() {
    _shuttingDown = true;
    // A copy in progress is stopped: a `cp` left running would write after the
    // app is gone (see `DesktopExporter.stop`).
    _desktopGateway?.stopCopies();
    return _desktopDaemon?.stop() ?? Future<void>.value();
  }
}

/// True if [baseUrl] is not on the loopback (an `API_BASE_URL` towards another
/// machine is the choice of whoever passes it) or if it is, on port [apiPort].
bool _callsConfiguredPort(String baseUrl, int apiPort) {
  final uri = Uri.tryParse(baseUrl);
  if (uri == null) return true;
  final loopback =
      uri.host == 'localhost' ||
      (InternetAddress.tryParse(uri.host)?.isLoopback ?? false);
  return !loopback || uri.port == apiPort;
}

/// How many times a finished file sits on disk, for `EngineSyncService`'s
/// free-space check: 2 with the copies in Downloads, 1 without.
///
/// On Android the copy is real. On macOS `cp -c` makes an APFS clone that
/// takes no space, but only where the volume allows it (outside APFS, or on
/// another volume, it copies in full): 2 are counted there too, to be safe.
int _diskCopiesPerDownloadFor(AmuleExportConfig? export) =>
    export == null ? 1 : 2;
