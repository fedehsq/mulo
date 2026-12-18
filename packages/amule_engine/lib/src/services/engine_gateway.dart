import 'dart:async';
import 'dart:io';

import 'package:amule_api/amule_api.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:logger/logger.dart';

import '../bridges/engine_bridge.g.dart';
import '../config/amule_engine_config.dart';
import '../models/engine_lifecycle.dart';
import '../models/file_export.dart';
import '../models/lan_sharing.dart';
import '../models/lan_tls_front.dart';
import '../models/save_folder.dart';
import 'desktop_daemon_service.dart';
import 'desktop_exports.dart';
import 'lan_serve_host.dart';

/// What the app asks of the side that starts the engine.
///
/// One interface and two implementations, chosen once in
/// `AmuleEngine.start`: whoever uses it does not ask which platform it is on.
abstract interface class EngineGateway {
  ValueListenable<EngineLifecycle> get lifecycle;
  ValueListenable<FileExports> get exports;
  ValueListenable<SaveFolder> get saveFolder;

  /// Called once, before the first frame.
  Future<void> start();

  /// Reads state and exports again: a lost event, or a start that ran past its
  /// time, must not leave a stale value on screen. On the app's return.
  Future<void> refresh();

  /// The `amuleapi` password. The login waits for it: on Android the native
  /// side generates it at the first request.
  Future<String> apiPassword();

  /// Starts the engine again, even after the user stopped it.
  Future<void> startEngine();

  /// Stops the engine: it stays stopped even when the app is reopened.
  Future<void> stopEngine();

  /// True if the side that keeps the value accepted it. A refusal reaches
  /// whoever touched the switch: telling them «you will use mobile data» when
  /// the native side changed nothing would be false.
  Future<bool> setWifiOnly(bool wifiOnly);

  /// The background keep-alive's switch, where
  /// [EngineLifecycle.backgroundKeepAliveAvailable]. True if the side that
  /// keeps the value accepted it, as [setWifiOnly].
  Future<bool> setBackgroundKeepAlive(bool enabled);

  /// Opens the finished file with the app the system picks: on Android the
  /// copy in the public folder, on the desktop the file where the engine put
  /// it.
  Future<OpenFileResult> openExport(String fileName, int sizeBytes);

  /// Shows the finished file in its folder, in the file manager. Where the
  /// copies are [FileExports.inPlace] (the desktop, iOS's Files); on Android
  /// `notAllowed`.
  Future<OpenFileResult> showInFolder(String fileName, int sizeBytes);

  /// Checks the copy before the original is deleted: it compares the bytes,
  /// and on a large file that takes a while. The ledger does not know that a
  /// person may have deleted it.
  Future<ExportCheck> confirmExported(String fileName, int sizeBytes);

  /// Opens the system picker. False if the chosen folder could not be used:
  /// whoever chose it must be told. Cancelling is not an error.
  Future<bool> chooseSaveFolder();

  /// Goes back to the copies' folder under `Download`.
  Future<void> resetSaveFolder();

  Future<void> requestNotificationPermission();
  Future<void> declineNotificationPermission();
  Future<void> openNotificationSettings();

  /// Home sharing: where it does not exist it is [LanSharing.unavailable].
  ValueListenable<LanSharing> get lanSharing;

  /// Whether this device may be a home sharing client, which pairs with a
  /// phone and plays its files: the desktop. A phone never is, even before it
  /// serves (the iPhone until home sharing reaches it): it is the one that
  /// serves. Fixed for the gateway's life; the host app builds the client's
  /// pieces only where it is true.
  bool get lanClientAvailable;

  /// The paired devices, in the order the phone keeps them.
  ValueListenable<List<LanClient>> get lanClients;

  /// Turns sharing on or off. The actual state arrives through [lanSharing].
  Future<void> setLanSharing(bool enabled);

  /// Removes the device and closes its streams.
  Future<void> revokeLanClient(String id);

  /// Who is playing a file from the phone: while they have a stream open, and
  /// for 10 s after the last one. Where the phone does not serve it is empty.
  ValueListenable<List<LanPlayback>> get lanPlaybacks;

  /// Stops a playback: closes the device's streams; the device stays paired,
  /// and the phone refuses it the files until it lists them again. The banner
  /// goes away with [lanPlaybacks].
  Future<void> stopLanPlayback(String clientId);

  /// Closes the pending pairing: its [beginPairing] answers
  /// [PairingOutcome.cancelled].
  Future<void> cancelPairing();

  /// Announces the phone to the computer of the QR code ([host] and [port] of
  /// its listener, [secret] of 32 hex, [name] already cleaned) and waits for
  /// it to claim the token. Throws for none of the [PairingOutcome] outcomes.
  Future<PairingOutcome> beginPairing(
    String host,
    int port,
    String secret,
    String name,
  );

  /// Opens the system camera, which reads the pairing QR code and hands the
  /// link to the app. Does not throw: a broken channel is
  /// [PairingCameraResult.noApp].
  Future<PairingCameraResult> openPairingCamera();
}

/// The desktop: `DesktopDaemonService` starts the engine, and its password
/// comes from [password], the same one that service applies to `amuleapi`. No
/// foreground service and no Wi-Fi. Finished files are copied into the
/// person's folder ([exportFinished], see [DesktopExporter]), and opened from
/// there, or from where the engine put them when there is no copy. The person
/// chooses the copies' folder with [chooseFolder], the app's picker.
class NeutralEngineGateway implements EngineGateway {
  NeutralEngineGateway({
    required this.password,
    this.launchFile = launchDesktopFile,
    this.copyFile = copyDesktopFile,
    this.markDownloaded = quarantineDesktopFile,
    this.chooseFolder,
    this._logger,
  });

  /// Generated per install and kept in the keychain: see
  /// `EngineSecretRepository`.
  final Future<String> Function() password;

  /// Opens a file, or shows it in its folder, with the system's program: true
  /// if it worked. The shell lives in the desktop service, which knows which
  /// desktop it is on; tests pass a fake one.
  final Future<bool> Function(DesktopFileAction action, String filePath)
  launchFile;

  /// Copies a finished file into the copies' folder: see `copyDesktopFile`,
  /// which lives in the desktop service for the same reason as [launchFile].
  final DesktopCopyFile copyFile;

  /// Marks a file as downloaded from the Internet: see `quarantineDesktopFile`,
  /// which lives in the desktop service for the same reason as [launchFile].
  final Future<bool> Function(String filePath) markDownloaded;

  /// The system's folder picker: the chosen path, or null if the person
  /// cancels. The app provides it, because it is UI and the plugin draws
  /// nothing; without it the folder cannot be chosen ([SaveFolder.canChoose]).
  final Future<String?> Function()? chooseFolder;
  final Logger? _logger;

  // The folders as `DesktopDaemonService` decided them, or the latest choice;
  // null until it has decided them.
  DesktopFolders? _folders;

  // Where amuled writes finished files, and who copies them into the
  // person's folder: null until `DesktopDaemonService` has decided the
  // folders. One for the whole life of the app, even when the folders change:
  // two exporters on the same ledger would delete each other's entries.
  String? _incomingDirPath;
  DesktopExporter? _exporter;

  // The latest downloads list: once the verified copies' folder arrives,
  // copying starts from here without waiting for the next read.
  List<DownloadItem>? _lastDownloads;

  // The folders the copier could not write into, in this session: they are
  // not offered again until the app's return tries them again (see
  // [refresh]).
  final Set<String> _unwritable = {};

  // One folder choice after the other: the result of an older one, arriving
  // late, must not cover that of a newer one.
  int _resolution = 0;

  // Running until `DesktopDaemonService` says otherwise: see
  // [onEngineFailed].
  final ValueNotifier<EngineLifecycle> _lifecycle = ValueNotifier(
    const EngineLifecycle(
      phase: EngineRunPhase.running,
      wifiOnly: false,
      nativeControlAvailable: false,
    ),
  );

  @override
  ValueListenable<EngineLifecycle> get lifecycle => _lifecycle;

  /// The desktop engine did not start, or exited by itself: with a phase
  /// always `running` the app waited for an engine that was not there, without
  /// saying why. It is not restarted (decided): it stays failed until the next
  /// start.
  void onEngineFailed(EngineFailure failure) =>
      _lifecycle.value = EngineLifecycle(
        phase: EngineRunPhase.failed,
        failure: failure,
        wifiOnly: false,
        nativeControlAvailable: false,
      );

  @override
  final ValueListenable<FileExports> exports = ValueNotifier(
    FileExports.inPlace(canOpen: desktopCanOpenFile),
  );

  // No path until `DesktopDaemonService` has decided the folders: it says so
  // before the first frame, see [onFoldersResolved].
  final ValueNotifier<SaveFolder> _saveFolder = ValueNotifier(
    const SaveFolder.fixed(),
  );

  @override
  ValueListenable<SaveFolder> get saveFolder => _saveFolder;

  /// The desktop engine's folders. The copies' folder is shown, or
  /// `Incoming` when it is the fallback: whoever looks for it under Downloads
  /// must know it is not there. An earlier amuled that already writes into
  /// the copies' folder (adopted at start) has nothing to copy. Until the
  /// copies' folder is verified ([DesktopFolders.verified]) the expected one
  /// is shown, but nothing is copied there and no other can be chosen.
  void onFoldersResolved(DesktopFolders folders) {
    _folders = folders;
    _incomingDirPath = folders.incomingDirPath;
    final exporter = _exporter ??= DesktopExporter(
      dataDirPath: folders.dataDirPath,
      incomingDirPath: folders.incomingDirPath,
      exportDirPath: null,
      copyFile: copyFile,
      markDownloaded: markDownloaded,
      onExportDirUnwritable: _onExportDirUnwritable,
      logger: _logger,
    );
    final exportDirPath = folders.exportDirPath;
    exporter
      ..incomingDirPath = folders.incomingDirPath
      ..exportDirPath =
          !folders.verified || exportDirPath == folders.incomingDirPath
          ? null
          : exportDirPath;
    _saveFolder.value = desktopSaveFolder(
      incomingDirPath: folders.incomingDirPath,
      exportDirPath: exportDirPath,
      exportWanted: folders.exportWanted,
      chosenDirPath: folders.chosenExportDirPath,
      canChoose: chooseFolder != null && folders.verified,
      copiesHalted: exporter.exportDirPath != null && exporter.ledgerUnreadable,
      separator: Platform.pathSeparator,
    );
    final downloads = _lastDownloads;
    if (exporter.exportDirPath != null && downloads != null) {
      unawaited(exporter.exportFinished(downloads));
    }
  }

  // Works out again where the copies go with the choice [chosenDirPath]
  // (null: the default folder), and shows it. With [probe] the choice is also
  // tried for writing.
  Future<void> _resolveAgain(
    String? chosenDirPath, {
    bool probe = false,
  }) async {
    final generation = ++_resolution;
    final before = _folders!;
    final exportDirPath = await resolveDesktopExportDir(
      chosenDirPath: chosenDirPath,
      defaultDirPath: before.defaultExportDirPath,
      dataDirPath: before.dataDirPath,
      probe: probe,
      unwritable: _unwritable,
      logger: _logger,
    );
    if (generation != _resolution) return;
    // The folders as they are now: amuled may have said meanwhile where it
    // actually writes.
    final folders = _folders!;
    onFoldersResolved(
      DesktopFolders(
        dataDirPath: folders.dataDirPath,
        incomingDirPath: folders.incomingDirPath,
        exportDirPath: exportDirPath,
        exportWanted: folders.exportWanted,
        defaultExportDirPath: folders.defaultExportDirPath,
        chosenExportDirPath: chosenDirPath,
      ),
    );
  }

  // The copier cannot write into the folder: the copies go to the default
  // folder, or stay in `Incoming`, and the settings row says so.
  Future<void> _onExportDirUnwritable(String dirPath) async {
    _unwritable.add(dirPath);
    final folders = _folders;
    if (folders != null) await _resolveAgain(folders.chosenExportDirPath);
  }

  /// The app is quitting: the copy in progress stops, see
  /// [DesktopExporter.stop].
  void stopCopies() => _exporter?.stop();

  /// Copies into the person's folder the finished files of [downloads] not
  /// yet copied: see [DesktopExporter].
  Future<void> exportFinished(List<DownloadItem> downloads) {
    _lastDownloads = downloads;
    return _exporter?.exportFinished(downloads) ?? Future.value();
  }

  @override
  Future<void> start() async {}

  // On the app's return a chosen folder that could not be reached (an
  // external disk plugged in again) is checked again: «if I find it again I
  // go back to using it», says the settings row.
  // A folder that could not be written to is tried again too, for writing:
  // here the window is up, and a permission macOS asks for makes sense.
  @override
  Future<void> refresh() async {
    final folders = _folders;
    if (folders != null &&
        folders.verified &&
        _saveFolder.value.kind == SaveFolderKind.unavailable) {
      _unwritable.clear();
      _exporter?.forgetFolderChecks();
      await _resolveAgain(folders.chosenExportDirPath, probe: true);
    }
  }

  @override
  Future<String> apiPassword() => password();

  @override
  Future<void> startEngine() async {}

  @override
  Future<void> stopEngine() async {}

  // Nobody here keeps it: nothing changed.
  @override
  Future<bool> setWifiOnly(bool wifiOnly) async => false;

  // The app runs as long as the person keeps it: nothing to keep alive.
  @override
  Future<bool> setBackgroundKeepAlive(bool enabled) async => false;

  @override
  Future<OpenFileResult> openExport(String fileName, int sizeBytes) =>
      _launch(DesktopFileAction.open, fileName, sizeBytes);

  @override
  Future<OpenFileResult> showInFolder(String fileName, int sizeBytes) =>
      _launch(DesktopFileAction.reveal, fileName, sizeBytes);

  // First the copy in the person's folder, under the name the ledger wrote;
  // without one (deleted, not made yet, copies off) the engine's file in
  // `Incoming`. Every name must stay a name, and name and size go together: a
  // different file with the same name is not opened in its place. The ban on
  // opening a file is checked again here, not only in the button: it is what
  // keeps a program away from the tap.
  Future<OpenFileResult> _launch(
    DesktopFileAction action,
    String fileName,
    int sizeBytes,
  ) async {
    if (action == DesktopFileAction.open && !desktopCanOpenFile(fileName)) {
      return OpenFileResult.notAllowed;
    }
    final incomingDirPath = _incomingDirPath;
    final copyPath = _exporter?.copyPathOf(fileName, sizeBytes);
    final candidates = [
      copyPath,
      if (incomingDirPath != null)
        desktopFinishedFilePath(
          folderPath: incomingDirPath,
          fileName: fileName,
          separator: Platform.pathSeparator,
        ),
    ];
    for (final path in candidates.nonNulls) {
      try {
        final file = File(path);
        if (!file.existsSync() || file.lengthSync() != sizeBytes) continue;
      } on FileSystemException {
        continue;
      }
      // The engine's file, with no copy, is marked as downloaded before it is
      // opened, as the copy is when it is made: a `.zip` opened from here must
      // not extract an `.app` Gatekeeper will not check. The content does not
      // change, and amuled shares it all the same.
      if (action == DesktopFileAction.open &&
          path != copyPath &&
          !await markDownloaded(path)) {
        _logger?.w('File not marked as downloaded: $path');
      }
      return await launchFile(action, path)
          ? OpenFileResult.opened
          : OpenFileResult.noApp;
    }
    return OpenFileResult.missing;
  }

  // The copy is there if the ledger has one and the file is there, with its
  // size: a stat, not the bytes as on Android, because here the exporter made
  // the copy and nobody else rewrites it. Without a copy the answer is
  // `noCopy`, not a refusal: nobody here will make it again (see
  // [DesktopExporter]), and whoever deleted it from the Finder usually no
  // longer wants the file. Deleting the original is the person's decision,
  // once warned.
  //
  // The copy is the one of this original, by signature (with its modification
  // time): another file with the same name and size, copied earlier, confirms
  // nothing. An original that cannot be read has no signature, and without a
  // confirmed copy the person is warned.
  @override
  Future<ExportCheck> confirmExported(String fileName, int sizeBytes) async {
    final incomingDirPath = _incomingDirPath;
    if (incomingDirPath == null) {
      return const ExportCheck(ExportCheckStatus.unverifiable);
    }
    final originalPath = desktopFinishedFilePath(
      folderPath: incomingDirPath,
      fileName: fileName,
      separator: Platform.pathSeparator,
    );
    final modifiedMs = originalPath == null
        ? null
        : _modifiedMsOf(originalPath);
    final copyPath = modifiedMs == null
        ? null
        : _exporter?.copyPathOf(fileName, sizeBytes, modifiedMs: modifiedMs);
    return ExportCheck(
      desktopCopyStatus(
        copyPath: copyPath,
        originalPath: originalPath,
        copyPresent: copyPath != null && _isFileOfSize(copyPath, sizeBytes),
      ),
      directory: incomingDirPath,
    );
  }

  int? _modifiedMsOf(String path) {
    try {
      final stat = FileStat.statSync(path);
      return stat.type == FileSystemEntityType.file
          ? stat.modified.millisecondsSinceEpoch
          : null;
    } on FileSystemException {
      return null;
    }
  }

  bool _isFileOfSize(String path, int sizeBytes) {
    try {
      final file = File(path);
      return file.existsSync() && file.lengthSync() == sizeBytes;
    } on FileSystemException {
      return false;
    }
  }

  // The choice applies to the copies to come: those already made stay where
  // they are, and opening one finds it through the ledger. Never `IncomingDir`:
  // amuled shares its own, and the person's folder would end up published.
  // Cancelling is not an error; a folder that cannot be used (inside the
  // engine's data, not writable) is, and changes nothing.
  @override
  Future<bool> chooseSaveFolder() async {
    final folders = _folders;
    final chooseFolder = this.chooseFolder;
    if (folders == null ||
        chooseFolder == null ||
        !folders.exportWanted ||
        !folders.verified) {
      return false;
    }
    final picked = await chooseFolder();
    if (picked == null) return true;
    if (!await desktopChosenExportDirUsable(
      picked,
      dataDirPath: folders.dataDirPath,
      probe: true,
    )) {
      _logger?.w('Chosen folder not usable: $picked');
      return false;
    }
    try {
      writeDesktopChosenExportDir(folders.dataDirPath, picked);
    } on FileSystemException catch (error) {
      _logger?.w('Chosen folder not remembered', error: error);
      return false;
    }
    _unwritable.remove(picked);
    await _resolveAgain(picked);
    return true;
  }

  @override
  Future<void> resetSaveFolder() async {
    final folders = _folders;
    if (folders == null || folders.chosenExportDirPath == null) return;
    try {
      writeDesktopChosenExportDir(folders.dataDirPath, null);
    } on FileSystemException catch (error) {
      _logger?.w(
        'Going back to the default copies folder failed',
        error: error,
      );
      return;
    }
    await _resolveAgain(null);
  }

  @override
  Future<void> requestNotificationPermission() async {}

  @override
  Future<void> declineNotificationPermission() async {}

  @override
  Future<void> openNotificationSettings() async {}

  // The desktop serves no files: sharing is the phone's. It plays them.
  @override
  bool get lanClientAvailable => true;

  @override
  final ValueListenable<LanSharing> lanSharing = ValueNotifier(
    const LanSharing.unavailable(),
  );

  @override
  final ValueListenable<List<LanClient>> lanClients = ValueNotifier(
    const <LanClient>[],
  );

  @override
  Future<void> setLanSharing(bool enabled) async {}

  @override
  Future<void> revokeLanClient(String id) async {}

  @override
  final ValueListenable<List<LanPlayback>> lanPlaybacks = ValueNotifier(
    const <LanPlayback>[],
  );

  @override
  Future<void> stopLanPlayback(String clientId) async {}

  @override
  Future<void> cancelPairing() async {}

  // The desktop shows the QR code, it does not scan it.
  @override
  Future<PairingCameraResult> openPairingCamera() async =>
      PairingCameraResult.noApp;

  @override
  Future<PairingOutcome> beginPairing(
    String host,
    int port,
    String secret,
    String name,
  ) async => PairingOutcome.unavailable;
}

/// Android and iOS: wraps the generated bridge, which nobody else imports.
///
/// It is also the Dart class that receives the native side's callbacks:
/// registered by [start], called by `AmuleEngine.start`, and not by a lazy
/// `build()` — an event arriving before the first widget would be lost.
class NativeEngineGateway implements EngineGateway, EngineEvents {
  NativeEngineGateway({
    required this.config,
    EngineHostApi? hostApi,
    this.binaryMessenger,
    this.startTimeout = const Duration(seconds: 3),
    Logger? logger,
  }) : _hostApi = hostApi ?? EngineHostApi(binaryMessenger: binaryMessenger),
       _logger = logger ?? silentLogger(),
       _exports = ValueNotifier(
         config.export == null
             ? FileExports.notTracked()
             : FileExports(tracked: true),
       ),
       _saveFolder = ValueNotifier(
         config.export == null
             ? const SaveFolder.fixed()
             : const SaveFolder(kind: SaveFolderKind.downloads),
       );

  /// Handed to the native side in [start], which keeps it.
  final AmuleEngineConfig config;
  final EngineHostApi _hostApi;
  final BinaryMessenger? binaryMessenger;

  /// The first frame waits for [start]: a native side that does not answer
  /// must not leave the screen empty.
  final Duration startTimeout;
  final Logger _logger;

  final ValueNotifier<EngineLifecycle> _lifecycle = ValueNotifier(
    const EngineLifecycle(phase: EngineRunPhase.starting),
  );
  final ValueNotifier<FileExports> _exports;
  final ValueNotifier<SaveFolder> _saveFolder;
  final ValueNotifier<LanSharing> _lanSharing = ValueNotifier(
    const LanSharing.unavailable(),
  );
  final ValueNotifier<List<LanClient>> _lanClients = ValueNotifier(
    const <LanClient>[],
  );
  final ValueNotifier<List<LanPlayback>> _lanPlaybacks = ValueNotifier(
    const <LanPlayback>[],
  );

  // Without `lanShare` sharing does not exist for this app: it stays
  // unavailable, and the native side is not asked.
  bool get _lanEnabled => config.lanShare != null;

  // iOS: sharing is served from Dart behind the native TLS front, and this
  // host answers in the native side's place (see [attachLanHost]).
  LanServeHost? _lanHost;

  final ValueNotifier<LanTlsFrontFacts> _lanFrontFacts = ValueNotifier(
    const LanTlsFrontFacts.none(),
  );

  // Without copies there is nothing to track or choose: the state stays the
  // desktop's, and the native side is not asked.
  bool get _exportsEnabled => config.export != null;

  @override
  ValueListenable<EngineLifecycle> get lifecycle => _lifecycle;

  @override
  ValueListenable<FileExports> get exports => _exports;

  @override
  ValueListenable<SaveFolder> get saveFolder => _saveFolder;

  @override
  ValueListenable<LanSharing> get lanSharing => _lanSharing;

  // A phone serves its files, now (Android) or later (iOS): it is never the
  // client.
  @override
  bool get lanClientAvailable => false;

  @override
  ValueListenable<List<LanClient>> get lanClients => _lanClients;

  @override
  ValueListenable<List<LanPlayback>> get lanPlaybacks => _lanPlaybacks;

  /// False until the native side has accepted the configuration. At the first
  /// start that means it has none, and the engine does not start.
  bool _configured = false;

  @override
  Future<void> start() async {
    // First: the native side reads ports and folder from here, and a start
    // requested by the app's return wants it already stored.
    await _configure();
    // Registration first, then the read: whatever changes between the two
    // still arrives as an event, and no event is lost.
    EngineEvents.setUp(this, binaryMessenger: binaryMessenger);
    await _readAll();
  }

  // A refusal does not hold the first frame: the native side keeps the
  // configuration it had, if it had one, and the state it sends back says so.
  // If it had none (the first start), [onEngineStateChanged] shows it as a
  // failed start, and the app's return or a restart try again.
  Future<void> _configure() async {
    final delivery = _hostApi.configure(
      NativeEngineConfig(
        apiPort: config.apiPort,
        ecPort: config.ecPort,
        tcpPort: config.tcpPort,
        udpPort: config.udpPort,
        wifiOnlyDefault: config.wifiOnlyDefault,
        portMappingDescription: config.portMappingDescription,
        serverMetUrls: config.serverMetUrls,
        nodesDatUrls: config.nodesDatUrls,
        exportFolderName: config.export?.folderName,
        autoStartOnResume: config.autoStartOnResume,
        lanShare: switch (config.lanShare) {
          null => null,
          final lan => NativeLanShareConfig(
            port: lan.port,
            serviceType: lan.serviceType,
            streamUploadCapKibps: lan.streamUploadCapKibps,
          ),
        },
      ),
    );
    try {
      await delivery.timeout(startTimeout);
      _configured = true;
    } on PlatformException catch (error) {
      _logger.w('Native side configuration failed', error: error);
      _showUnconfigured();
    } on TimeoutException catch (error) {
      _logger.w('Native side configuration timed out', error: error);
      _showUnconfigured();
      // Slow is not a refusal: a native side that accepts after the timeout
      // has the configuration, and the engine can start. Without this,
      // [_configured] stayed false and every real state arrived as «failed
      // start».
      unawaited(
        delivery.then(
          (_) => _onLateConfigured(),
          onError: (Object error) => _logger.w(
            'Native side configuration refused after the timeout',
            error: error,
          ),
        ),
      );
    }
  }

  // The state on screen is the one normalised by [_unconfigured]: the real
  // one is read again from the native side, now that it is trusted.
  void _onLateConfigured() {
    if (_configured) return;
    _configured = true;
    unawaited(_readInitial(_hostApi.getEngineState, onEngineStateChanged));
  }

  // Without it, a native side that does not answer the read either left the
  // initial «starting» on screen forever.
  void _showUnconfigured() {
    _lifecycle.value = _unconfigured(_lifecycle.value);
  }

  /// An engine that is running (or waiting for Wi-Fi) has an earlier
  /// configuration, and is shown as it is, like a failure the native side can
  /// already explain. Stopped or «starting», instead, it will not start:
  /// without a configuration the native side starts nothing.
  EngineLifecycle _unconfigured(EngineLifecycle lifecycle) =>
      switch (lifecycle.phase) {
        EngineRunPhase.running ||
        EngineRunPhase.waitingForWifi ||
        EngineRunPhase.failed => lifecycle,
        EngineRunPhase.stopped || EngineRunPhase.starting => EngineLifecycle(
          phase: EngineRunPhase.failed,
          failure: EngineFailure.serviceRefused,
          wifiOnly: lifecycle.wifiOnly,
          onMeteredWifi: lifecycle.onMeteredWifi,
          notifications: lifecycle.notifications,
        ),
      };

  @override
  Future<void> refresh() async {
    // The app's return: it is when the native side can start the foreground
    // service, and `configure` starts it.
    if (!_configured) await _configure();
    await _readAll();
  }

  // Independent reads: a native side silent on one must not lose the other.
  Future<void> _readAll() async {
    await Future.wait([
      _readInitial(_hostApi.getEngineState, onEngineStateChanged),
      if (_exportsEnabled) ...[
        _readInitial(_hostApi.getExports, onExportsChanged),
        _readInitial(_hostApi.getSaveFolder, onSaveFolderChanged),
      ],
      if (_lanEnabled && _lanHost == null) ...[
        _readInitial(_hostApi.getLanSharing, onLanSharingChanged),
        _readInitial(_hostApi.getLanClients, onLanClientsChanged),
        _readInitial(_hostApi.getLanPlaybacks, onLanPlaybacksChanged),
      ],
    ]);
  }

  Future<void> _readInitial<T>(
    Future<T> Function() read,
    void Function(T value) apply,
  ) async {
    try {
      apply(await read().timeout(startTimeout));
    } on PlatformException catch (error) {
      _logger.w('Read from the native side failed', error: error);
    } on TimeoutException catch (error) {
      _logger.w('Read from the native side timed out', error: error);
    }
  }

  @override
  void onEngineStateChanged(NativeEngineState state) {
    final lifecycle = EngineLifecycle(
      phase: switch (state.phase) {
        NativeEnginePhase.stopped => EngineRunPhase.stopped,
        NativeEnginePhase.starting => EngineRunPhase.starting,
        NativeEnginePhase.running => EngineRunPhase.running,
        NativeEnginePhase.waitingForWifi => EngineRunPhase.waitingForWifi,
        NativeEnginePhase.failed => EngineRunPhase.failed,
      },
      failure: switch (state.failure) {
        NativeEngineFailure.none => null,
        NativeEngineFailure.missingBinaries => EngineFailure.missingBinaries,
        NativeEngineFailure.gaveUp => EngineFailure.gaveUp,
        NativeEngineFailure.storageUnavailable =>
          EngineFailure.storageUnavailable,
        NativeEngineFailure.serviceRefused => EngineFailure.serviceRefused,
      },
      wifiOnly: state.wifiOnly,
      onMeteredWifi: state.onMeteredWifi,
      notifications: switch (state.notifications) {
        NativeNotificationState.granted => NotificationAccess.granted,
        NativeNotificationState.canAsk => NotificationAccess.canAsk,
        NativeNotificationState.denied => NotificationAccess.denied,
      },
      restartable: state.restartable,
      backgroundKeepAliveAvailable: state.backgroundKeepAliveAvailable,
      backgroundKeepAlive: state.backgroundKeepAlive,
    );
    _lifecycle.value = _configured ? lifecycle : _unconfigured(lifecycle);
  }

  @override
  void onExportsChanged(List<NativeFileExport> exports) {
    // In place (iOS) the copies have no phases to follow: see
    // [onSaveFolderChanged].
    if (!_exportsEnabled || _exports.value.inPlace) return;
    _exports.value = FileExports(
      tracked: true,
      files: [
        for (final file in exports)
          FileExport(
            fileName: file.fileName,
            sizeBytes: file.sizeBytes,
            phase: switch (file.phase) {
              NativeExportPhase.pending => FileExportPhase.pending,
              NativeExportPhase.exported => FileExportPhase.exported,
              NativeExportPhase.failedNoSpace => FileExportPhase.failedNoSpace,
              NativeExportPhase.failed => FileExportPhase.failed,
            },
            canOpen: file.canOpen,
          ),
      ],
    );
  }

  // The app's own documents (iOS) are the desktop's model: the copies are
  // made once, opened where they are, and checked at the X, so the exports
  // are [FileExports.inPlace], with the desktop's ban on opening what the
  // system would run. One fact, so it comes with the folder: the native side
  // answers the folder before any copy is opened.
  @override
  void onSaveFolderChanged(NativeSaveFolder folder) {
    if (!_exportsEnabled) return;
    final kind = switch (folder.kind) {
      NativeSaveFolderKind.downloads => SaveFolderKind.downloads,
      NativeSaveFolderKind.chosen => SaveFolderKind.chosen,
      NativeSaveFolderKind.unavailable => SaveFolderKind.unavailable,
      NativeSaveFolderKind.appDocuments => SaveFolderKind.appDocuments,
    };
    final inAppDocuments = kind == SaveFolderKind.appDocuments;
    _saveFolder.value = SaveFolder(
      kind: kind,
      name: folder.name,
      canChoose: !inAppDocuments,
      copiesHalted: folder.copiesHalted ?? false,
      onIpad: folder.onIpad ?? false,
    );
    if (inAppDocuments && !_exports.value.inPlace) {
      _exports.value = FileExports.inPlace(canOpen: desktopCanOpenFile);
    }
  }

  @override
  void onLanSharingChanged(NativeLanSharing sharing) {
    if (!_lanEnabled || _lanHost != null) return;
    _lanSharing.value = LanSharing(
      available: sharing.available,
      enabled: sharing.enabled,
      listening: sharing.listening,
      reason: switch (sharing.reason) {
        NativeLanReason.none => null,
        NativeLanReason.off => LanSharingReason.off,
        NativeLanReason.serviceStopped => LanSharingReason.serviceStopped,
        NativeLanReason.noWifi => LanSharingReason.noWifi,
        NativeLanReason.noIpv4 => LanSharingReason.noIpv4,
        NativeLanReason.unknownNetwork => LanSharingReason.unknownNetwork,
        NativeLanReason.bindFailed => LanSharingReason.bindFailed,
      },
      wifiPrefix: sharing.wifiPrefix,
      onKnownNetwork: sharing.onKnownNetwork,
      port: sharing.port,
      uploadLowered: sharing.uploadLowered,
    );
  }

  @override
  void onLanClientsChanged(List<NativeLanClient> clients) {
    if (!_lanEnabled || _lanHost != null) return;
    _lanClients.value = List.unmodifiable([
      for (final client in clients)
        LanClient(
          id: client.id,
          name: client.name,
          pairedAtMs: client.pairedAtMs,
        ),
    ]);
  }

  @override
  void onLanPlaybacksChanged(List<NativeLanPlayback> playbacks) {
    if (!_lanEnabled || _lanHost != null) return;
    _lanPlaybacks.value = List.unmodifiable([
      for (final playback in playbacks)
        LanPlayback(
          clientId: playback.clientId,
          clientName: playback.clientName,
          fileName: playback.fileName,
        ),
    ]);
  }

  @override
  void onLanFrontFactsChanged(NativeLanFrontFacts facts) {
    _lanFrontFacts.value = LanTlsFrontFacts(
      held: facts.held,
      wifiUp: facts.wifiUp,
      address: facts.address,
      prefixLength: facts.prefixLength,
      gateway: facts.gateway,
      dnsServers: List.unmodifiable(facts.dnsServers),
    );
  }

  /// The native TLS front of home sharing, where there is one (iOS); null
  /// elsewhere, and on a native side that does not answer.
  Future<LanTlsFront?> lanTlsFront() async {
    if (!_lanEnabled) return null;
    try {
      if (!await _hostApi.hasLanFront().timeout(startTimeout)) return null;
      onLanFrontFactsChanged(
        await _hostApi.getLanFrontFacts().timeout(startTimeout),
      );
    } on PlatformException catch (error) {
      _logger.w('The native side did not say whether it fronts', error: error);
      return null;
    } on TimeoutException catch (error) {
      _logger.w('The native side did not say whether it fronts', error: error);
      return null;
    }
    return _NativeLanTlsFront(
      hostApi: _hostApi,
      facts: _lanFrontFacts,
      serviceType: config.lanShare!.serviceType,
      logger: _logger,
    );
  }

  /// From now on [host] answers for home sharing: its state is shown, and
  /// the LAN methods go to it. «Ferma» turns sharing off through it, as the
  /// Android service does (CLAUDE.md, *Home sharing*).
  void attachLanHost(LanServeHost host) {
    _lanHost = host;
    void mirror() {
      _lanSharing.value = host.sharing.value;
      _lanClients.value = host.clients.value;
      _lanPlaybacks.value = host.playbacks.value;
    }

    host.sharing.addListener(mirror);
    host.clients.addListener(mirror);
    host.playbacks.addListener(mirror);
    mirror();
  }

  @override
  Future<String> apiPassword() => _hostApi.getApiPassword();

  // A restart after a failed `configure`: without a configuration the native
  // side would start nothing, and the tap would do nothing.
  @override
  Future<void> startEngine() async {
    if (!_configured) await _configure();
    await _quietly(_hostApi.startEngine);
  }

  @override
  Future<void> stopEngine() async {
    await _lanHost?.setSharing(false);
    await _quietly(_hostApi.stopEngine);
  }

  @override
  Future<bool> setWifiOnly(bool wifiOnly) async {
    try {
      await _hostApi.setWifiOnly(wifiOnly);
      return true;
    } on PlatformException catch (error) {
      _logger.w('The native side refused «Wi-Fi only»', error: error);
      return false;
    }
  }

  @override
  Future<bool> setBackgroundKeepAlive(bool enabled) async {
    try {
      await _hostApi.setBackgroundKeepAlive(enabled);
      return true;
    } on PlatformException catch (error) {
      _logger.w('The native side refused the keep-alive', error: error);
      return false;
    }
  }

  @override
  Future<OpenFileResult> openExport(String fileName, int sizeBytes) async {
    if (!_exportsEnabled) return OpenFileResult.notAllowed;
    // In place the ban is checked here as on the desktop, not only by the
    // button: the native side opens whatever it is asked to.
    if (_exports.value.inPlace && !desktopCanOpenFile(fileName)) {
      return OpenFileResult.notAllowed;
    }
    try {
      return switch (await _hostApi.openExport(fileName, sizeBytes)) {
        NativeOpenResult.opened => OpenFileResult.opened,
        NativeOpenResult.noApp => OpenFileResult.noApp,
        NativeOpenResult.notAllowed => OpenFileResult.notAllowed,
        NativeOpenResult.missing => OpenFileResult.missing,
        NativeOpenResult.recopying => OpenFileResult.recopying,
      };
    } on PlatformException catch (error) {
      _logger.w('Opening the file failed', error: error);
      return OpenFileResult.missing;
    }
  }

  // Android opens the copy, and the folder is not a path to show: the button
  // is not there (the copies are not [FileExports.inPlace]). iOS shows the
  // app's folder in Files.
  @override
  Future<OpenFileResult> showInFolder(String fileName, int sizeBytes) async {
    if (!_exportsEnabled || !_exports.value.inPlace) {
      return OpenFileResult.notAllowed;
    }
    try {
      return switch (await _hostApi.showExportInFolder(fileName, sizeBytes)) {
        NativeOpenResult.opened => OpenFileResult.opened,
        NativeOpenResult.noApp => OpenFileResult.noApp,
        NativeOpenResult.notAllowed => OpenFileResult.notAllowed,
        NativeOpenResult.missing => OpenFileResult.missing,
        NativeOpenResult.recopying => OpenFileResult.recopying,
      };
    } on PlatformException catch (error) {
      _logger.w('Showing the folder failed', error: error);
      return OpenFileResult.noApp;
    }
  }

  // A channel error here does not confirm: it is what prevents the deletion.
  @override
  Future<ExportCheck> confirmExported(String fileName, int sizeBytes) async {
    // Without copies there is nothing to confirm: the original is not deleted.
    if (!_exportsEnabled) {
      return const ExportCheck(ExportCheckStatus.unverifiable);
    }
    try {
      final check = await _hostApi.confirmExported(fileName, sizeBytes);
      return ExportCheck(switch (check.status) {
        NativeExportCheckStatus.confirmed => ExportCheckStatus.confirmed,
        NativeExportCheckStatus.copyMissing => ExportCheckStatus.copyMissing,
        NativeExportCheckStatus.contentDiffers =>
          ExportCheckStatus.contentDiffers,
        NativeExportCheckStatus.unverifiable => ExportCheckStatus.unverifiable,
        NativeExportCheckStatus.noCopy => ExportCheckStatus.noCopy,
      }, directory: check.directory);
    } on PlatformException catch (error) {
      _logger.w('Checking the copy failed', error: error);
      return const ExportCheck(ExportCheckStatus.unverifiable);
    }
  }

  // An error here is a permission the provider did not grant: the folder
  // stays the previous one, and whoever chose it must know.
  @override
  Future<bool> chooseSaveFolder() async {
    if (!_exportsEnabled) return false;
    try {
      onSaveFolderChanged(await _hostApi.chooseSaveFolder());
      return true;
    } on PlatformException catch (error) {
      _logger.w('Chosen folder not usable', error: error);
      return false;
    }
  }

  @override
  Future<void> resetSaveFolder() async {
    if (!_exportsEnabled) return;
    try {
      onSaveFolderChanged(await _hostApi.resetSaveFolder());
    } on PlatformException catch (error) {
      _logger.w('Going back to the default copies folder failed', error: error);
    }
  }

  @override
  Future<void> requestNotificationPermission() =>
      _quietly(_hostApi.requestNotificationPermission);

  @override
  Future<void> declineNotificationPermission() =>
      _quietly(_hostApi.declineNotificationPermission);

  @override
  Future<void> openNotificationSettings() =>
      _quietly(_hostApi.openNotificationSettings);

  @override
  Future<void> setLanSharing(bool enabled) async {
    if (!_lanEnabled) return;
    if (_lanHost case final host?) return host.setSharing(enabled);
    await _quietly(() => _hostApi.setLanSharing(enabled));
  }

  @override
  Future<void> revokeLanClient(String id) async {
    if (!_lanEnabled) return;
    if (_lanHost case final host?) return host.revoke(id);
    await _quietly(() => _hostApi.revokeLanClient(id));
  }

  @override
  Future<void> stopLanPlayback(String clientId) async {
    if (!_lanEnabled) return;
    if (_lanHost case final host?) return host.stopPlayback(clientId);
    await _quietly(() => _hostApi.stopLanPlayback(clientId));
  }

  @override
  Future<void> cancelPairing() async {
    if (!_lanEnabled) return;
    if (_lanHost case final host?) return host.cancelPairing();
    await _quietly(_hostApi.cancelPairing);
  }

  // A broken channel does not pair: to whoever looks at the screen it is like
  // a feature that is not there, and it is written to the log.
  @override
  Future<PairingOutcome> beginPairing(
    String host,
    int port,
    String secret,
    String name,
  ) async {
    if (!_lanEnabled) return PairingOutcome.unavailable;
    if (_lanHost case final lanHost?) {
      return lanHost.beginPairing(host, port, secret, name);
    }
    try {
      return switch (await _hostApi.beginPairing(host, port, secret, name)) {
        NativePairingOutcome.paired => PairingOutcome.paired,
        NativePairingOutcome.unavailable => PairingOutcome.unavailable,
        NativePairingOutcome.sharingOff => PairingOutcome.sharingOff,
        NativePairingOutcome.serviceStopped => PairingOutcome.serviceStopped,
        NativePairingOutcome.bindFailed => PairingOutcome.bindFailed,
        NativePairingOutcome.noWifi => PairingOutcome.noWifi,
        NativePairingOutcome.noIpv4 => PairingOutcome.noIpv4,
        NativePairingOutcome.notSameNetwork => PairingOutcome.notSameNetwork,
        NativePairingOutcome.announceFailed => PairingOutcome.announceFailed,
        NativePairingOutcome.expired => PairingOutcome.expired,
        NativePairingOutcome.cancelled => PairingOutcome.cancelled,
      };
    } on PlatformException catch (error) {
      _logger.w('Pairing not started by the native side', error: error);
      return PairingOutcome.unavailable;
    }
  }

  @override
  Future<PairingCameraResult> openPairingCamera() async {
    if (!_lanEnabled) return PairingCameraResult.noApp;
    try {
      return switch (await _hostApi.openCamera()) {
        NativeCameraResult.opened => PairingCameraResult.opened,
        NativeCameraResult.noApp => PairingCameraResult.noApp,
      };
    } on PlatformException catch (error) {
      _logger.w('Camera not opened by the native side', error: error);
      return PairingCameraResult.noApp;
    }
  }

  // For the commands whose outcome shows anyway in the state the native side
  // sends back (start, stop, permissions): their callers have nothing more to
  // say.
  Future<void> _quietly(Future<void> Function() call) async {
    try {
      await call();
    } on PlatformException catch (error) {
      _logger.w('Call to the native side failed', error: error);
    }
  }
}

/// iOS: the TLS front over the bridge. The service type is the app's, from
/// the configuration: the server behind it does not need to know it.
class _NativeLanTlsFront implements LanTlsFront {
  _NativeLanTlsFront({
    required this._hostApi,
    required this.facts,
    required this._serviceType,
    required this._logger,
  });

  final EngineHostApi _hostApi;
  final String _serviceType;
  final Logger _logger;

  @override
  final ValueListenable<LanTlsFrontFacts> facts;

  @override
  Future<LanTlsFrontInfo?> prepare() async {
    try {
      final info = await _hostApi.prepareLanFront();
      if (info == null) return null;
      return LanTlsFrontInfo(
        fingerprint: info.fingerprint,
        dataDir: info.dataDir,
        incomingDir: info.incomingDir,
        deviceName: info.deviceName,
      );
    } on PlatformException catch (error) {
      _logger.w('The TLS identity is not available', error: error);
      return null;
    }
  }

  // A channel that fails counts as a port that did not open: the server
  // tries again at the next change, as after a real one.
  @override
  Future<LanTlsFrontOpen> open({
    required String address,
    required int port,
    required int relayPort,
    required String relaySecret,
    required bool advertise,
  }) async {
    try {
      return switch (await _hostApi.openLanFront(
        address,
        port,
        _serviceType,
        relayPort,
        relaySecret,
        advertise,
      )) {
        NativeLanFrontOpen.listening => LanTlsFrontOpen.listening,
        NativeLanFrontOpen.bindFailed => LanTlsFrontOpen.bindFailed,
      };
    } on PlatformException catch (error) {
      _logger.w('The TLS front did not open', error: error);
      return LanTlsFrontOpen.bindFailed;
    }
  }

  @override
  Future<void> close() async {
    try {
      await _hostApi.closeLanFront();
    } on PlatformException catch (error) {
      _logger.w('The TLS front did not close', error: error);
    }
  }

  @override
  Future<void> setStreaming(bool streaming) async {
    try {
      await _hostApi.setLanStreaming(streaming);
    } on PlatformException catch (error) {
      _logger.w('The keep-alive did not hear of the stream', error: error);
    }
  }
}
