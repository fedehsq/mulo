// Pigeon's input: the contract between the native side (the Kotlin foreground
// service on Android, the Swift engine runner on iOS) and Dart.
// Regenerate from `packages/amule_engine/` with
// `fvm dart run pigeon --input pigeons/engine_bridge.dart`.
// Outside lib/: it is not the plugin's code, and nobody must import it.
import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/src/bridges/engine_bridge.g.dart',
    dartPackageName: 'amule_engine',
    kotlinOut: 'android/src/main/kotlin/amule/engine/EngineBridge.g.kt',
    kotlinOptions: KotlinOptions(package: 'amule.engine'),
    swiftOut: 'ios/amule_engine/Sources/amule_engine/EngineBridge.g.swift',
  ),
)
/// The engine's configuration, chosen by the app. The native side keeps it: a
/// sticky restart of the service arrives with no Dart, and must still know the
/// ports, the URLs and the copies folder.
class NativeEngineConfig {
  NativeEngineConfig({
    required this.apiPort,
    required this.ecPort,
    required this.tcpPort,
    required this.udpPort,
    required this.wifiOnlyDefault,
    required this.portMappingDescription,
    required this.serverMetUrls,
    required this.nodesDatUrls,
    required this.exportFolderName,
    required this.autoStartOnResume,
    required this.lanShare,
  });

  int apiPort;
  int ecPort;
  int tcpPort;
  int udpPort;
  bool wifiOnlyDefault;
  String portMappingDescription;
  List<String> serverMetUrls;
  List<String> nodesDatUrls;

  /// The folder under `Download` where the copies go; null: no copies.
  String? exportFolderName;
  bool autoStartOnResume;

  /// Home sharing; null: the feature does not exist for this app.
  NativeLanShareConfig? lanShare;
}

/// Home sharing as the app chooses it: the plugin has no defaults, not even for
/// the port.
class NativeLanShareConfig {
  NativeLanShareConfig({
    required this.port,
    required this.serviceType,
    required this.streamUploadCapKibps,
  });

  int port;
  String serviceType;
  int streamUploadCapKibps;
}

enum NativeEnginePhase { stopped, starting, running, waitingForWifi, failed }

enum NativeEngineFailure {
  none,
  missingBinaries,
  gaveUp,
  storageUnavailable,
  serviceRefused,
}

enum NativeNotificationState { granted, canAsk, denied }

class NativeEngineState {
  NativeEngineState({
    required this.phase,
    required this.failure,
    required this.wifiOnly,
    required this.onMeteredWifi,
    required this.notifications,
    required this.restartable,
    required this.backgroundKeepAliveAvailable,
    required this.backgroundKeepAlive,
  });

  NativeEnginePhase phase;
  NativeEngineFailure failure;
  bool wifiOnly;

  /// The current network is a metered Wi-Fi, like a hotspot: waiting for a
  /// Wi-Fi is not enough here, because the phone already has one.
  bool onMeteredWifi;
  NativeNotificationState notifications;

  /// A failed engine can be started again from the app (Android: the
  /// service restarts it). False on iOS, where the engine runs in the app's
  /// process and only a new launch starts it again.
  bool restartable;

  /// The native side can keep the engine running in the background when the
  /// person asks (iOS: a silent audio session while downloading). False on
  /// Android, whose foreground service always does.
  bool backgroundKeepAliveAvailable;

  /// The person's switch for it; false where it is not available.
  bool backgroundKeepAlive;
}

enum NativeExportPhase { pending, exported, failedNoSpace, failed }

/// The native side does not know the hashes: a file is recognised by name and size.
class NativeFileExport {
  NativeFileExport({
    required this.fileName,
    required this.sizeBytes,
    required this.phase,
    required this.canOpen,
  });

  String fileName;
  int sizeBytes;
  NativeExportPhase phase;
  bool canOpen;
}

enum NativeOpenResult { opened, noApp, notAllowed, missing, recopying }

enum NativeExportCheckStatus {
  confirmed,
  copyMissing,
  contentDiffers,
  unverifiable,

  /// iOS, where the copies sit in the app's own `Documents/`: the ledger has
  /// no copy of this original, or it is gone. Not a refusal: removing the
  /// original then deletes the file, and the app says so first (the
  /// desktop's rule).
  noCopy,
}

/// The outcome of the check that precedes every deletion of the original.
class NativeExportCheck {
  NativeExportCheck({required this.status, this.directory});

  NativeExportCheckStatus status;

  /// The original's folder, only with [NativeExportCheckStatus.confirmed].
  String? directory;
}

/// [appDocuments]: iOS, the app's own `Documents/`, which the Files app shows
/// under the app's name; nothing to choose, and the copies are opened where
/// they are.
enum NativeSaveFolderKind { downloads, chosen, unavailable, appDocuments }

/// Where the copies of the finished files go. [name] is the readable name of the
/// chosen folder, kept even when it is not reachable; null without a choice.
class NativeSaveFolder {
  NativeSaveFolder({
    required this.kind,
    this.name,
    this.copiesHalted,
    this.onIpad,
  });

  NativeSaveFolderKind kind;
  String? name;

  /// iOS: the ledger of the copies made is there but unreadable, and no copy
  /// is made (they would all be made again). Null where it cannot happen.
  bool? copiesHalted;

  /// With [NativeSaveFolderKind.appDocuments]: the device is an iPad, whose
  /// Files says «On My iPad» where an iPhone's says «On My iPhone».
  bool? onIpad;
}

/// Why the phone is not listening; [none] while it listens.
enum NativeLanReason {
  none,
  off,
  serviceStopped,
  noWifi,
  noIpv4,
  unknownNetwork,
  bindFailed,
}

/// The state of home sharing.
class NativeLanSharing {
  NativeLanSharing({
    required this.available,
    required this.enabled,
    required this.listening,
    required this.reason,
    required this.wifiPrefix,
    required this.onKnownNetwork,
    required this.port,
    required this.uploadLowered,
  });

  bool available;
  bool enabled;
  bool listening;
  NativeLanReason reason;

  /// `"a.b.c.d/n"`, host bits zeroed; null without a Wi-Fi with IPv4.
  String? wifiPrefix;
  bool onKnownNetwork;
  int? port;
  bool uploadLowered;
}

/// A paired device. The token is not there: the phone keeps only its hash.
class NativeLanClient {
  NativeLanClient({
    required this.id,
    required this.name,
    required this.pairedAtMs,
  });

  String id;
  String name;
  int pairedAtMs;
}

/// A paired device playing one of the phone's files: while it has a stream
/// open, and for 10 s after the last one (mpv reconnects at every seek). A
/// client with two files is two rows.
class NativeLanPlayback {
  NativeLanPlayback({
    required this.clientId,
    required this.clientName,
    required this.fileName,
  });

  String clientId;
  String clientName;
  String fileName;
}

enum NativePairingOutcome {
  paired,
  unavailable,
  sharingOff,
  serviceStopped,
  bindFailed,
  noWifi,
  noIpv4,
  notSameNetwork,
  announceFailed,
  expired,
  cancelled,
}

enum NativeCameraResult { opened, noApp }

/// iOS: the TLS front of home sharing (docs/plans/ios.md, phase 6). The
/// native side holds the key and terminates TLS 1.3 on the Wi-Fi; every
/// decision of the server is Dart's, on the loopback, behind it.
class NativeLanFrontInfo {
  NativeLanFrontInfo({
    required this.fingerprint,
    required this.dataDir,
    required this.incomingDir,
    required this.deviceName,
  });

  /// SHA-256 of the certificate's DER, 64 lowercase hex.
  String fingerprint;

  /// Where the server keeps its files: created, and excluded from backups.
  String dataDir;

  /// The engine's finished files: what the server lists.
  String incomingDir;

  /// The name the phone gives itself in the announce.
  String deviceName;
}

/// The facts the Dart server decides on: the Wi-Fi as `getifaddrs` and the
/// routing table see it, and whether the app can serve right now.
class NativeLanFrontFacts {
  NativeLanFrontFacts({
    required this.held,
    required this.wifiUp,
    this.address,
    this.prefixLength,
    this.gateway,
    required this.dnsServers,
  });

  /// The app is in the foreground, or the background keep-alive holds it:
  /// otherwise iOS suspends it within seconds, sockets included.
  bool held;
  bool wifiUp;

  /// The Wi-Fi's IPv4 address, the numerically lowest; null without one.
  String? address;
  int? prefixLength;

  /// The default route's IPv4 gateway; null without one.
  String? gateway;

  /// The resolver's IPv4 servers, as configured.
  List<String> dnsServers;
}

enum NativeLanFrontOpen { listening, bindFailed }

@HostApi()
abstract class EngineHostApi {
  /// Must be called first: keeps [config] and, if it asks to, starts the engine
  /// as the app coming back to the foreground would.
  void configure(NativeEngineConfig config);

  /// `amuleapi`'s password, generated for this install.
  @async
  String getApiPassword();

  NativeEngineState getEngineState();

  /// Reads the ledger from disk: off the main thread.
  @async
  List<NativeFileExport> getExports();

  /// Restarts the engine and clears the stop the user asked for.
  void startEngine();

  /// Stops the engine, and it stays stopped even when the app is reopened.
  void stopEngine();

  void setWifiOnly(bool wifiOnly);

  /// The background keep-alive's switch, kept by the native side; only
  /// where `backgroundKeepAliveAvailable`.
  void setBackgroundKeepAlive(bool enabled);

  /// Queries MediaStore and opens a descriptor: off the main thread.
  @async
  NativeOpenResult openExport(String fileName, int sizeBytes);

  /// Shows the finished file's folder in the system's file manager: iOS opens
  /// Files on the app's folder. [NativeOpenResult.notAllowed] where there is
  /// no folder to show (Android).
  @async
  NativeOpenResult showExportInFolder(String fileName, int sizeBytes);

  /// Compares the public copy's bytes with the original: slow on purpose.
  @async
  NativeExportCheck confirmExported(String fileName, int sizeBytes);

  /// Queries the chosen folder's provider: off the main thread.
  @async
  NativeSaveFolder getSaveFolder();

  /// Opens the system picker. Answers with the current folder, unchanged if the
  /// person cancelled.
  @async
  NativeSaveFolder chooseSaveFolder();

  /// Goes back to the copies folder under `Download`. The permission on the
  /// chosen folder stays while a copy made there uses it: the exporter gives
  /// it back afterwards.
  @async
  NativeSaveFolder resetSaveFolder();

  void requestNotificationPermission();

  void declineNotificationPermission();

  void openNotificationSettings();

  NativeLanSharing getLanSharing();

  /// Reads the clients file: off the main thread.
  @async
  List<NativeLanClient> getLanClients();

  /// Turns sharing on or off; with the service down it starts it to serve only.
  void setLanSharing(bool enabled);

  /// Removes the client and closes its streams; the last one takes the known networks with it.
  @async
  void revokeLanClient(String id);

  void cancelPairing();

  /// Announces the phone to the QR code's client and waits for its claim.
  /// Answers once, with the outcome.
  @async
  NativePairingOutcome beginPairing(
    String host,
    int port,
    String secret,
    String name,
  );

  /// Opens the system camera, to frame the pairing QR code: the link it reads
  /// then reaches the app. [NativeCameraResult.noApp] if there is no app to
  /// open it, or no Activity to open it from.
  NativeCameraResult openCamera();

  /// Who is playing one of the phone's files, right now.
  List<NativeLanPlayback> getLanPlaybacks();

  /// Stops a playback: closes the client's streams and refuses it the contents
  /// (`playback_stopped`) until it asks for the file list again. It stays
  /// paired.
  void stopLanPlayback(String clientId);

  /// iOS: home sharing is a Dart server behind a native TLS front, and the
  /// LAN methods above answer as unavailable. False on Android, whose server
  /// is native.
  bool hasLanFront();

  /// Loads the TLS identity, creating it the first time, and the folders.
  /// Null where there is no front, or the key cannot be made.
  @async
  NativeLanFrontInfo? prepareLanFront();

  NativeLanFrontFacts getLanFrontFacts();

  /// Listens with TLS 1.3 on [address], the Wi-Fi's, and never the wildcard,
  /// relaying every connection to `127.0.0.1:[relayPort]` after a first line
  /// with [relaySecret] and the peer's address. Already listening there, it
  /// only starts or stops the Bonjour record ([advertise]).
  @async
  NativeLanFrontOpen openLanFront(
    String address,
    int port,
    String serviceType,
    int relayPort,
    String relaySecret,
    bool advertise,
  );

  /// Closes the listener, its record and every relayed connection.
  void closeLanFront();

  /// A paired device is streaming: the background keep-alive holds the app
  /// for it too.
  void setLanStreaming(bool streaming);
}

@FlutterApi()
abstract class EngineEvents {
  void onEngineStateChanged(NativeEngineState state);

  void onExportsChanged(List<NativeFileExport> exports);

  void onSaveFolderChanged(NativeSaveFolder folder);

  void onLanSharingChanged(NativeLanSharing sharing);

  void onLanClientsChanged(List<NativeLanClient> clients);

  void onLanPlaybacksChanged(List<NativeLanPlayback> playbacks);

  void onLanFrontFactsChanged(NativeLanFrontFacts facts);
}
