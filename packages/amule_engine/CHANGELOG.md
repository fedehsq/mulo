# Changelog

## Unreleased

- Home sharing on iOS: the native side is the TLS front (a Secure Enclave
  key, TLS 1.3 on the Wi-Fi address, the Bonjour record, a relay to the
  loopback), and `AmuleEngine.start(lanServer:)` takes the server behind
  it (`LanServeHost`, built from a `LanServeContext`).

## 0.1.0

First version.

- `AmuleEngine.start` starts the engine and wires `amule_api`'s services on
  top of it (the authenticated repository, `EngineSyncService`,
  `SearchService`, server priorities, the preview), and forwards the app's
  lifecycle (`onAppResumed`, `onAppPaused`, `shutdown`). `AmuleEngineConfig`
  holds what the plugin cannot decide: ports, bootstrap URLs, the desktop
  data folder, the secrets key, the export folder, home sharing.
- `EngineGateway`: the engine's lifecycle (`EngineLifecycle`, with an
  `EngineFailure` when it cannot run), start and stop, Wi-Fi only, finished
  files (open, show in folder, confirm a copy before a removal), the save
  folder and the notification permission. `package:amule_engine/models.dart`
  has its models only; `package:amule_engine/testing.dart` has
  `FakeEngineGateway` and `FakePreviewSession`.
- **Android**: a Kotlin foreground service runs `amuled` and `amuleapi`, with
  a pigeon bridge to Dart. NAT-PMP, PCP and UPnP port mapping before the
  daemon starts, removed when the engine is no longer wanted; Wi-Fi-only and
  metered-network handling; copies of finished files into
  `Download/<folderName>` or a folder the user picks. The config is persisted,
  so a sticky restart runs with no Dart. The ports, `ECAddress` and
  `[AmuleApi] BindAddress` (the loopback) are rewritten into `amule.conf` at
  every start.
- **Desktop** (macOS and Windows): `amuled` and `amuleapi` as a sidecar,
  adopted, replaced or stopped only when the plugin can prove they are its
  own, from a `muleLock` or the process list (`ps`, or PowerShell's
  `Win32_Process` on Windows). Per-install secrets through
  `flutter_secure_storage`. The ports, `ECAddress`, `BindAddress` and a
  private `IncomingDir` are rewritten into `amule.conf` at every start. The
  reads begin once `amuleapi` listens and go on while the window is hidden;
  `onDownloadFinished` announces each finished file, and the Mac is kept from
  idle sleep while something downloads.
- Desktop failures are reported, not hidden: `EngineRunPhase.failed` with
  `missingBinaries`, `portInUse`, `staleLock` (a `muleLock` that cannot be
  proved ours, on every desktop) or `gaveUp`.
- Desktop: an `amuled` that exits by itself, or hangs (`GET /api/v1/health`
  failing for a minute while it is alive, `DesktopEngineWatchdog`), is
  restarted once; a second exit or hang within ten minutes is `gaveUp`.
- Desktop: finished files are copied into `~/Downloads/<folderName>`, or a
  folder chosen through the host's `chooseDesktopFolder`: an APFS clone on
  macOS, a reflink on Linux, a plain copy on Windows, never a link, under a
  free name and once per file (a ledger in the data folder). On macOS each
  copy is marked as downloaded (`com.apple.quarantine`), so Gatekeeper checks
  what an opened archive contains. `SaveFolder` reports the folder, a
  fallback, an unreachable choice and a halted ledger.
- macOS: before anything in the bundle runs, the plugin removes
  `com.apple.quarantine` from the engine in `Contents/Resources/bin` and
  `libs`, which Gatekeeper would otherwise kill at `exec`.
- **Preview**: `PreviewService` tells which downloads can already be played
  (MKV, WebM, MP3, AVI, MP4, from the parts on disk) and serves one at a time
  on a token-protected loopback HTTP server that holds reads across the parts
  not downloaded yet, with the file raised to high priority while it is open.
- **Home sharing** (Android, `AmuleEngineConfig.lanShare`): the phone serves
  its finished audio/video files to paired devices on known Wi-Fi networks,
  over TLS 1.3 with a key in `AndroidKeyStore` and a per-device token, paired
  by QR through the system camera. The gateway exposes `lanSharing`,
  `lanClients` and `lanPlaybacks`, and `setLanSharing`, `revokeLanClient`,
  `stopLanPlayback`, `openPairingCamera`, `beginPairing` and `cancelPairing`;
  the native side pushes `onLanSharingChanged`, `onLanClientsChanged` and
  `onLanPlaybacksChanged`. `amuled`'s upload is lowered while a device plays.
- The engine binaries are not shipped: they are fetched at build time from the
  aMule 3.2.0 release, verified against the SHA-256 in
  `amule_release.properties` and cached per user — by the Gradle task
  `fetchAmuleBinaries<Variant>` on Android, by `tool/engine_binaries.sh` on the
  desktop, run from a host app's Xcode phase
  (`dart run amule_engine:bundle_macos`) or CMake install step
  (`dart run amule_engine:bundle_windows`).
