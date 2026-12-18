import 'package:amule_api/amule_api.dart';

/// How the app wants the engine: everything the plugin cannot decide on its
/// own, because it depends on who uses it (a name, a folder, a key).
///
/// Passed once to `AmuleEngine.start`. On Android the native side keeps it: a
/// sticky restart of the foreground service arrives with no Dart, and must
/// still know the ports, the URLs and the copies folder.
class AmuleEngineConfig {
  const AmuleEngineConfig({
    required this.portMappingDescription,
    required this.desktopConfigDirName,
    required this.secretsKey,
    this.apiPort = AmuleEndpoints.apiPort,
    this.ecPort = AmuleEndpoints.ecPort,
    this.tcpPort = AmuleEndpoints.ed2kTcpPort,
    this.udpPort = AmuleEndpoints.ed2kUdpPort,
    this.wifiOnlyDefault = true,
    this.serverMetUrls = defaultServerMetUrls,
    this.nodesDatUrls = defaultNodesDatUrls,
    this.export,
    this.autoStartOnResume = true,
    this.lanShare,
  });

  /// The sources of `server.met` and `nodes.dat` when they are missing: one
  /// place for Android and the desktop.
  static const List<String> defaultServerMetUrls = [
    'https://upd.emule-security.org/server.met',
    'https://www.gruk.org/server.met',
  ];
  static const List<String> defaultNodesDatUrls = [
    'https://upd.emule-security.org/nodes.dat',
  ];

  /// `amuleapi`'s HTTP port on the loopback. The app's HTTP client takes it
  /// from here, through [apiOrigin]: `AmuleEngine.start` checks (in debug)
  /// that a loopback `baseUrl` calls this very port.
  ///
  /// The ports of this class are rewritten into `amule.conf` at every start,
  /// into an existing file too (`withPorts`, on the desktop and in Kotlin):
  /// changing them here applies to an earlier install as well.
  final int apiPort;

  /// `amuleapi`'s origin, without `/api`: the client's paths are written
  /// whole, with `/api/v1`. It is the `baseUrl` of the app's HTTP client.
  String get apiOrigin => 'http://${AmuleEndpoints.loopbackHost}:$apiPort';

  /// `amuled`'s External Connections port, the one `amuleapi` uses.
  final int ecPort;

  /// The eD2k ports towards the network. The servers' UDP port is [tcpPort] +
  /// 3, as `amuled` computes it.
  final int tcpPort;
  final int udpPort;

  /// «Wi-Fi only» until the person changes it.
  final bool wifiOnlyDefault;

  /// The start of the UPnP mappings' description: it is also how our own are
  /// recognised (together with the IP). Whoever opens the router's panel sees
  /// it.
  final String portMappingDescription;

  final List<String> serverMetUrls;
  final List<String> nodesDatUrls;

  /// The name of the data folder on the desktop (in `Application Support`, in
  /// `%APPDATA%`, in `~/.local/share`).
  final String desktopConfigDirName;

  /// The keychain key of the desktop engine's secrets. Changing it means new
  /// secrets.
  final String secretsKey;

  /// Copies of the finished files in a public folder, inside the person's
  /// Downloads folder, on Android and on the desktop: amuled always writes
  /// into a folder of its own. null: no copies, and the files stay in the
  /// engine's folder (on the desktop `Incoming` in the data folder).
  final AmuleExportConfig? export;

  /// Android: the engine restarts by itself when the app comes back to the
  /// foreground (never after the person stopped it).
  final bool autoStartOnResume;

  /// Home sharing: Android serves the finished files to the paired devices on
  /// the local network. null: the feature does not exist for this app, and
  /// the gateway reports it unavailable.
  final AmuleLanShareConfig? lanShare;
}

/// Home sharing as the app wants it. No defaults: the port and the service
/// type belong to the app's protocol, which the plugin does not know.
class AmuleLanShareConfig {
  const AmuleLanShareConfig({
    required this.port,
    required this.serviceType,
    required this.streamUploadCapKibps,
  });

  /// The phone server's TCP port, fixed: no fallback to another one.
  final int port;

  /// The DNS-SD type the phone is found by after an address change (for
  /// example `_name._tcp`).
  final String serviceType;

  /// amuled's upload, in KiB/s, while a device is playing: the phone's Wi-Fi
  /// is the bottleneck.
  final int streamUploadCapKibps;
}

/// Where the finished files go.
class AmuleExportConfig {
  const AmuleExportConfig({required this.folderName});

  /// The copies folder under `Download`: on Android when the person has not
  /// chosen another one; on the desktop `~/Downloads/<folderName>` (see
  /// `desktopExportDirPath`).
  final String folderName;
}
