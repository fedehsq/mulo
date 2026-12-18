import 'package:amule_engine/amule_engine.dart';
import 'package:amule_lan/amule_lan.dart' show LanProtocol;

import 'env.dart';

/// How this app wants the engine. Ports, the sources of the bootstrap files and
/// the rest stay the plugin's defaults: here are only the values that say whose
/// engine it is.
const AmuleEngineConfig engineConfig = AmuleEngineConfig(
  // Read by whoever opens the router's admin page: the port mappings must say
  // which app they belong to. It is also the prefix ours are recognised by.
  portMappingDescription: Env.appName,
  // The data folder on the desktop (Application Support, %APPDATA%,
  // ~/.local/share). The product name without the dot: it is a folder, and
  // Windows does not accept a name ending with a dot.
  desktopConfigDirName: 'Mulo',
  // The keychain key of the desktop engine's secrets. Stable: a new key means
  // new secrets, and a daemon already configured with the old ones refuses the
  // login (CLAUDE.md, *Persistence*).
  secretsKey: 'mule.desktop_engine_secrets',
  // The copies of the finished files in Download > Mulo — on Android, and on
  // the desktop in ~/Downloads/Mulo: it is the folder the UI texts name.
  export: AmuleExportConfig(folderName: 'Mulo'),
  // Home sharing: port and service type belong to the protocol, in
  // `amule_lan`, which the plugin does not know. amuled's upload drops to
  // 100 KiB/s while a device is playing: the phone's Wi-Fi is the bottleneck
  // (docs/plans/home_streaming_protocol.md, §5.5).
  lanShare: AmuleLanShareConfig(
    port: LanProtocol.defaultPort,
    serviceType: LanProtocol.serviceType,
    streamUploadCapKibps: 100,
  ),
);
