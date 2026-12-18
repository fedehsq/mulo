# TV app — design plan

Status: **phases 1 to 4 implemented** (`apps/mulo`, `apps/shared`, `apps/tv`; see CLAUDE.md, *What the apps share* and *The TV app*); phase 0, the device check, done on 2026-11-17 (`docs/vendor/fire_tv.md`) — `minSdk` stays 25, tried only on API 30. The TV client: item 2 of
[home_streaming.md](home_streaming.md)'s *Phases*, a separate APK for Fire TV / Android
TV that does what the desktop's «Sul telefono» does — pair with a phone by QR,
list its finished files, play them — and nothing else. A client only: no
engine, no search, no downloads. The protocol is unchanged
([home_streaming_protocol.md](home_streaming_protocol.md)); the TV is one more
client of it, like the desktop.

Already decided by the owner: the TV app lives in `apps/tv`; it has its own
name and package id; it ships `armeabi-v7a` and `arm64-v8a`; it is driven by
the remote (D-pad); pairing reuses the QR flow, the TV showing the QR as the
desktop does; discovery takes a `WifiManager.MulticastLock`; distribution is
sideload first, Amazon Appstore later.

## 1. Repository layout

### What the repository is today

The root **is** the app: `pubspec.yaml` is both the app (`name: mule`) and the
pub workspace root (`workspace:` lists the five packages and the two
examples), with the one `pubspec.lock`. The app's tree — `lib/`, `test/`,
`android/`, `macos/`, `windows/`, `assets/`, `pigeons/`, `build.yaml`,
`l10n.yaml`, `dart_test.yaml`, `.metadata` — is ~269 of the 664 tracked files, mixed with
the repository's own (`packages/`, `docs/`, `tool/`, `.github/`, `.fvmrc`,
`.vscode/`, `analysis_options.yaml`, `CLAUDE.md`, `README.md`,
`TECH-STACK.md`).

A nested app in the workspace already exists and works:
`packages/amule_engine/example` is a Flutter app (Android, macOS) with
`resolution: workspace` and the same «Bundle aMule engine» Xcode phase. So
"an app in a subfolder of this workspace" is **partly proven**: not with
CocoaPods and media_kit in a nested member, not with the Windows CMake
install from a nested folder, not with goldens, `gen-l10n` or `build_runner`,
and the example has its own `analysis_options.yaml`. The move's verification
is what proves the rest.

### Options

| | Layout | For | Against |
|---|---|---|---|
| a | Keep the root app, add `apps/tv` | No churn, nothing to re-verify | Two apps, two shapes: one is the repository, the other a folder. The root guard suite, coverage and format scripts treat "the app" as the root, and the TV as a special case forever. `apps/` holding one app reads as a mistake |
| b | Move the root app to `apps/mulo`, add `apps/tv` | Symmetric: the root is the repository (workspace, CI, docs, tools), each app is self-contained. Every per-app rule is written once and applied to `apps/*` | One large rename commit, every path that assumes "app = root" fixed, local ignored files moved by hand |
| c | b, plus a shared package for what both apps run | The pairing/playback client code exists once | A new kind of package (carries the app's identity, unlike `packages/*` today); premature until the TV is the second caller |

**Recommendation: b now, the narrow part of c when the TV is built.** The
move is mechanical and cheaper than it looks (below: most paths are
app-relative and do not change), and it is cheapest now, before a second app
adds its own references. c is the existing rule "placement follows reach"
applied to code: extract what the TV actually uses, the day it uses it — not
the screens, which the TV redraws for a remote anyway.

Folder name: `apps/mulo`. No identity rule applies to an app's folder, and
the product name is what a reader looks for. The **package** keeps `name:
mule`: renaming it would rewrite every `package:mule/` import in `lib/` and
`test/`, the guard that forbids `package:mule/` in the packages, and
`tool/coverage.sh`, for no gain. (`apps/mobile` would be wrong — the app is
also the desktop.)

### What the move touches (b)

Grepped on `feat/tv-app` (214120b). "App-relative" means the path is read
from the app's own folder (the `flutter test` working directory, Flutter's
`$FLUTTER_APPLICATION_PATH`, CMake's source dir) and **does not change**.

| Place | Today | After the move | Size |
|---|---|---|---|
| Root `pubspec.yaml` | The app + `workspace:` | Moves to `apps/mulo/pubspec.yaml`; `path: packages/x` → `path: ../../packages/x`. A new root `pubspec.yaml`: `name: mulo_workspace`, `publish_to: none`, `environment`, `workspace:` with `apps/mulo`, `apps/tv` and the packages. `pubspec.lock` stays at the root | small |
| `pubspec.lock` | root | Root (pub writes it at the workspace root). With a workspace-only root, the ~28 entries marked `direct main`/`direct dev` (the app's dependencies, which were the root's) flip to `transitive`: expect a diff of `dependency:` kinds only, and check that every version and `sha256` is unchanged | small |
| `analysis_options.yaml` | root; excludes `build/**`, `android/**`, `macos/**`, `windows/**`, `spike/**`… | Stays at the root (the packages inherit it today: none has its own). Excludes become `**/build/**`, `**/android/**`, etc. | small |
| `build.yaml`, `l10n.yaml`, `dart_test.yaml`, `.metadata` | root | Move with the app (they are the app's; `.metadata` is what `flutter create`/`flutter migrate` read) | none |
| `.fvmrc`, `.vscode/settings.json` | root | Stay. fvm finds `.fvmrc` walking up, so `fvm flutter` works inside `apps/mulo` | none |
| `test/architecture_test.dart` (3 735 lines) | cwd = root | cwd = `apps/mulo`. App paths (`lib/…`, `android/app/src/main/AndroidManifest.xml`, `macos/Runner/Info.plist`, `macos/Runner.xcodeproj/project.pbxproj`, `windows/runner/Runner.rc`, `windows/CMakeLists.txt`, the entitlements, `MainMenu.xib`, `assets`, `pubspec.yaml`) unchanged. **Every root-relative path in the guard** gets a `../../` prefix — among them the five `_xRoot` constants (`packages/amule_*`, lines 3446–3465), `packages/amule_api/test` (~2032, 2042), `amule_release.properties`, the plugin's `build.gradle.kts` and `engine_binaries.sh` (2985–2988), ~3071, `pubspec.lock` (1080), `.fvmrc` and `.vscode/settings.json` (3053–3058), `TECH-STACK.md` (3367). Best as one `_repoRoot` constant, then a grep for any literal starting with `packages/`, `docs/`, `tool/` or a dotfile that does not use it | a few dozen lines |
| `test/screenshots/readme_screenshots_test.dart:242` | `'../../docs/images/$name.png'` | `'../../../../docs/images/…'` | 1 line |
| `tool/format.sh` | `find lib test tool packages/…` from the root, `! -path 'lib/l10n/generated/*'` | `apps/mulo/lib apps/mulo/test …` (and later `apps/tv/…`), and the exclusion prefixed too (`apps/*/lib/l10n/generated/*`), or generated code gets reformatted | small |
| `tool/coverage.sh` | runs `flutter test` at the root; maps `lib/` and `package:mule/` → `lib/` | runs it in `apps/mulo`; the root-relative prefix `apps/mulo/` added to the app's paths in the Python half (`lib/`, `test`, `package:mule/` → `apps/mulo/lib/`) | ~15 lines |
| `tool/brand_icons.sh` | `res=android/app/src/main/res`, `macos/Runner/Assets.xcassets/…`, `windows/runner/resources/app_icon.ico`, `assets/images/mulo_logo.png` | Prefix `apps/mulo/`. Stays in the root `tool/`: the TV's banner and icon come from the same vectors in `tool/brand/` | small |
| `.github/workflows/ci.yml` | `flutter test` at the root; `working-directory: android`; `build/app/outputs/flutter-apk/app-debug.apk`; `APP: build/macos/…/Mulo.app`; `path: test/**/failures/` | `working-directory: apps/mulo` on `flutter test`, `flutter build`, `gradlew` (`apps/mulo/android`); the apk, app bundle and failures paths prefixed. `pub get` and `analyze` stay at the root. The cache keys hash `packages/amule_engine/amule_release.properties` — unchanged | ~10 lines |
| Xcode «Bundle aMule engine» phase | `cd "$FLUTTER_APPLICATION_PATH" && … dart run amule_engine:bundle_macos` | Unchanged: Flutter sets the variable to the app's folder, and `bundle_macos.dart` finds the plugin through the package config, which `dart run` finds walking up to the workspace root (as for `packages/amule_engine/example`) | none |
| CMake install block (`windows/CMakeLists.txt:113–132`) | `WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/.."` | Unchanged (relative to `windows/`). The plugin README block the guard compares stays equal | none |
| Gradle | `cd android && ./gradlew :amule_engine:testDebugUnitTest` | `cd apps/mulo/android && …`. The plugin's own paths (its `amule_release.properties`, the `amule_lan` fixtures as a test resource dir) are relative to the plugin, unchanged | docs only |
| `packages/amule_engine/README.md:227` (+ the sentence at :231) | `cd ../../android && ./gradlew …`, "the `../../android` path exists only in the source monorepo" | `../../apps/mulo/android` in both | 2 lines |
| `.gitignore` (root) | `/build/`, `/coverage/`, `/android/app/debug`, `/android/app/profile`, `/android/app/release`, `android/app/src/main/jniLibs/`, `test/**/goldens/macos/`, `/bin/`, `/libs/` | Re-anchored to `apps/mulo/…`. Entries with a slash in the middle (`test/**/goldens/macos/`, `android/app/src/main/jniLibs/`) are anchored to the root by git even without a leading `/`, so they **must** change, like `/build/` and `/coverage/`. `android/.gitignore` and `macos/.gitignore` move with their folders | small |
| Ignored local files (`git mv` does not move them) | `macos/Runner/Configs/Signing.local.xcconfig` (present), `android/key.properties` (absent today), a keystore under `android/` if any, `android/local.properties`, `android/gradlew*`, `test/theme/goldens/macos/` | Move the signing files by hand (a relative `storeFile` resolves from `android/app`, so a keystore inside `android/` moves with it); let Flutter regenerate the rest; `flutter clean` (stale absolute paths in `build/`, `Flutter/ephemeral`, Pods) | by hand |
| Root leftovers | `build/`, `coverage/`, `mule.iml` (ignored, stay on disk after the move) | Delete them. A stale `build/macos/…/Mulo.app` left at the root would keep being launched by anything that points at it (next row) | by hand |
| The owner's MCP registrations | `~/.claude.json`, `~/.claude-cursor/.claude.json` pass `--launch-app <repo>/build/macos/Build/Products/Debug/Mulo.app` | The **owner** updates them to `<repo>/apps/mulo/build/…` (we do not edit their config). Without that and with the root `build/` still there, the MCP server silently launches a stale app | owner |
| `CLAUDE.md` | ~108 backticked app paths, the tree diagram, the commands in *Testing* | Tree redrawn with `apps/`; the commands get `cd apps/mulo`; the in-text `lib/…` paths can stay app-relative if one sentence says so | medium (prose) |
| `README.md` | `docs/images/*.png` (root-relative, unchanged), build/run commands, `cd android && ./gradlew …`, `build\windows\x64\runner\Debug\Mulo.exe` | Commands get `cd apps/mulo` | small |
| `TECH-STACK.md` | "declared in `pubspec.yaml`" | `apps/mulo/pubspec.yaml` (+ `apps/tv/pubspec.yaml`); the guard reads both | small |
| `packages/amule_mcp/README.md` | `--launch-app /Applications/Mulo.app`, `…\Mulo.exe` | Installed paths: unchanged | none |
| Windows test PC (memory) | repo path, `flutter build windows` at the root, the MCP `--launch-app` path to `Mulo.exe` | `cd apps\mulo` first; sync with `rsync --delete` so the old root tree goes; update `--launch-app`. Windows Defender Firewall rules are per executable path: the prompts for `Mulo.exe` and `amuled.exe` come back once | ops |
| `spike/`, `docs/`, `skills-lock.json` | root | Stay | none |

Not affected: the keychain keys and the Windows secrets file (named from
`Runner.rc`'s `CompanyName`/`ProductName`, not from a path), the engine
caches (`~/.gradle/caches/amule_engine/`, `~/Library/Caches/amule_engine/`),
the media_kit carrier guard (it reads the runner folders present, app-relative).

**Estimate:** one `git mv` of ~269 files, a few dozen hand-edited lines in the
guard and ~60–80 elsewhere outside `CLAUDE.md`/`README.md`; **about one day**,
counting a draft PR to prove CI, fresh Pods, a cold Gradle build, the Windows
rebuild on the PC, the coverage comparison, the CLAUDE.md prose and its
review. **Risk:** mostly loud — a wrong path makes a guard, a script or a CI
step fail, *except* a guard that scans a list and reads zero files; those
already assert non-empty (CLAUDE.md, *Guard tests*). The silent risks are
`.gitignore` re-anchoring (check `git status` after a build and after
`--update-goldens` shows nothing new) and stale artefacts at the old root
(the MCP `--launch-app` row).

### Migration order (every commit green)

Gated on phase 0: if tonight shows Vega OS or a decoder that cannot play the
common files, the TV app has no reason to exist yet, and neither has the move.

0. **Land or park the in-flight branches first**: `feat/series-grouping` and
   `feat/amule-api-options` (worktrees under `.claude/worktrees/`). Rebasing
   them over a 269-file rename is avoidable work; merge them, or park them and
   accept the rebase knowingly (open question 8).
1. **Move** (one commit): `git mv lib test android macos windows assets
   pigeons build.yaml l10n.yaml dart_test.yaml .metadata pubspec.yaml
   apps/mulo/`; write the new root `pubspec.yaml`; fix every row of the table;
   `pub get` (lock diff: kinds only). Verify: `fvm flutter analyze` (root),
   `tool/format.sh --check`, `fvm flutter test` in `apps/mulo` (goldens
   included, on the Mac), one `fvm flutter test --update-goldens` on the Mac
   followed by `git status` (catches the platform goldens' ignore rule), the
   five package suites, `tool/coverage.sh` (same numbers as before), the
   Kotlin suite from `apps/mulo/android`, `fvm flutter build apk --debug` and
   `fvm flutter build macos --debug` (fresh Pods, engine in the bundle),
   `flutter build windows --debug` on the PC, `git status` clean after all of
   it, and CI green on a draft PR. Then delete the root `build/`,
   `coverage/`, `mule.iml`, and the owner updates the MCP registrations.
   `git log --follow` and blame keep history across the rename.
2. **Docs** (same commit or the next): CLAUDE.md tree and commands, README,
   TECH-STACK.
3. Only then `apps/tv`.

## 2. The TV app

### What it reuses, what it adds

| Piece | Source | On the TV |
|---|---|---|
| Protocol, pinned client, pairing listener, discovery, loopback proxy | `packages/amule_lan` | As is. `PinnedHttpClientFactory`, `PairingListenerService`, `PhoneDiscoveryService`, `LanStreamProxy` are pure Dart and platform-neutral |
| Player | `packages/amule_player` | As is, plus D-pad seek (below) |
| Paired phones, pairing session, phone playback | `apps/mulo/lib/services/paired_phones_service.dart` (197 lines), `phone_pairing_session.dart` (121), `phone_playback_controller.dart` (188), `lib/repositories/paired_phone_repository.dart` (104), `lib/models/paired_phones.dart`, `phone_playback_state.dart` | Same logic. Extract to a shared package when the TV first imports them (option c, narrow) |
| Design tokens, font | `lib/theme/app_tokens.dart`, `assets/fonts/` | Same colours and font; **own metrics** for 10-foot UI |
| Screens | `lib/screens/home/phones_tab.dart`, `phone_pairing/`, `phone_files/`, `phone_play/` | Redrawn for a remote: different layout, focus, sizes. Not shared |
| Texts | `lib/l10n/` (384 messages) | Own `.arb`, ~30–40 messages: the TV says "press OK", not "tap"; the guard "every key has a reader" stays per app |
| Engine | `packages/amule_engine`, `packages/amule_api` | **Not a dependency** (guarded): the plugin would merge the foreground service, its permissions and the engine's `jniLibs` fetch into the APK |

The phone-client services import `amule_api` only for `silentLogger`; the
shared package should take a `Logger` with its own silent default rather
than pull in the engine client.

**The shared package (c, narrow).** Contents: the three services, the
repository (with `pairedPhonesKey`), the two models, `AppTokens` and the font
assets. Not the screens, not the metrics, not the texts, not the router. It
carries the app's identity (its brand, its storage key), so it is not like
`packages/*` today: either it lives in `packages/` with an explicit exemption
from the identity guards and `publish_to: none`, GPL-3.0, or in a third folder
for app-private code. Name and place are a small decision to take at that
step; nothing before it depends on them. A font declared by a package is used
as `fontFamily: 'PlusJakartaSans', package: '<pkg>'`, so the font guard learns
to read the package's pubspec.

### Screens and navigation (D-pad)

| Route | Screen | Focus |
|---|---|---|
| `/` | Paired phones: one large card per phone, «Abbina un telefono» card last; empty state = the pairing card alone | First card |
| `/pair` | The QR, big (a phone scans it from the sofa), the 120 s countdown, the outcome | «Annulla» |
| `/phones/:pin` | The phone's files, a vertical list (or grid) of large rows | First file |
| `/phones/:pin/files/:fileId/play` | Full-screen player, controls shown on any key, hidden after a few seconds | Play/pause |

- Flutter already moves focus with the arrows (`DirectionalFocusIntent`), and
  Flutter 3.50 already binds the remote's centre key
  (`LogicalKeyboardKey.select`) and `gameButtonA` to `ActivateIntent` on
  Android (`widgets/app.dart`, ~1271). Only the media keys
  (`mediaPlayPause`, `mediaFastForward`, `mediaRewind`) need a `Shortcuts`
  map, in the player. Verify on the device which keys arrive (test plan,
  step 4).
- Back is the system back: go_router pops; on `/` it leaves the app.
- Every focusable widget draws a visible focus state (a token colour ring of a
  metrics width): the default Material focus highlight is too faint at 3 m.
- `PreviewRangeBar` is tap-only today (`GestureDetector`,
  `packages/amule_player/lib/src/widgets/preview_range_bar.dart:73`). The
  TV needs left/right to seek ±10 s (a `reloadAt`, kept on disk by
  `snap_to_available`). Put it **in the player package** — a `Focus` with key
  handling on the bar — so desktop keyboard users get it too, rather than a
  TV-only layer over the gateway.
- 10-foot layout: Android TV is 960×540 dp at 1080p; keep a 5% overscan safe
  margin (48 dp sides, 27 dp top/bottom), type ~1.5× the phone's. All of it
  as new metrics in the TV's `lib/theme/`, held by the same "no number in the
  UI" guard.
- Playback keeps the screen on: media_kit's `Video` holds a wakelock by
  default (`wakelock_plus`, a dependency of `media_kit_video`). Verify the Fire
  TV screensaver does not start mid-film.

### Manifest and build

- `<uses-feature android:name="android.software.leanback" android:required="false"/>`
  and `android.hardware.touchscreen` `required="false"`; `android:banner`
  (320×180, from `tool/brand/` through `brand_icons.sh`); the launcher
  activity with `MAIN` + `LEANBACK_LAUNCHER` (and `LAUNCHER`, harmless, for
  Fire TV's app library — verify both show the icon).
- `abiFilters` `armeabi-v7a`, `arm64-v8a`. `media_kit_libs_android_video`
  1.3.8 ships both: its `android/build.gradle` downloads
  `default-armeabi-v7a.jar` and `default-arm64-v8a.jar` (libmpv v1.1.7, MD5
  checked) — confirmed in the pub cache. Flutter builds `android-arm` and
  `android-arm64`. The phone app's `android/gradle.properties` sets
  `disable-abi-filtering=true`, because Flutter's Gradle plugin otherwise
  resets `abiFilters`; the TV needs it too, or `x86_64` gets packaged. With it,
  `--split-per-abi` is incompatible again, so the choice is the phone app's:
  **a universal APK with `abiFilters` and the property** (recommended for
  sideload: one file to hand over, ~2× the native libs), or per-ABI splits
  without `abiFilters` (open question 9).
- `minSdk`: the phone's 29 is the engine's reason (CLAUDE.md, *Platforms*) and
  does not apply. `flutter_secure_storage` 11 needs 24; Fire OS 6 is API 25,
  Fire OS 7 API 28, Fire OS 8 API 30. Set it from the oldest device the owner
  wants (open question 4).
- Permissions: `INTERNET`, `CHANGE_WIFI_MULTICAST_STATE` (the lock). Nothing
  else. `allowBackup="false"` and `dataExtractionRules` excluding every
  domain, as the phone app (the first for Android 11 and older, the second
  from 12, where `allowBackup="false"` no longer stops a device-to-device
  transfer): a restored keychain ciphertext without its Keystore key is
  unreadable.
- Package id distinct from `com.fedeveloper.mule4dummies` (open question 3).
  Signing: its own `apps/tv/android/key.properties`, failing without it like
  the phone's.
- Media_kit versions pinned exactly in `apps/tv/pubspec.yaml`, same versions
  as the phone app (one lock): the carrier guard covers `apps/tv` once it reads
  `apps/*`.

### Native pieces

- **MulticastLock.** `multicast_dns` joins the group, but most Android Wi-Fi
  drivers drop multicast unless a `WifiManager.MulticastLock` is held. A TV is
  mains-powered, so the simplest correct thing is **no channel at all**:
  `MainActivity` acquires the lock in `onStart` and releases it in `onStop`.
  Discovery runs only while the app is in the foreground anyway. Zero channels
  satisfies "one place opens each channel" trivially, and there is no decision
  to test. On Ethernet (Fire TV Cube, adapters) the lock is irrelevant and
  harmless.
- **Device name.** The pairing link carries the client's name, shown in the
  phone's paired list. The desktop uses `Platform.localHostname`
  (`lib/bootstrap.dart:146`), which on Android is `localhost`. Either a fixed
  name from the TV's texts ("TV") or the device's own name
  (`Settings.Global.DEVICE_NAME`, needs a channel — then a pigeon `tv_shell`
  bridge, named under *Native bridges*). Open question 6.

### Other checks

- **Keychain.** `flutter_secure_storage` 11 on Android encrypts with AES-GCM
  under a key wrapped by an RSA key in `AndroidKeyStore`, stored in
  `SharedPreferences` (`lib/options/android_options.dart`: no longer
  `EncryptedSharedPreferences`). Fine on a TV; the token is worth a password
  to the phone's files, same reasoning as the desktop. No
  `usesDataProtectionKeychain` concern (macOS only).
- **Pairing listener on the TV.** `PairingListenerService` binds the private
  addresses of the TV's interfaces for 120 s. Android has no inbound firewall;
  Fire OS is not known to add one — verify tonight (step 5). The phone refuses
  a link outside its Wi-Fi prefix (`decidePairingOffer`), so a TV on Ethernet
  pairs only if it is on the same subnet as the phone's Wi-Fi, which a home
  router normally gives. At target SDK 37 the TV would need
  `ACCESS_LOCAL_NETWORK` too (the phone's §4.3 note applies).
- **Decoding.** media_kit sets `hwdec` to `auto-safe` on Android
  (`media_kit_video-2.0.1/…/android_video_controller/real.dart:146`, `no` on
  an emulator) with `vo=gpu`, so mpv uses MediaCodec in copy-back mode. 1080p
  H.264/HEVC should be easy; 4K HEVC 10-bit with copy-back on a Fire TV Stick
  SoC is the real unknown, and so is the Flutter texture path at 4K. Test
  tonight. `mpvOptionsFor` does not touch `hwdec`.
- **Bandwidth** is the phone's Wi-Fi (home_streaming.md, *Bandwidth*): a 4K
  remux will not stream from the A15 whatever the TV does.

### Identity, l10n, theme

- Name: «Mulo. TV» is the obvious choice (open question 2). The product-name
  guard today says the name appears alone and equals `Env.appName`; the TV
  app gets its own `Env.appName` and the same guard, parametrised per app.
- Texts: Italian and English, `appLocales` Italian first, the same guards.
- Theme: the same tokens and font; TV metrics. Its own `app_theme.dart` built
  from them, every `textTheme` slot defined, its own golden gallery (Mac only).

### What CLAUDE.md and the guards will need

- The tree with `apps/mulo`, `apps/tv` (and the shared package when it
  exists).
- The guards run per app: the app-level rules (layers, UI imports, colours and
  measures, routes, l10n, product name, `noAutomaticRetry`, DI stubs, one
  router, one HTTP client…) iterate over `apps/*` instead of assuming the
  root. One guard file, in `apps/mulo/test/`, reading `../tv` as it reads
  `../../packages/*` — or a copy per app; one file is less drift. The cost of
  the single file is a coupling: the TV's rules run (and fail) in the phone
  app's suite, and the TV's own `flutter test` does not run them. A root
  pure-Dart guard member, reading every app and package, would remove that;
  left as an open item, not for the first TV commit.
- TV-only guards: `apps/tv/pubspec.yaml` does not list `amule_engine` or
  `amule_api`; its manifest declares `leanback` and `touchscreen` not
  required, `LEANBACK_LAUNCHER`, a banner; `abiFilters` exactly the two ABIs;
  no `Dio` in the TV (it talks to phones only through the pinned factory);
  no deep-link `<data>` (the TV never receives a pairing link — it shows one).
- *Stack*: the TV's dependencies in TECH-STACK (no new library is expected).
- *Platforms*: a Fire TV / Android TV section; a `docs/vendor/fire_tv.md` with
  what tonight's tests show.
- CI: an `android-tv-build` job building the debug APK for both ABIs and
  asserting `lib/armeabi-v7a/libmpv.so` and `lib/arm64-v8a/libmpv.so` are in
  it, and no `libamuled.so`.

## 3. Test plan for tonight (owner's Fire TV)

Goal: answer the unknowns before any TV code. Mac and Fire TV on the same
network; the phone with sharing on, for step 6.

**1. Enable ADB.** Fire TV: *Settings → My Fire TV → About*, click the device
name 7 times → *Developer options* appears; turn on *ADB debugging* (*Apps
from Unknown Sources* is not needed for `adb install`/`flutter run`, only for
installing an APK from a file on the TV). The IP is in *About → Network*.

```sh
adb connect <tv-ip>:5555          # accept the prompt on the TV
adb devices
```

**2. Device facts** (record them in the vendor page):

```sh
adb shell getprop ro.product.model            # e.g. AFTKA, AFTKM…
adb shell getprop ro.product.manufacturer
adb shell getprop ro.build.version.release    # Android version
adb shell getprop ro.build.version.sdk        # API level → minSdk
adb shell getprop ro.build.version.name       # "Fire OS 7.x" / "Fire OS 8.x"
adb shell getprop ro.product.cpu.abilist      # armeabi-v7a only = 32-bit userspace
adb shell getprop ro.product.cpu.abilist64    # empty on a 32-bit userspace
adb shell wm size; adb shell wm density       # expect 1920x1080, 320
adb shell pm list features | grep -E 'leanback|touchscreen'
adb shell cat /proc/meminfo | head -3
adb shell "cat /vendor/etc/media_codecs*.xml /system/etc/media_codecs*.xml 2>/dev/null" \
  | grep -oE 'name="[^"]*(avc|hevc|vp9|av1|ac3|eac3|dts)[^"]*"' | sort -u
```

If the model turns out to run **Vega OS** (Amazon's non-Android OS on some
2025 sticks), there is no `adb shell getprop` with Android values and no APK
at all — stop there; the plan needs a different client.

**3. Player spike (media_kit on this ABI, hardware decoding).** Use the
player example, which has no platform folders; add Android to it locally and
throw it away afterwards (nothing to commit):

```sh
cd packages/amule_player/example
fvm flutter create --platforms=android --org dev.example .
rm -f test/widget_test.dart        # flutter create adds one that does not compile here
```

**Add the network permission** — blocking: `flutter create` puts `INTERNET`
only in the debug and profile manifests, so a `--release` build cannot open a
socket and mpv fails as if the file were bad. In
`android/app/src/main/AndroidManifest.xml`, before `<application`:

```xml
<uses-permission android:name="android.permission.INTERNET"/>
```

Serve the files with a server that honours `Range` — `python3 -m
http.server` ignores it, and AVI (its index at the end), MP4 with `moov` at
the end, and every seek would fail for that reason alone:

```sh
# on the Mac, in a folder with sample files (either one):
npx http-server -p 8080
ruby -run -e httpd . -p 8080
curl -sI -H 'Range: bytes=0-1' http://<mac-ip>:8080/<file>.mkv | head -1   # expect 206

fvm flutter run -d <tv-ip>:5555 --release \
  --dart-define=PREVIEW_URL=http://<mac-ip>:8080/<file>.mkv
```

`--release` because debug mode is JIT and slow on a stick. Flutter picks the
device's ABI. The player whitelists `http,tcp`, so a LAN `http://` URL works;
mpv does its own networking, so Android's cleartext policy does not apply.

Record the **rendering backend** first, so a black or slow screen is not
misread as a decoder failure:

```sh
adb logcat | grep -i impeller      # "Using the Impeller rendering backend (…)" or nothing (Skia/GLES)
```

If the video area is black or the UI crawls, run again with
`--no-enable-impeller` and note which one works.

Files to try, in order: 1080p H.264 MKV, 1080p HEVC MKV with AC3 audio, an
AVI, an MP4 with `moov` at the end, 4K HEVC 10-bit, an MP3; seek in each. For
each, watch for stutter and dropped A/V sync, and in a second terminal:

```sh
adb logcat | grep -iE 'mediacodec|ccodec|acodec|omx\.|c2\.'   # a hardware codec allocated?
adb shell top -m 5 -d 2                                        # CPU of the app: >100% = software decoding
```

Afterwards list what `flutter create` added (it writes a `.gitignore` and
`.metadata` too) and delete it, putting the example back as it was:

```sh
git clean -nd packages/amule_player/example     # review, then -fd
git status packages/amule_player/example
```

**4. Remote keys.** With the spike running, `adb shell getevent -l` (or watch
`adb logcat | grep -i keyevent`) while pressing centre, back, play/pause,
fast-forward, rewind, menu: these are the keys the `Shortcuts` map must bind.
Also note whether the screensaver starts during a 10-minute playback (the
wakelock).

**5. Inbound connections to the TV** (the pairing listener):

```sh
adb shell "toybox nc -l -p 47999"            # on the TV, if toybox has nc
echo hello | nc <tv-ip> 47999                # on the Mac: "hello" appears on the TV side
```

If `nc` is missing on Fire OS, step 6's spike covers it.

**6. Multicast reception (optional, ~30 min).** A throwaway app in the
gitignored `spike/tv_lan/` (`fvm flutter create --platforms=android spike/tv_lan`,
then `flutter pub add multicast_dns`): at start it browses `_amule-lan._tcp`
for 10 s with `MDnsClient` and `print`s each PTR/SRV/A record, and binds an
`HttpServer` on `InternetAddress.anyIPv4:47999` answering "ok". Run it twice:
without a lock, then with `MainActivity` taking it:

```kotlin
private var lock: WifiManager.MulticastLock? = null
override fun onStart() { super.onStart()
  lock = (applicationContext.getSystemService(WIFI_SERVICE) as WifiManager)
    .createMulticastLock("lan").apply { setReferenceCounted(false); acquire() } }
override fun onStop() { lock?.release(); super.onStop() }
```

(plus `<uses-permission android:name="android.permission.CHANGE_WIFI_MULTICAST_STATE"/>`,
and `INTERNET` in the **main** manifest if it runs in `--release`, as in
step 3).
Expected: the phone's record seen only with the lock (on Wi-Fi), and `curl
http://<tv-ip>:47999` from the Mac answering. The phone must be sharing on a
known network for its record to exist (`dns-sd -B _amule-lan._tcp` on the Mac
confirms it is there).

What *not* to use tonight: the Mulo. app itself. Its `abiFilters` is arm64
only and `minSdk` 29 (Fire OS 7 is API 28: `INSTALL_FAILED_OLDER_SDK`), it
starts the engine, and on Android it does not show «Sul telefono» (the
gateway serves there).

## 4. Phases

| # | Work | Done when |
|---|---|---|
| 0 | Tonight's tests; `docs/vendor/fire_tv.md` with the results | ABI, API level, decoding per format, keys, multicast and inbound known |
| 1 | Repository move to `apps/mulo` (section 1) — **only if phase 0 is positive** (an Android-based Fire OS that decodes the common files); after the two open branches are merged or parked | Every suite, analyze, format, coverage, the Android, macOS and Windows builds green, CI green on a draft PR; `git status` clean after building and after `--update-goldens` |
| 2 | Player: D-pad seek and focus on `PreviewRangeBar`/`PreviewPlayerView` | Desktop keyboard can seek; package tests |
| 3 | Shared package: the phone-client services, repository, models, tokens and font, moved out of `apps/mulo`; the app imports it | Suites and goldens unchanged |
| 4 | `apps/tv` skeleton: manifest, ABIs, `MainActivity` with the lock, `bootstrap.dart` (logger, pinned factory, repository, discovery, paired phones, pairing and playback factories, router — no `Dio`), theme and l10n, the four screens, guards per app | Pairs with the phone, lists, plays, on the owner's Fire TV |
| 5 | Polish: banner/icon from `tool/brand/` (the banner done: `mulo_tv_banner.svg`, mark and name on the tile's gradient), device name, goldens, CI job, CLAUDE.md/README/TECH-STACK | `/project-review` by the owner |
| 6 | Release: signed APK for sideload; Amazon Appstore listing later. For the Appstore: Amazon's device targeting reads the manifest (`<uses-feature android:name="amazon.hardware.fire_tv" …/>`, `android.hardware.touchscreen` `required="false"`); check whether a sideloaded app shows the banner or the icon in Fire TV's app row | Installs from a file on a clean Fire TV |

Phases 2 and 3 are independent of each other and of the TV's manifest work;
phase 1 goes first because everything after it adds paths.

## 5. Open questions for the owner

1. **The move**: `apps/mulo` for today's app (recommended), or keep it at the
   root (option a)?
2. **TV app name** on the launcher: «Mulo. TV»?
3. **Package id**: e.g. `com.fedeveloper.mulo.tv`, or
   `com.fedeveloper.mule4dummies.tv`? Never changed after the first install.
4. **Oldest device supported** — Fire OS 7 (API 28) and later, or Fire OS 6
   (API 25)? Sets `minSdk`; tonight's device is the floor at least.
5. **Android TV / Google TV too**, or Fire TV only for now? Google Play for TV
   adds requirements (banner, `leanback` required, review); sideload does not.
6. **Name the TV shows on the phone's paired list**: a fixed "TV", or the
   device's own name (one native channel more)?
7. **Signing key**: the same upload key as the phone app, or a separate one?
8. **The move and the open branches**: merge `feat/series-grouping` and
   `feat/amule-api-options` before the move, or park them and rebase them
   over it?
9. **APK shape**: one universal APK (both ABIs, `abiFilters` +
   `disable-abi-filtering`, recommended for sideload), or one APK per ABI?
10. **Licence and versioning** of the TV app: GPL-3.0 like the phone app? Its
    own version line, or released in step with the phone app?
