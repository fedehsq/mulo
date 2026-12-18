# amule_engine

A Flutter plugin that starts and governs the [aMule](https://github.com/amule-org/amule)
P2P engine — `amuled` (eD2k and Kad) and `amuleapi` (REST + SSE in front of
it) — and wires the services of [`amule_api`](../amule_api) on top of it.

- **Android**: a Kotlin foreground service runs the engine, with a typed
  pigeon bridge to Dart, NAT-PMP/PCP/UPnP port mapping before the daemon
  starts, Wi-Fi-only and metered-network handling, and copies of finished files
  into `Download/<folder>` or a folder the user picks.
- **iOS** (26 and later): iOS lets no app start a process, so `amuled` and
  `amuleapi` run on two threads of the app's own process, from two frameworks
  this repository builds from aMule's source; Wi-Fi-only handling, NAT-PMP/PCP
  port mapping, a save when the app is hidden, and an opt-in background
  keep-alive (a silent, mixable audio session, only while something
  downloads; `EngineGateway.setBackgroundKeepAlive`). The engine ends only
  with the app: «stop» takes it off the networks and pauses its downloads.
- **Desktop** (macOS and Windows today; Linux by design): the same two
  binaries as a sidecar child process, adopted, replaced or stopped only when
  the plugin can prove they are its own.
- **Secrets**: a password generated per install for `amuleapi`, and a random
  `ECPassword` for `amuled` — on Android kept by the Kotlin side
  (`noBackupFilesDir`), on iOS by the Swift side in a this-device-only
  keychain item, on the desktop through `flutter_secure_storage`: the
  login keychain on macOS; on Windows a DPAPI-encrypted file,
  `%APPDATA%\<CompanyName>\<ProductName>\flutter_secure_storage.dat`, both
  names from the host app's `windows/runner/Runner.rc` — changing either moves
  the file, and the app starts with new secrets.
- **Home sharing** (opt-in through `lanShare`): the phone serves its
  finished audio/video files to paired devices on the home Wi-Fi, over TLS 1.3
  with a pinned certificate and a per-device token, paired by QR. On Android
  the server is the plugin's; on iOS the plugin is its TLS front (a Secure
  Enclave key, the Bonjour record) and the host app passes the server behind
  it to `AmuleEngine.start(lanServer:)`, as a `LanServeHost`.
- **Preview**: `PreviewService` tells which downloads can already be played,
  and serves one at a time on a token-protected loopback HTTP server that
  holds reads across the parts not downloaded yet.

It is the engine half of the app [Mulo.](https://github.com/fedehsq/mulo/blob/main/README.md), which is UI,
configuration and branding on top of it.

## Install

The packages are not on pub.dev: they are taken from this repository, with a
git dependency (pin a commit with `ref:` for a reproducible build).

```yaml
dependencies:
  amule_engine:
    git:
      url: https://github.com/fedehsq/mulo
      path: packages/amule_engine
```

A runnable host app, with the Android and macOS settings below already made,
is in [example/](example).

## Usage

Call `AmuleEngine.start` once, from your composition root, with the `Dio` your
app will use to talk to the engine. The plugin adds the authentication
interceptor to it and builds everything else:

```dart
import 'dart:ui';

import 'package:amule_engine/amule_engine.dart';
import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';

const engineConfig = AmuleEngineConfig(
  portMappingDescription: 'My App', // shown in the router's port-mapping list
  desktopConfigDirName: 'MyApp',    // the engine's data folder on the desktop
  secretsKey: 'my_app.engine_secrets', // keychain key: never change it later
  export: AmuleExportConfig(folderName: 'MyApp'), // Android: Download/MyApp
);

Future<AmuleEngine> startEngine() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dio = Dio(BaseOptions(baseUrl: engineConfig.apiOrigin));
  final engine = await AmuleEngine.start(config: engineConfig, httpClient: dio);

  // onHide/onShow, not onPause/onResume: Flutter enters `paused` only on iOS
  // and Android, and on the desktop `resumed` fires on every focus change.
  AppLifecycleListener(
    onShow: engine.onAppResumed,
    onHide: engine.onAppPaused,
    onExitRequested: () async {
      await engine.shutdown(); // stops the desktop daemon; no-op on Android
      return AppExitResponse.exit;
    },
  );
  return engine;
}
```

`AppExitResponse` comes from `dart:ui`. The started engine exposes:

| Member | What it is |
| --- | --- |
| `gateway` | `EngineGateway`: the engine's lifecycle (`EngineLifecycle`), start/stop, Wi-Fi only, finished-file exports, opening a finished file (and, on the desktop, showing it in its folder), the save folder, notification permission. |
| `repository` | `AmuleRepository` from `amule_api`, already authenticated. |
| `sync` | `EngineSyncService`: status and downloads, kept current from the SSE stream. |
| `search` | `SearchService`. |
| `preview` | `PreviewService`: `previewable` hashes, and `open(hash)` for a `PreviewSession` whose state carries the URL to play. |
| `gateway.lanSharing`, `lanClients`, `lanPlaybacks` | Home sharing's state, as `ValueListenable`s: whether it is available and on (and why not), the paired devices, who is playing what. `LanSharing.available` is false on the desktop and without `lanShare`. |
| `gateway.setLanSharing`, `revokeLanClient`, `stopLanPlayback` | Turn sharing on or off, unpair a device, stop a device's playback (it stays paired). |
| `gateway.openPairingCamera`, `beginPairing`, `cancelPairing` | Pairing: the system camera reads the QR and hands the link to the app; `beginPairing(host, port, secret, name)` announces the phone to that device and waits for its claim. |
| `onAppResumed()`, `onAppPaused()`, `shutdown()` | Forward the app's lifecycle. On the desktop `onAppPaused()` only suspends an open preview: the reads go on, because a desktop app usually keeps running with its window closed. |

On the desktop, `AmuleEngine.start` also takes `onDownloadFinished`, called
with each file that finishes while the app runs (on Android the foreground
service announces them itself), and keeps the Mac from idle sleep with
`caffeinate` while something is actually downloading. The reads begin once
`amuleapi` listens.

It also takes `chooseDesktopFolder`, a `Future<String?> Function()` that shows
the system's folder picker and returns the chosen path, or `null` when the
user cancels. The plugin draws no UI, so the host app supplies it (on macOS,
an `NSOpenPanel` behind the app's own platform channel). With it,
`gateway.saveFolder` reports `canChoose` and `gateway.chooseSaveFolder()`
makes the chosen folder the destination of the copies; without it, the
desktop save folder is fixed (`resetSaveFolder()` forgets a choice; offer it
when `saveFolder.canReset`). The folder must exist, be writable and lie
outside the engine's data folder; the choice is remembered in the data folder
and applies to future copies only — copies already made stay where they are
and are still opened from there. A chosen folder that later cannot be reached
is reported as `SaveFolderKind.unavailable`, and copies go to
`~/Downloads/<folderName>` until it comes back. `amuled`'s own `Incoming`
never moves.

Import `package:amule_engine/models.dart` in UI code: it has the models only
(lifecycle, exports, save folder, preview state). `package:amule_engine/testing.dart`
has `FakeEngineGateway` and `FakePreviewSession` for tests.

## Configuration

`AmuleEngineConfig` holds everything the plugin cannot decide by itself:

| Field | Default |
| --- | --- |
| `portMappingDescription`, `desktopConfigDirName`, `secretsKey` | required |
| `apiPort`, `ecPort` | `4713`, `4712` (`AmuleEndpoints`) |
| `tcpPort`, `udpPort` | `4662`, `4672`; the servers' UDP port is `tcpPort` + 3 |
| `wifiOnlyDefault` | `true` |
| `serverMetUrls`, `nodesDatUrls` | `defaultServerMetUrls`, `defaultNodesDatUrls` |
| `export` | `null`. With a folder name: on Android finished files are copied to `Download/<folderName>` (unless the user picked another folder); on the desktop they are copied into `~/Downloads/<folderName>` (or the folder the user picked, see `chooseDesktopFolder`; an APFS clone on macOS, a reflink where Linux has one), while `amuled` keeps its own in its private `Incoming` — never in the person's folder, because aMule shares everything in `IncomingDir`. Without it they stay in the engine's own folders. It also sets the free-space check: with a folder every download is counted twice (the engine's file and the copy; on macOS the clone may still be a full copy, on a volume that cannot clone), without it once. |
| `autoStartOnResume` | `true` |
| `lanShare` | `null`: no home sharing, and `gateway.lanSharing` says it is unavailable. An `AmuleLanShareConfig(port:, serviceType:, streamUploadCapKibps:)` turns it on (on iOS with `lanServer` too): the TLS port the phone serves on, the DNS-SD type it announces, and `amuled`'s upload in KiB/s while a device plays. The plugin has no default for any of them. |

On Android the config is handed to the native side and **persisted**, because
a sticky restart of the service arrives with no Dart running. `secretsKey`
must stay stable: a new key means new secrets, and a daemon configured with the
old ones refuses the login.

## The engine binaries

The plugin does not ship `amuled` and `amuleapi`. Their version and the
SHA-256 of every release artifact are in `amule_release.properties`, the one
source both build paths read:

- **Android**: the Gradle task `fetchAmuleBinaries<Variant>` downloads the
  static arm64 build into `~/.gradle/caches/amule_engine/`, verifies it,
  patches the syscalls Android's app seccomp filter blocks, and registers the
  result as generated `jniLibs` (`libamuled.so`, `libamuleapi.so`). A download
  or hash failure stops the build.
- **Desktop**: `tool/engine_binaries.sh fetch <platform>` (`macos`,
  `linux-x64`, `linux-arm64`, `windows-x64`) fills a per-user cache
  (`~/Library/Caches/amule_engine/` on macOS, `${XDG_CACHE_HOME:-~/.cache}/amule_engine/`
  elsewhere, or `$AMULE_ENGINE_CACHE`); `dart run amule_engine:bundle_macos`
  (which runs `tool/engine_binaries.sh bundle-macos`) copies them into the app
  bundle from an Xcode build phase, and `dart run amule_engine:bundle_windows`
  (`tool/engine_binaries.sh bundle-windows`) into `bin\` next to the Windows
  executable from a CMake install step.
- **iOS**: aMule publishes no iOS build, so `tool/engine_ios.sh` builds
  `AmuleDaemon.xcframework` and `AmuleApi.xcframework` from aMule's source
  release with the patches in `tool/ios_patches/`, and this repository
  publishes them (release `amule-ios-<version>-<revision>`). The plugin's Swift
  package (`ios/amule_engine/Package.swift`) declares them as SwiftPM binary
  targets: SwiftPM downloads each zip and checks it against the SHA-256 in
  `amule_release.properties`.

What the binaries actually do — ports, seccomp, login limiter, SSE, error
envelope — is in [docs/vendor/amule.md](https://github.com/fedehsq/mulo/blob/main/docs/vendor/amule.md).

## Platform notes

**Android** — the host app must:

- set `minSdk 29` and `abiFilters += "arm64-v8a"`: the engine is a static
  arm64 binary, and below Android 10 parts of the runner do not work;
- set `packaging { jniLibs { useLegacyPackaging = true } }`, so the binaries
  are extracted as executables;
- override the notification texts (`amule_engine_*` keys in
  `res/values*/strings.xml`; the plugin's defaults are English) and, if it
  wants its own, the small icon `@drawable/amule_engine_notification_icon`.

The permissions, the foreground service (`specialUse`) and the bootstrap
`server.met`/`nodes.dat` come in through manifest merging.

**iOS** — the host app must:

- set the deployment target to iOS 26 (`IPHONEOS_DEPLOYMENT_TARGET = 26.0`),
  and use Flutter's Swift Package Manager integration: the plugin is a Swift
  package, with no podspec;
- exclude the x86_64 Simulator (`EXCLUDED_ARCHS[sdk=iphonesimulator*]=x86_64`,
  for example in `ios/Flutter/Debug.xcconfig` and `Release.xcconfig`): the
  frameworks have an arm64 Simulator slice only;
- add `NSLocalNetworkUsageDescription` to `Info.plist`: the first NAT-PMP or
  PCP packet to the router raises iOS's Local Network prompt. Declined, the
  engine stays at Low ID, which still works;
- add `audio` to `UIBackgroundModes` in `Info.plist` for the background
  keep-alive: without it the switch changes nothing once the app is left,
  and iOS suspends the engine about 30 seconds later.

The engine's files live in `Library/Application Support/amule/`, excluded from
backups at every start; `server.met` and `nodes.dat` are downloaded from the
configured URLs when missing.

Until the iOS release exists, or to try a patch, build the frameworks and use
them locally:

```sh
tool/engine_ios.sh build <dist>          # about five minutes
tool/engine_ios.sh install-local <dist>  # into ios/amule_engine/LocalEngine/
AMULE_ENGINE_IOS_LOCAL=1 flutter build ios --simulator
```

With `AMULE_ENGINE_IOS_LOCAL=1` in the build's environment the Swift package
takes the frameworks from `LocalEngine/` instead of the release. Xcode opened
from the Dock does not see a shell's environment: set it for the session with
`launchctl setenv AMULE_ENGINE_IOS_LOCAL 1`, restart Xcode, and remove it with
`launchctl unsetenv AMULE_ENGINE_IOS_LOCAL`. SwiftPM caches the manifest's
answer by its environment: after switching, a package resolution (or
*File › Packages › Reset Package Caches*) picks the other source.

**macOS** — the host app must:

- add a Run Script build phase, after Flutter has assembled the app and
  before signing, with this one line:

  ```sh
  cd "$FLUTTER_APPLICATION_PATH" && "$FLUTTER_ROOT/bin/dart" run amule_engine:bundle_macos
  ```

  It finds the plugin through the app's package config (the pub cache, for a
  git dependency, or a path dependency), fetches the engine into the per-user
  cache and copies it into the bundle, reading Xcode's `TARGET_BUILD_DIR` and
  `CONTENTS_FOLDER_PATH`;
- leave `Contents/Resources/bin`, `Contents/Resources/libs` and
  `Contents/Resources/amule-licenses` to the plugin: the build phase replaces
  `amuled` and `amuleapi` in the first and the whole content of the other two
  (`rsync --delete`), so anything else put there is removed. The last one
  holds aMule's licence and those of the libraries its macOS build bundles,
  from the release archive;
- run **without the App Sandbox** (the engine is a child process that would
  inherit it);
- accept that, with an ad-hoc signature, macOS may ask once after each rebuild
  to let the app read its login-keychain item.

An app downloaded from the internet carries `com.apple.quarantine` on every
file, and Gatekeeper kills a quarantined `amuled` at `exec` («Open Anyway»
approves the app, not the binaries it launches). So at every start, before
running anything, the plugin removes that attribute — that one only — from
the bundle's `Contents/Resources/bin` and `Contents/Resources/libs`, and from
nothing else. It cannot where the bundle is read-only: the app run from its
mounted DMG, or translocated by macOS because the person did not move it with
the Finder. There the engine does not start until the app is moved (for
example into `/Applications`), or the attribute is removed by hand.

**Windows** — the host app must:

- append this block to `windows/CMakeLists.txt` (anywhere after
  `add_subdirectory(${FLUTTER_MANAGED_DIR})`; the end of the file is fine):

  ```cmake
  get_directory_property(AMULE_FLUTTER_ROOT DIRECTORY flutter DEFINITION FLUTTER_ROOT)
  install(CODE "
    execute_process(
      COMMAND \"${AMULE_FLUTTER_ROOT}/bin/cache/dart-sdk/bin/dart.exe\" run amule_engine:bundle_windows \"${CMAKE_INSTALL_PREFIX}\"
      WORKING_DIRECTORY \"${CMAKE_CURRENT_SOURCE_DIR}/..\"
      RESULT_VARIABLE AMULE_BUNDLE_RESULT)
    if(NOT AMULE_BUNDLE_RESULT EQUAL 0)
      message(FATAL_ERROR \"amule_engine:bundle_windows: \${AMULE_BUNDLE_RESULT}\")
    endif()
    " COMPONENT Runtime)
  ```

  At install time — the last step of `flutter build windows` — it finds the plugin through the app's package config and runs
  `tool/engine_binaries.sh bundle-windows` with Git for Windows' `bash`, found
  through `git` (which Flutter on Windows already requires), never the first
  `bash` on the `PATH`, often WSL's. It fetches the engine into the per-user
  cache and copies `amuled.exe`, `amuleapi.exe`, their DLLs and curl's
  `ca-bundle.crt` into `bin\` next to the app's executable, and aMule's
  licence with those of the libraries its Windows build bundles into
  `bin\licenses\`, replaced whole. That folder is the plugin's: every file in
  it the release does not ship is deleted (folders are left alone), so the
  app must keep nothing of its own there;
- expect Windows Defender Firewall to ask, at the first start, whether
  `amuled` («aMule eDonkey/Kademlia client») may accept connections — the
  person's choice: refused, other peers cannot connect to it;
- to offer `chooseDesktopFolder`, answer it from the runner (an
  `IFileOpenDialog` with `FOS_PICKFOLDERS`).

On Windows the plugin stops the engine with `taskkill /T /F`: there is no
graceful signal to send, so `amuled` skips the save it makes when it gets a
SIGTERM elsewhere.

**Linux** — not built yet: `libsecret` is needed, and the app's packaging must
copy the `bin/` printed by `engine_binaries.sh fetch linux-x64` into the
bundle.

## Tests

```sh
fvm flutter test                                      # the Dart side
cd ../../apps/mulo/android && ./gradlew :amule_engine:testDebugUnitTest   # the Kotlin side (JUnit)
cd ios/amule_engine && AMULE_ENGINE_HOST_TESTS=1 swift test   # the Swift decisions, on the Mac
```

The Swift suite needs neither the engine nor a Simulator: the decisions sit in
the package's `AmuleEngineCore` target, which builds for macOS too, and
`AMULE_ENGINE_HOST_TESTS=1` makes the manifest declare that target and its
tests only, without the Flutter dependency an app's build provides.

The Kotlin suite runs through the app's Gradle project and needs neither the
engine binaries nor a device. It runs only in the source repository, where the
plugin sits under `packages/` next to `amule_lan`, whose protocol fixtures it
reads, and the app that hosts it under `apps/`: a host app's build does not
include it, so a host app has no Kotlin tests of this plugin to run.

## Legal note

This plugin starts a peer-to-peer engine on public networks. While it runs it
shares the files you download with other people, and the peers you exchange
files with can see your IP address. **You are responsible for what you search
for, download and share** — and, if you ship it in an app, so are that app's
users: respect copyright and the laws of your country, and download only
content you have the right to obtain. The authors do not host, index or
control any content on the eD2k or Kad networks.

## License

GPL-3.0, like the app — see [LICENSE](LICENSE). The aMule binaries it downloads and bundles are
GPL-2.0-or-later (see [NOTICE](NOTICE)).
