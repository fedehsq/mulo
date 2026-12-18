# iOS: the engine inside an app, on the owner's iPhone

What phase 0 of `docs/plans/ios.md` measured on 2026-12-06, on a real
device: aMule **3.2.0** built for iOS, `amuled` and `amuleapi` running inside
one app signed by the free team. The plan's section 11 defines the phase-0
go/no-go; the verdict is at the end. Nothing here is the Flutter app yet: the
harness is a minimal UIKit app made to measure.

## The setup

- **iPhone 17** (`iPhone18,3`), **iOS 27.0**, Developer Mode on, on the home
  Wi-Fi (`192.168.0.196`, gateway `192.168.0.1`).
- **Xcode 27.2** (27B52), iOS SDK 27.2, deployment target **26.0**.
- Signed by the owner's **free team**: the owner's Apple Development
  identity and its profile, "iOS Team Provisioning
  Profile: com.fedeveloper.mule4dummies.phase0", created by `xcodebuild
  -allowProvisioningUpdates`. The first launch needed the developer trusted
  in Settings › General › VPN & Device Management; after that, every install
  launched with no question.
- The harness bundle id is `com.fedeveloper.mule4dummies.phase0`, kept apart
  from the app's future one so that its test data never reaches the app.
- aMule **3.2.0** (`0db738e`), wxWidgets **3.3.4** (base, net, xml, static),
  Crypto++ **8.9.0** (master `5873a73`), Boost **1.92** headers.

## The build

The port of the spike's patch set from master to 3.2.0 went as the plan's
review predicted: smaller.

- **No `net/route.h` for aMule.** 3.2.0 compiled with only
  `netinet6/in6_var.h` and the three headers it includes (`sys/protosw.h`,
  `sys/kern_event.h`, `sys/sys_domain.h`) copied from the macOS SDK. The
  `MacBackgroundOnly` hunks do not exist in 3.2.0.
- **Every compile unit built at the first try** with the patch below: the only
  link failure was the missing `_main` of the two executables, which the
  frameworks replace.
- wxBase is configured with `--with-iphone` (or `--with-iphonesimulator`)
  `--disable-gui`, which builds the macOS base, so `__WXOSX_IPHONE__=1` is
  forced by hand (the spike's finding). `CC`/`CXX` need `-target` **and**
  `-isysroot`, or configure's first link fails on `-lSystem`.
- CMake with `CMAKE_SYSTEM_NAME=iOS` re-roots every `find_library` and
  `find_file` into the SDK, so `FindwxWidgets` failed twice (the wx regex
  library, then `wx/version.h`). `CMAKE_FIND_ROOT_PATH_MODE_{INCLUDE,LIBRARY,
  PACKAGE}=BOTH` and a `wx-config` wrapper that names the regex library by its
  full path fix it. The cryptopp module wants `-DCRYPTOPP_VERSION=890` when
  cross-compiling.
- Options: daemon and `amuleapi` only; UPnP, IP2Country, NLS, BFD, QUIC and
  the version check off; **`ENABLE_MMAP=OFF`** (patch 9 of the plan) and
  `HAVE_FALLOCATE=0`/`HAVE_POSIX_FALLOCATE=0` pre-set in the cache.
- `amuled` and `amuleapi` are linked as two **dynamic frameworks**,
  `AmuleDaemon` (5.8 MB, exports `_amuled_main`, `_amuled_save_now`) and
  `AmuleApi` (6.2 MB, exports `_amuleapi_main`), each from the link line
  CMake would have used for the executable, with `-dynamiclib`,
  `-install_name @rpath/<name>.framework/<name>`, the exported symbols and
  `-dead_strip`. Device and Simulator slices are joined with `xcodebuild
  -create-xcframework`. Both slices: `LC_BUILD_VERSION` platform 2 (iOS) / 7
  (Simulator), `minos 26.0`, `sdk 27.2`.
- Xcode's "Embed & Sign" re-signs them with the app: **the device loads both
  frameworks signed by the free team**, IOKit link (from wxBase and
  `muleappcore`) included.

The patch, against tag `3.2.0` (6 files, +83/−5):

- `src/CMakeLists.txt` (`amuled`'s ApplicationServices block) and
  `src/webapi/CMakeLists.txt` (CoreServices/ApplicationServices):
  `if (APPLE)` → `if (APPLE AND NOT IOS)`.
- `src/webapi/Api.cpp`: the two `#ifdef __WXMAC__` (LaunchServices lookup of
  the static dir) → `#if defined(__WXMAC__) && !defined(__WXOSX_IPHONE__)`.
- `src/ProtocolHandlerManager_mac.mm`: on `TARGET_OS_IPHONE`, stubs for
  `MacOwnBundleId`, `MacReadHandler`, `MacWrite`, `MacRemove` and
  `amule_url_log`, before the macOS body.
- `src/amuled.cpp`, under `AMULE_IOS_LIBRARY`: `main` becomes
  `extern "C" int amuled_main(int, char **)` (default visibility) and skips
  the daemon fork; and a new
  `extern "C" int amuled_save_now(int timeoutMs)`: it posts with `CallAfter`
  to amuled's own thread, which for every part file calls `FlushBuffer()` and
  `SavePartFile(true)`, then `SaveSourceSeeds()`, `knownfiles->Save()`,
  `clientcredits->SaveList()` and `theStats::Save()`; the caller waits on a
  condition variable up to `timeoutMs`. Returns 0 saved, 1 timed out, −1 not
  running.
- `src/webapi/App.cpp`, under `AMULE_IOS_LIBRARY`: `IMPLEMENT_APP_NO_MAIN`
  plus `extern "C" int amuleapi_main(int argc, char **argv)` calling
  `wxEntry`.

Not done in phase 0, and still needed (the plan's list): the signal handlers
in library mode, `exit()` on fatal paths, `ExitMainLoop`, NAT64, the
media-probe helper (`MediaProbe.cpp` still compiles its `posix_spawn` runner;
on iOS it can only fail), and the wx assert below.

### Where the scripts are

Phase 0 did not commit them. Phase 1 did, made into one script:
`packages/amule_engine/tool/engine_ios.sh`, with the patches in
`tool/ios_patches/` (see *Phase 1* below). Phase 0's were left in
`/private/tmp/claude-501/s/420979448220/scratchpad/ios-p0/`, a temporary
folder:

| Path | What |
|---|---|
| `amule-3.2.0/` | a `git worktree` of tag `3.2.0` with the patch applied |
| `amule-3.2.0-ios.patch` | the patch above, as `git diff` |
| `compat/` | `netinet6/in6_var.h` and the three `sys/` headers from the macOS SDK |
| `scripts/env.sh` | `device` → `iphoneos`, `arm64-apple-ios26.0`; `sim` → `iphonesimulator`, `arm64-apple-ios26.0-simulator`; SDK and clang from `xcrun` |
| `scripts/build-wx.sh` | `configure --with-iphone[simulator] --disable-gui --disable-shared --with-macosx-sdk=$SDK --with-macosx-version-min=26.0 --host=aarch64-apple-darwin --without-libtiff --without-liblzma CC="clang -target $TRIPLE -isysroot $SDK" CPPFLAGS=-D__WXOSX_IPHONE__=1`, then `make` (only `wxrc` fails, linking AppKit) |
| `scripts/build-cryptopp.sh` | `make static CXXFLAGS="-target $TRIPLE -isysroot $SDK -O2 -DNDEBUG -fPIC"` on a clone |
| `scripts/build-amule.sh` | the `wx-config` wrapper (drops AppKit, IOKit, CoreServices, System, ApplicationServices, Carbon; full path for `libwxregexu`; adds `-D__WXOSX_IPHONE__=1`), a stub `BoostConfig.cmake`, and the CMake line with the options above and `-DAMULE_IOS_LIBRARY` |
| `scripts/link-frameworks.sh` | the two frameworks, from `ninja -t commands`, with their `Info.plist` |
| `xcf/` | `AmuleDaemon.xcframework`, `AmuleApi.xcframework` |
| `harness/` | `main.m`, `Info.plist`, `Phase0.xcodeproj` |
| `scripts/p0cmd.sh` | drives the harness from the Mac (below) |

## The harness

One Objective-C file. At launch it creates `Library/Application
Support/amule/` (with `NSURLIsExcludedFromBackupKey`, set without error),
writes `amule.conf` (the desktop template, ports 4662/4672/4712,
`UPnPEnabled=0`, `[AmuleApi] Enabled=0`), `amuleapi.conf` (4713 on
`127.0.0.1`) and `amuleapi-passwords`, then runs `amuled_main` on a thread
with an 8 MB stack and `amuleapi_main` on another as soon as the EC port
answers. `amuleapi` accepts a bare MD5 record in `amuleapi-passwords`
(`admin=<md5 hex of the password>`) and rewrites it as PBKDF2
(`libwebcommon/Credentials.h`), so the host needs no `--set-admin-pass-stdin`
run. That is amuleapi's **legacy** path (`Credentials.h`, lines 52-54 at 3.2.0:
"early builds stored a bare 32-character MD5 hex digest… those lines still
verify"), kept for developer configs, and the plugin's iOS side relies on it
too (phase 2): re-check it at the 3.3 bump, and if it is gone write the
PBKDF2 record (`HashMd5Hex`'s format) instead. It logs in on the loopback REST API, writes a metrics line every 30 s
(app state, lock, audio, battery, CPU of the process, `phys_footprint`,
`/status`, `/downloads`), and calls `amuled_save_now(5000)` inside a
background task when the scene goes to the background.

It is driven from the Mac with no tap: `xcrun devicectl device copy to
--domain-type appDataContainer` puts a `Documents/cmd.json` in the container
(REST calls, keep-alive on/off, the NAT-PMP/PCP probe, the TLS test), the app
polls it every 2 s and writes `Documents/out/<id>.json`, which `devicectl
device copy from` reads back. `devicectl` also installed, launched,
`SIGKILL`ed (`device process signal`), read the crash logs
(`--domain-type systemCrashLogs`) and opened URLs (`--payload-url`).

## What was measured

### The engine runs on the device (criterion 1)

- `GET /api/v1/health` → `{"status":"ok","ec_connected":true}` on the app's
  loopback. EC port open **0.3 s** after `amuled_main` started.
- eD2k **connected** (server eMule Sunrise, **Low ID** 2376024) and Kad
  **connected**, firewalled, within 15 s of launch.
- Nothing in the sandbox refused a socket, a thread or the file layout. The
  config, `Temp` and `Incoming` live in the data container.
- On the **Simulator** (arm64, iOS 27.0) the same frameworks reached
  `ec_connected`, and a global search for "debian" over the loopback REST
  API returned 218 results.

### A download to completion (criterion 2)

- `debian-13.6.0-amd64-netinst.iso`, 791,674,880 bytes, found by a REST
  search on the phone. Started 12:31:44, finished 12:43:03, in the
  foreground, at **1–2.5 MB/s** from 2–3 sources at Low ID.
- Part files written in `Temp`, the file hashed ("Hashing downloaded file"
  12:43:02, "Finished downloading" 12:43:03) and moved to `Incoming`.
- Copied back to the Mac (20 s over the cable): its ed2k hash, computed
  independently, is `40ee8ef163dfa9c610fd7d46a2fd2504`, the one downloaded;
  its SHA-256 `65273bee…6664e7` equals Debian's own `SHA256SUMS` for 13.6.0.
- A second file, `debian-13.8.0-amd64-netinst.iso` (794,820,608 bytes),
  completed at 12:53:47 at up to **3.7 MB/s**.

### Memory and CPU

- `phys_footprint` of the whole process (both engines, the harness):
  **12–17 MB** while downloading. The jetsam report written at 13:08:52 lists
  the process at 877 pages of 16 KB (**14 MB**), lifetime peak 1,514 pages
  (**24 MB**). The Simulator's 160 MB RSS was not footprint.
- CPU of the process, over 30 s windows, as a share of one core: **3–9 %** in
  the foreground at 1–3.7 MB/s, **1.3–2.7 %** in the background at
  100–450 KB/s. Hashing a finished 755 MB file took about a second and did not
  show in a 30 s sample. Far from the 80 % background CPU limit.

### With the screen locked and the keep-alive on (criterion 3)

The silent, mixable audio session (`AVAudioSessionCategoryPlayback` with
`MixWithOthers`, a one-second silent WAV looped by `AVAudioPlayer`,
`UIBackgroundModes` `audio`) started with no error (`play=1`).

The phone was unplugged and locked at **12:54:06** and unlocked at
**13:08:46**: **14 min 40 s**, not the hour the criterion asks for.

- The process **ran the whole time**: the 30 s metrics never missed a beat
  (every gap 30.0 s), app state background, protected data unavailable.
- **Bytes kept arriving**: the three remaining downloads went from 210.6 MB to
  361.4 MB, **+150.8 MB in 14.5 min** (100–450 KB/s; they were slow sources
  before the lock too). eD2k and Kad stayed connected.
- **No kill**: no `EXC_RESOURCE`, no jetsam of Phase0, no crash log. The only
  jetsam event (13:08:52) killed `assetsd` for its per-process limit; Phase0
  was listed as active, frontmost, with no reason.
- The save on hide ran when the screen locked: `amuled_save_now` returned 0
  in **9 ms**.
- **Battery**: 95 % at the lock, 95 % at the unlock. `UIDevice.batteryLevel`
  moves in 5 % steps, so the drop over 14.7 min was under 5 %; that is all it
  says.

### A download surviving a kill (criterion 4)

- `SIGKILL` from `devicectl` mid-download, relaunch: every download came back
  and went on. The muleLock left by the kill did not stop the next start.
- The reinstall from Xcode kills the app too, and the harness read
  `/downloads` **0.5 s** after the next launch, before any source could add to
  it: `debian-13.8.0` resumed at **336.7 MB**, against **366.5 MB** read a few
  seconds before the kill: about **30 MB lost**, some 15–25 s of transfer at
  the 1.3–2.7 MB/s it had. The two slow downloads lost 0–0.2 MB. That is
  amuled's own periodic `.part.met` save; the save on hide does not run on a
  kill from the foreground.
- After the kill amuled rehashed the part files it found changed ("Finished
  rehashing", 1–3 s each).

### Reinstalling over the installed app

- **The container's contents are kept**: the secrets file, the part files,
  `amule.conf`, the downloads list.
- **The container's absolute path changes at every install**: `…/Application/
  6067A283…` → `43BB2E79…` → `4CE9060F…`.
- With `TempDir`/`IncomingDir` written once as absolute paths, the next start
  **aborted the whole app**: `wxMkdir` on the old `Temp` failed, the error's
  log line called `wxCallStrftime`, which asserted "strftime() failed", and
  aMule's assert handler (`MuleFatalAbortHandler`) raised `SIGABRT`
  (crash log `Phase0-2026-12-06-124910.ips`). Two consequences for phase 2:
  - the two paths are rewritten in `amule.conf` **at every start**, as the
    desktop does with `IncomingDir`; never stored as absolute paths anywhere
    else either. With that rewrite the next install started normally and every
    download resumed;
  - an assertion in library mode must not abort the app: the wx assert
    handler, and why `strftime` fails in wxBase-iOS's log timestamp, are
    patch-set work.

### Network

- **`PF_ROUTE` sysctl** (`NET_RT_FLAGS`, `RTF_GATEWAY`) works in the device
  sandbox: "default route via 192.168.0.1 on en0".
- **Local Network prompt**: shown at the first UDP send to the router (the
  NAT-PMP probe, 15 s after the first launch); the app went inactive at
  12:29:17 and active again at 12:29:18. The send made while the prompt was
  up failed with `EPIPE`. Once allowed, the packets went out: the router
  answered them with ICMP port unreachable (`ECONNREFUSED`).
- **NAT-PMP and PCP**: no mapping. This router does not listen on UDP 5351:
  `ECONNREFUSED` from the iPhone and from the Mac alike. So the iPhone stayed
  at **Low ID** on this network; whether a NAT-PMP/PCP router gives High ID
  is still to be seen on another network.
- The loopback (4712 EC, 4713 REST) needed no permission and no ATS
  exception beyond `NSAllowsLocalNetworking` for the harness's own
  `NSURLSession`.

### The TLS identity for home sharing

- **A Secure Enclave key works as a TLS 1.3 server identity.** P-256 created
  with `kSecAttrTokenIDSecureEnclave`, permanent,
  `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` + `PrivateKeyUsage`; a
  self-signed certificate written by hand in DER (`CN=amule-lan`, 2000-01-01
  to 2100-01-01, ECDSA-SHA256 by `SecKeyCreateSignature`), added to the
  keychain; `SecItemCopyMatching(kSecClassIdentity)` paired them (status 0);
  `sec_identity_create` on an `NWListener` with TLS min = max = 1.3, bound to
  the Wi-Fi address on 4714.
- From the Mac, `openssl s_client -tls1_3`: `TLSv1.3`,
  `TLS_AES_256_GCM_SHA384`, peer signature `ecdsa_secp256r1_sha256`,
  `subject=CN=amule-lan`, and the response body. The SHA-256 of the
  certificate it received equals the fingerprint the app computed
  (`816ea565…51f574`). `-tls1_2` was refused (alert 70, protocol version).
- The Secure Enclave key **cannot be exported**:
  `SecKeyCopyExternalRepresentation` fails (−4).
- **The plan's fallback does not hold**: a plain keychain key created with
  `kSecAttrIsExtractable: false` (permanent, this-device-only) **was exported
  by `SecKeyCopyExternalRepresentation` anyway**. On iOS that attribute does
  not make a software key non-exportable. So the Secure Enclave is the way to
  keep protocol §2's key rule; the software key is not a fallback with the
  same property. (Its listener was not served: the harness reused port 4714
  before the previous listener had let it go, `EADDRINUSE`; irrelevant once
  the key is exportable.)

### The pairing link

- `Info.plist` registers `CFBundleURLTypes` with the scheme `mulo`.
- Opened with `devicectl device process launch --payload-url` while the app
  was running, the link arrived in `scene:openURLContexts:` **verbatim**:
  `mulo://lan/pair?v=1&h=192.168.1.20,10.0.0.5&p=53123&s=5555…5555&n=Living%20room%20PC%20%C3%A9`
  — host `lan`, path `/pair`, the comma list and the percent-encoding intact,
  source application `(null)`.
- **From the Camera app: not tried.** It needs a person to scan the QR.

### Suspension without the keep-alive

With the phone unlocked and on the cable, the keep-alive was turned off and
Settings brought to the front (`devicectl device process launch
com.apple.Preferences`) at 13:09:56; Phase0 was brought back at 13:20:05.

- The save on hide ran at once: rc 0 in **21 ms**, source seeds saved for
  each part file.
- **Suspended within 27 s**: the metrics sample due at 13:10:23 never ran;
  the next one is 13:20:05, a 612.6 s gap. The downloads gained 1.5 MB in
  that time — the seconds before the suspension.
- **On return**, after 10 min: eD2k still connected to the same server, Kad
  connected, no disconnection in amuled's log, and the downloads moving again
  within 18 s (112–355 KB/s), with one of the two transferring sources lost.
  So 10 minutes of suspension did not cost the server connection here; the
  reclaimed sockets of TN2277 (a longer suspension, memory pressure, a
  network change) were not seen and are still to be tried.

## Go/no-go (the plan's section 11)

| # | Criterion | Result |
|---|---|---|
| 1 | The engine, signed by the free team, runs on the device and reaches `ec_connected` | **Go.** eD2k and Kad connected, `ec_connected: true`, nothing refused by the sandbox |
| 2 | A real download of a legal file completes in the foreground | **Go.** Debian 13.6.0 netinst, 755 MB, hashed and moved to `Incoming`, its SHA-256 equal to Debian's |
| 3 | The keep-alive holds an hour with the screen locked, bytes rising, no `EXC_RESOURCE` or jetsam kill | **Pending.** It held for the **14 min 40 s** the phone was locked: no missed sample, +150.8 MB, CPU under 3 %, 12 MB, no kill. The hour, and its battery cost, were not measured |
| 4 | Killed mid-download, the file resumes on relaunch losing no more than the progress since the last save | **Go.** All downloads resumed; at most ~30 MB (15–25 s of transfer) lost |

No criterion failed. Three of four are a go; the fourth is promising and
unfinished, and it decides the product (how far from the foreground the app
can download), not the build: phase 1 (the engine artefact) does not depend
on it. **Provisional go**, with criterion 3 to be completed before phase 4.

Changes to the plan the measurements call for:

- The **container path changes at every install**: `TempDir`/`IncomingDir`
  are rewritten in `amule.conf` at every start, and no absolute container
  path is ever persisted.
- **An assertion aborts the app in library mode** (here via
  `wxCallStrftime`): the patch set needs an assert handler that does not
  abort, and the `strftime` failure itself understood.
- **The key**: the Secure Enclave, not a "non-extractable" keychain key,
  which iOS exported anyway. Risk 6 of the plan is closed in favour of the
  Secure Enclave.

Still open from the phase-0 list:

- the full hour locked with the keep-alive, and the battery drop per hour
  (measured with something finer than `UIDevice`'s 5 % steps, or over long
  enough for them to count);
- the pairing link from the **Camera app** (the URL handling itself works);
- High ID through NAT-PMP or PCP, on a router that speaks them;
- Low ID on cellular, and an IPv6-only network;
- sockets after a suspension longer than 10 minutes;
- a finished file hashed while the app is in the background (both files
  finished in the foreground) — done in phase 4, below: two files, one
  second each, no kill.

## Phase 1: the artefact, built by the script (2026-12-06)

`packages/amule_engine/tool/engine_ios.sh build`, on the owner's Mac (Xcode
27.2, iOS SDK 27.2), from an empty cache: the four archives downloaded and
verified (about 107 MB), both platforms built, checked and packaged in
**about five minutes** (5 min 0 s wall clock, 10 cores; the downloads
before it, at this connection's ~1 MB/s, took about two). CMake 4.5.1
and Ninja 1.13 from pip, as in phase 0.

| File | SHA-256 | Size |
|---|---|---|
| `AmuleDaemon.xcframework.zip` | `d9c4957d25e19f8b0b90edd60b59dee99e9d891e789b626f95fb92120bdf0872` | 4,486,825 B |
| `AmuleApi.xcframework.zip` | `7c1c1e10420b6d143330c4f27a1e58f037b91679b03dbc2e2174ca78222496b1` | 4,119,829 B |
| `aMule-3.2.0-ios-1-src.tar.gz` | changes with the properties file it contains | 107 MB |

- **What it is**: the same as phase 0. Each slice exports exactly its entry
  points (`_amuled_main`, `_amuled_save_now`; `_amuleapi_main`),
  `LC_BUILD_VERSION` platform IOS / IOSSIMULATOR, `minos 26.0`, `sdk 27.2`;
  only `AmuleDaemon` defines an Objective-C class (`wxWebSessionDelegate`).
  The binaries are 500–600 bytes larger than phase 0's (the assert handler,
  and Crypto++'s 8.9.0 release instead of master), 5.8 and 6.2 MB.
- **Reproducible on this Mac**: two builds in different folders gave
  byte-identical zips. The first try did not: the binaries were identical,
  but `xcodebuild -create-xcframework` listed the two slices in either order
  in the XCFramework's `Info.plist`; the script now sorts them. No build path
  is left in the binaries (`strings`). Not tried: another Mac, or the CI
  runner's Xcode, which may differ (`docs/plans/ios.md`, section 14).
- **2026-12-18**: no CI runner can rebuild these hashes — `macos-26` carries
  Xcode 26.0 to 26.6, no 27.x — so `engine-ios.yml` and the release's `ios`
  job pin Xcode 26.6, and the published hashes are re-pinned from that
  workflow's build. The table above stays as what the 27.2 build gave;
  the 26.6 build has not been run on the iPhone yet.
- The hashes above are those of the build with the frameworks' bundle ids
  `amule.engine.ios.*`; the device run below used the build before that
  rename (`org.amule.ios.*`, otherwise identical), and the Simulator was run
  again on the renamed one.
- **The Simulator** (iPhone 17e, iOS 27.0), with phase 0's harness linked
  against the new XCFrameworks (`install-local`): `GET /api/v1/health` →
  `ec_connected: true` 2 s after launch; eD2k connected (Low ID), Kad
  connected; a global REST search for "debian" returned 384 results.
- **The iPhone 17**, the same harness signed by the free team and installed
  over phase 0's: `ec_connected: true`, eD2k connected, Kad connected,
  downloading at 700 KB/s.
- **The assert fix, on the iPhone**: launched with `TempDir`/`IncomingDir`
  pointing at a folder that cannot be created (`/System/stale-container/…`,
  the harness's `P1_STALE_PATHS`), the shape of phase 0's crash. The log
  line of the failed `wxMkdir` came out with an **empty timestamp**
  (`13:46:13: : Error: Directory … couldn't be created`) — the value
  `wxCallStrftime` returns after its failed assertion — and the app **stayed
  up**: aMule fell back to the default folders of the container and reached
  `ec_connected`. On the Simulator the same run logged a full timestamp
  (`01:45:24 PM: Error: …`): there `strftime` does not fail, so only the
  device reproduces it. Why the device's `strftime` fails is still not
  understood.
- **SwiftPM**, tried with a scratch package (`docs/plans/ios.md`, section 14):
  the two XCFrameworks as binary targets by path build for the Simulator; a
  manifest that chose between path and URL by looking at the disk was cached
  by SwiftPM and kept its first answer, so the choice reads
  `AMULE_ENGINE_IOS_LOCAL` from the environment instead. By URL, the
  resolution cannot succeed until the repository and its release exist.


## Phase 4: the background keep-alive (2026-12-06)

The app's own keep-alive (`docs/plans/ios.md`, section 17): the switch in
Settings, a silent mixable `AVAudioPlayer` loop while something is worth
downloading, decided natively from `GET /downloads` every 10 s.

### On the Simulator

iPhone 17e, iOS 27.0, debug, the local engine; the plugin's `os_log`
(`subsystem == "amule.engine"`) read with `log stream`, the app driven
through its VM service:

- The switch shows in Settings › Motore (the gateway's capability), off;
  turned on, `.engine_state` gained `keep_alive=true`, and **no audio** while
  the only downloads had no source (two Debian netinst, `tot=0` for 14
  minutes on this Low ID).
- Big Buck Bunny started and found its sources: **«Keep-alive audio on»**
  within 7 s of the download being added.
- Every download paused from the app: **off 2 s later**; resumed: **on**
  within 9 s (the next read).
- The switch off: **off at once**; on again: **on** 6 s later.
- «Ferma»: **off** in the same millisecond as the engine left the networks;
  «Riavvia»: on again with the resume — too early: the runner still held
  the read from before the stop. Fixed afterwards (a stop or the switch off
  forgets it, and the next read decides); the fix went on the iPhone for the
  second run below, not re-run on the Simulator.

The Simulator does not suspend apps as a device does, so it says nothing
about the background.

### On the iPhone 17

iOS 27.0, the release build signed with the owner's free-team identity
under the phase-0 id (as in phase 3). With no tap available, the switch was
set in `.engine_state` (`keep_alive=true`) and the downloads added by
writing amuled's own `ED2KLinks` file into the engine's folder
(`devicectl device copy to`; amuled reads it every second and deletes it).
Progress was read from the Mac every 30 s: each `.part.met` copied back and
its gaps summed (completed bytes), and the modification times of the
engine's files — `statistics.dat` is rewritten about once a minute while
amuled runs, so it is a heartbeat that stops when the process is suspended.
The app was sent to the background by bringing **Settings** to the front
(`devicectl device process launch com.apple.Preferences`); **the screen's
lock state was not controlled** (no lock from the Mac), so this is "another
app in front", not "locked".

**Keep-alive on**, two downloads running (Debian 13.5.0 netinst, 755 MB;
Big Buck Bunny 2008, 125 MB, CC BY), app to the background at 16:45:13:

- The save on hide ran (amuled: «saved on request of the host», 16:45:13).
- **Bytes kept arriving for the whole 14 minutes**: Debian went from
  121.4 MB to complete, **+670 MB at about 0.8 MB/s**, every 30 s sample
  higher than the one before but one; the heartbeat never missed a minute.
- **Both files finished in the background**, hashed and moved to `Incoming`:
  Big Buck Bunny at 16:56:19, Debian at 16:59:14 («Hashing downloaded
  file» → «Finished downloading» in **one second** each). No kill, so the
  hash pass needs no throttle (`docs/plans/ios.md`, section 17).
- **Then the keep-alive let go, as it should**: what was left (a file with
  no source) is not worth the battery, so the audio stopped, and the
  heartbeat due at 16:59:49 never came — **suspended within 35 s** of the
  last download finishing.

**Keep-alive off** (the build with the fix above), Linux Mint 22.3
Cinnamon (2.88 GB) downloading in the foreground, app to the background at
17:10:20:

- The save on hide ran (17:10:21).
- **Suspended within 25 s**: the heartbeat, until then at :46 of every
  minute, never came at 17:10:46, nor for the next ten minutes, and the
  download's completed bytes stayed at 978.9 MB — phase 0's 27 s, again.
- Brought back at 17:20:25 (10 min 4 s later): the heartbeat at 17:21:25,
  and the download moving again at once (978.9 → 1,178.7 MB by 17:22:58).
  amuled logged no disconnection and no reconnection: ten minutes of
  suspension cost the server and Kad nothing, as in phase 0.

What this run does not say: the screen was not locked on purpose, and the
hour locked with the battery's cost is still the owner's
(`docs/plans/ios.md`, section 17, the checklist). Interruptions (a call),
route changes and a media services reset were not provoked on the device:
their handling rests on `keepAliveAudioStep`'s tests.

## Phase 5: Files and the share sheet (2026-12-06)

- With `UIFileSharingEnabled` and `LSSupportsOpeningDocumentsInPlace`, the
  app's `Documents/` appears in Files under the display name, «Mulo.»; iOS
  27 labels the place «Su iPhone» in Italian («On My iPhone» in English).
  Dotfiles there (`.amule-copy-…`) are not shown.
- `shareddocuments://` followed by an absolute path opens Files (an
  undocumented scheme): with the `Documents/` folder it shows its parent,
  «Su iPhone», with the app's folder; with a file inside it, the file's
  preview. On a Simulator where Files had never run, the first one opened
  «Recenti» instead. No `LSApplicationQueriesSchemes` is needed to open it.
- `UIActivityViewController` on a file in the app's private `Library/`
  works: the sheet offers «Salva su File» and the apps that take it.
- `clonefile` from `Library/Application Support/` into `Documents/` works on
  the iPhone 17: the exporter logs each copy's kind, and a 20 MB file pushed
  into `Incoming` was «copied as a clone» (the console of `devicectl device
  process launch --console` shows `os_log` at `notice` only with
  `OS_ACTIVITY_DT_MODE=enable`; `info` lines never). Earlier, eight files
  (about 11 GB) were in place within 25 s of a launch.
- A file `devicectl device copy to` writes into a watched folder fires the
  folder's `DispatchSource` while still empty: the pass saw it at size 0
  and left it, and the content arrived with no further folder event.
- `URLResourceValues.fileProtection` is read-only; the class is set with
  `FileManager.setAttributes([.protectionKey: …])`.
- amuled keeps paths as configured: on the device its log names
  `/var/mobile/Containers/…`, not the resolved `/private/var/…`.
- `devicectl` cannot delete a file in an app's container;
  `pymobiledevice3 apps rm <bundle id> <path>` can.

## Phase 6: home sharing's TLS front (2026-12-06)

The iPhone 17 on the home Wi-Fi (`192.168.0.196/24`, gateway `192.168.0.1`,
the DHCP's DNS `172.18.1.10`), the app's release build signed by hand with
the owner's identity under the phase-0 id; the switch and a known network
seeded by writing `sharing.json` and `networks.json` into
`Library/Application Support/amule-lan/` with `devicectl device copy to`
(no tap from the Mac); a Mac on the same Wi-Fi as the client:

- **A Secure Enclave key backs the server identity in the app too**, as in
  phase 0's harness: the first launch made the key and the certificate, and
  `identity.json` (the Dart server's) holds the fingerprint the front
  computed, `2ae36551…4c810a08a6`.
- `openssl s_client -tls1_3` (OpenSSL 4.1.1): `TLSv1.3`,
  `TLS_AES_256_GCM_SHA384`, peer signature `ecdsa_secp256r1_sha256`,
  `subject=CN=amule-lan`, a self-signed leaf; the SHA-256 of the DER it
  received equals that fingerprint. `-tls1_2`: alert 70 (protocol version).
  Plain HTTP on the port: the connection closes with nothing.
- `dns-sd -B _amule-lan._tcp`: an instance with a random 8-hex name,
  resolving to `<device name>.local.:4714`, TXT `v=1` only. With
  sharing turned off and the app relaunched the port closed at once; the
  Mac's cache still listed the old instance for a while.
- **The network id computed from the Mac's view of the Wi-Fi matched**: the
  id written into `networks.json` was the iOS recipe over
  `192.168.0.0/24`, `192.168.0.1`, no DHCP, `172.18.1.10`, and the phone
  listened on it — so `res_9_getservers` on the device reports the DHCP's
  DNS, and the `PF_ROUTE` gateway is the Wi-Fi's.
- Through the relay, the request order of protocol §8: `GET /api/v1/files`
  → `401` with `WWW-Authenticate: Bearer`; a well-formed wrong token →
  `401`; `GET /` → `404 not_found`; `GET /api/v2/files` → `404
  unsupported_version`; `POST /api/v1/pairing/claim` with no pairing
  pending → `403 pairing_closed`; `GET` on it → `405` with `Allow: POST`.

After the security review, with a paired client seeded (a token made on
the Mac, its hash in `clients.json`; removed afterwards) and the server in
its own isolate: the same TLS, Bonjour and `401` answers; the list with the
token (the two AVIs of `Incoming`, the ISOs left out by the allow-list);
and 100 MB ranges of an 886 MB AVI streamed with `curl --pinnedpubkey` at
**9.7–11.5 MB/s** (app in the foreground, idle; a busy screen cannot be
made from the Mac). The first runs lost 8–58 KB at the end of three ranges
in four: the relay cancelled the client's connection with a send still in
flight. Fixed in the relay (`docs/plans/ios.md`, section 19), five ranges
in five then arrived whole.

Not tried (it needs a person): the Camera handing the QR's link to the app,
the confirmation, the announce and the claim; a stream to the Mac or the TV,
«Interrompi», the upload lowered and restored; the listener closing on hide
with the keep-alive off, and staying with it on while a device plays. The
checklist is in `docs/plans/ios.md`, section 19.
