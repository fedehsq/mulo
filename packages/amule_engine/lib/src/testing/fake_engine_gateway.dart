import 'package:amule_api/amule_api.dart';
import 'package:flutter/foundation.dart';

import '../models/engine_lifecycle.dart';
import '../models/file_export.dart';
import '../models/lan_sharing.dart';
import '../models/save_folder.dart';
import '../services/engine_gateway.dart';

/// The hand-written fake gateway: tests decide what the native side says and
/// look at what it was asked. The real one is tested on the channel, in
/// `test/services/engine_gateway_test.dart`.
class FakeEngineGateway implements EngineGateway {
  FakeEngineGateway({
    EngineLifecycle lifecycle = const EngineLifecycle(
      phase: EngineRunPhase.running,
    ),
    FileExports? exports,
    SaveFolder saveFolder = const SaveFolder(kind: SaveFolderKind.downloads),
    LanSharing lanSharing = const LanSharing.unavailable(),
    List<LanClient> lanClients = const [],
    List<LanPlayback> lanPlaybacks = const [],
    this.lanClientAvailable = false,
  }) : lifecycleNotifier = ValueNotifier(lifecycle),
       exportsNotifier = ValueNotifier(exports ?? FileExports(tracked: true)),
       saveFolderNotifier = ValueNotifier(saveFolder),
       lanSharingNotifier = ValueNotifier(lanSharing),
       lanClientsNotifier = ValueNotifier(lanClients),
       lanPlaybacksNotifier = ValueNotifier(lanPlaybacks);

  final ValueNotifier<EngineLifecycle> lifecycleNotifier;
  final ValueNotifier<FileExports> exportsNotifier;
  final ValueNotifier<SaveFolder> saveFolderNotifier;
  final ValueNotifier<LanSharing> lanSharingNotifier;
  final ValueNotifier<List<LanClient>> lanClientsNotifier;
  final ValueNotifier<List<LanPlayback>> lanPlaybacksNotifier;

  @override
  final bool lanClientAvailable;

  /// The devices whose playback was stopped, in order.
  final List<String> stoppedPlaybacks = [];

  /// What the picker chooses; null: the person cancels.
  SaveFolder? folderChoice;

  /// False: the permission on the chosen folder does not come.
  bool folderUsable = true;
  int folderResets = 0;

  OpenFileResult openAnswer = OpenFileResult.opened;
  ExportCheck exportCheck = const ExportCheck(
    ExportCheckStatus.confirmed,
    directory: '/in',
  );

  /// False: the native side refuses the switch, and the state stays as it was.
  bool acceptsWifiOnly = true;

  /// False: the native side refuses the keep-alive's switch, likewise.
  bool acceptsKeepAlive = true;

  final List<bool> wifiOnlyCalls = [];
  final List<bool> keepAliveCalls = [];
  final List<String> openedFiles = [];
  final List<String> shownFiles = [];
  int refreshCalls = 0;
  int startEngineCalls = 0;
  int stopEngineCalls = 0;
  int notificationPermissionRequests = 0;
  int notificationDeclines = 0;
  int notificationSettingsOpened = 0;

  /// What the camera answers, and how many times it was opened.
  PairingCameraResult cameraAnswer = PairingCameraResult.opened;
  int cameraOpenings = 0;

  @override
  ValueListenable<EngineLifecycle> get lifecycle => lifecycleNotifier;

  @override
  ValueListenable<FileExports> get exports => exportsNotifier;

  @override
  ValueListenable<SaveFolder> get saveFolder => saveFolderNotifier;

  @override
  ValueListenable<LanSharing> get lanSharing => lanSharingNotifier;

  @override
  ValueListenable<List<LanClient>> get lanClients => lanClientsNotifier;

  @override
  Future<void> setLanSharing(bool enabled) async {}

  @override
  Future<void> revokeLanClient(String id) async {
    lanClientsNotifier.value = [
      for (final client in lanClientsNotifier.value)
        if (client.id != id) client,
    ];
  }

  @override
  ValueListenable<List<LanPlayback>> get lanPlaybacks => lanPlaybacksNotifier;

  // Like the phone: the stopped device is no longer shown.
  @override
  Future<void> stopLanPlayback(String clientId) async {
    stoppedPlaybacks.add(clientId);
    lanPlaybacksNotifier.value = [
      for (final playback in lanPlaybacksNotifier.value)
        if (playback.clientId != clientId) playback,
    ];
  }

  @override
  Future<void> cancelPairing() async {}

  @override
  Future<PairingOutcome> beginPairing(
    String host,
    int port,
    String secret,
    String name,
  ) async => PairingOutcome.paired;

  @override
  Future<PairingCameraResult> openPairingCamera() async {
    cameraOpenings += 1;
    return cameraAnswer;
  }

  @override
  Future<bool> chooseSaveFolder() async {
    if (!folderUsable) return false;
    if (folderChoice case final choice?) saveFolderNotifier.value = choice;
    return true;
  }

  @override
  Future<void> resetSaveFolder() async {
    folderResets += 1;
    saveFolderNotifier.value = const SaveFolder(kind: SaveFolderKind.downloads);
  }

  @override
  Future<void> start() async {}

  @override
  Future<void> refresh() async => refreshCalls += 1;

  @override
  Future<String> apiPassword() async => 'segreto';

  @override
  Future<void> startEngine() async => startEngineCalls += 1;

  @override
  Future<bool> setWifiOnly(bool wifiOnly) async {
    wifiOnlyCalls.add(wifiOnly);
    if (!acceptsWifiOnly) return false;
    // Every field: a fake that drops one lets a test pass that, with the real
    // native side, would see the metered Wi-Fi warning disappear.
    final current = lifecycleNotifier.value;
    lifecycleNotifier.value = EngineLifecycle(
      phase: current.phase,
      failure: current.failure,
      wifiOnly: wifiOnly,
      nativeControlAvailable: current.nativeControlAvailable,
      onMeteredWifi: current.onMeteredWifi,
      notifications: current.notifications,
      restartable: current.restartable,
      backgroundKeepAliveAvailable: current.backgroundKeepAliveAvailable,
      backgroundKeepAlive: current.backgroundKeepAlive,
    );
    return true;
  }

  @override
  Future<bool> setBackgroundKeepAlive(bool enabled) async {
    keepAliveCalls.add(enabled);
    if (!acceptsKeepAlive) return false;
    final current = lifecycleNotifier.value;
    lifecycleNotifier.value = EngineLifecycle(
      phase: current.phase,
      failure: current.failure,
      wifiOnly: current.wifiOnly,
      nativeControlAvailable: current.nativeControlAvailable,
      onMeteredWifi: current.onMeteredWifi,
      notifications: current.notifications,
      restartable: current.restartable,
      backgroundKeepAliveAvailable: current.backgroundKeepAliveAvailable,
      backgroundKeepAlive: enabled,
    );
    return true;
  }

  @override
  Future<OpenFileResult> openExport(String fileName, int sizeBytes) async {
    openedFiles.add(fileName);
    return openAnswer;
  }

  @override
  Future<OpenFileResult> showInFolder(String fileName, int sizeBytes) async {
    shownFiles.add(fileName);
    return openAnswer;
  }

  @override
  Future<ExportCheck> confirmExported(String fileName, int sizeBytes) async =>
      exportCheck;

  @override
  Future<void> stopEngine() async => stopEngineCalls += 1;

  @override
  Future<void> declineNotificationPermission() async =>
      notificationDeclines += 1;

  @override
  Future<void> openNotificationSettings() async =>
      notificationSettingsOpened += 1;

  @override
  Future<void> requestNotificationPermission() async =>
      notificationPermissionRequests += 1;
}
