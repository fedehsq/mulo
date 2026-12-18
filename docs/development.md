# Development

How to build, run, test and release the app from source. What the app is and
how to install it is in the [README](../README.md); how to contribute, in
[CONTRIBUTING.md](../CONTRIBUTING.md).

## Build and run

The app is in `apps/mulo/`, a member of the pub workspace whose root is the
repository's: `pub get` runs at the root, the app's commands run in
`apps/mulo/`, and the paths in this section are relative to it.

### Requirements

- [fvm](https://fvm.app). The Flutter version is pinned in `.fvmrc`, and every
  command goes through it: `fvm flutter …`, `fvm dart …`, never whatever
  `flutter` happens to be on the `PATH`. The goldens, `pubspec.lock` and the
  build cache all depend on the exact SDK (see [CONTRIBUTING.md](../CONTRIBUTING.md)).
- For Android: the Android SDK, and an **arm64** device or emulator running
  Android 10 (API 29) or later. The engine exists only as a static arm64
  binary.
- For macOS: Xcode and CocoaPods (`brew install cocoapods`).
- For iOS: the same, with the iOS SDK, and an iPhone on iOS 26 or later or
  an arm64 Simulator (Apple silicon).
- Network access on the first build, to fetch the engine.

### First setup

```sh
fvm install                                                   # the version in .fvmrc
fvm flutter pub get                                           # at the root: the whole workspace
cd apps/mulo
fvm flutter gen-l10n                                          # the translated texts
fvm dart run build_runner build --delete-conflicting-outputs  # the app's .g.dart
(cd ../../packages/amule_api && fvm dart run build_runner build --delete-conflicting-outputs)
```

Generated files are committed, so the last three steps are only needed after
changing an `.arb` file or an annotated source.

### Android

From `apps/mulo`:

```sh
fvm flutter run            # debug, on a connected arm64 device
```

The first APK build downloads the engine (16 MB, the plugin's Gradle task
`fetchAmuleBinaries<Variant>`), verifies its SHA-256, patches it so that it
survives Android's app seccomp filter, and packages it as
`lib/arm64-v8a/libamuled.so` and `libamuleapi.so`. The archive stays in
`~/.gradle/caches/amule_engine/`, and later builds do not go to the network for
it. If the download fails or a hash does not match, **the build stops** —
better there than an APK that installs and then has nothing to start.

A release build (`fvm flutter build apk`, `fvm flutter build appbundle`,
`fvm flutter run --release`) **stops** at `checkReleaseSigning` if
`apps/mulo/android/key.properties` is missing, or if its `storeFile` does not
exist: it never falls back to the debug key. Debug builds, `flutter test` and
the Kotlin suite do not need it. Create the keystore once, and keep it outside
the repository — lose it, and no update can ever replace the app already
installed:

```sh
keytool -genkey -v -keystore ~/mulo-release.jks \
  -keyalg RSA -keysize 2048 -validity 10000 -alias mulo
```

Then `apps/mulo/android/key.properties`, with the passwords chosen at
`keytool`:

```properties
storePassword=<keystore password>
keyPassword=<key password>
keyAlias=mulo
storeFile=/Users/<you>/mulo-release.jks
```

A relative `storeFile` is resolved from `apps/mulo/android/app`.
`key.properties`, `*.jks` and `*.keystore` are in `apps/mulo/android/.gitignore`.

### macOS

From `apps/mulo`:

```sh
fvm flutter run -d macos           # or: fvm flutter build macos --debug
```

The build downloads the release DMG (60 MB the first time, then from
`~/Library/Caches/amule_engine/`), verifies its hash and copies `amuled`,
`amuleapi` and their dylibs into `Mulo.app/Contents/Resources` (the «Bundle
aMule engine» build phase, one line:
`cd "$FLUTTER_APPLICATION_PATH" && "$FLUTTER_ROOT/bin/dart" run amule_engine:bundle_macos`);
it stops if anything is missing.

CocoaPods is required because the media_kit plugins (the preview player) do
not support Swift Package Manager; Flutter integrates them with `pod`
(`macos/Podfile` and `Podfile.lock` are committed, `macos/Pods/` is ignored),
and warns on every build that this will become an error in a future version.

The app has **no App Sandbox** (the engine is a child process that would
inherit it) and keeps the engine's secrets in the **login keychain**. A local
build is signed ad hoc, and an ad-hoc signature changes on every rebuild, so
**after a rebuild macOS may ask once** to let the app read its keychain item:
allow it. With an Apple Development certificate, a gitignored
`macos/Runner/Configs/Signing.local.xcconfig` holding `DEVELOPMENT_TEAM = <your
team id>` and `CODE_SIGN_IDENTITY = Apple Development` keeps the signature
stable, and the question stops. The reasons for both choices, and what a
notarized release still needs, are in [CLAUDE.md](../CLAUDE.md), *Platforms*.

On quit the app stops the engine, waiting up to 15 s for `amuled` to save its
state. At start it adopts, replaces or leaves alone an engine already running,
acting only on processes it can prove are its own.

### iOS

In progress (phase 6 of [docs/plans/ios.md](plans/ios.md)): search,
downloads and the preview work in the foreground, and in the background
while something downloads if the opt-in keep-alive in Settings is on; the
finished files are copied to Files › On My iPhone › Mulo.; home sharing
serves them to a paired desktop or TV while the app is open (or held by
the keep-alive). The engine is two frameworks
built from aMule's source by `packages/amule_engine/tool/engine_ios.sh`;
until their first release exists, build them (or take them from the
`engine-ios` workflow's artifact) and install them locally, then build with
`AMULE_ENGINE_IOS_LOCAL=1`. From `apps/mulo`:

```sh
../../packages/amule_engine/tool/engine_ios.sh build <dist>   # once: wxBase, Crypto++, aMule
../../packages/amule_engine/tool/engine_ios.sh install-local <dist>
AMULE_ENGINE_IOS_LOCAL=1 fvm flutter run -d <simulator or iPhone>
```

Xcode opened from the Dock does not see a shell's variable: `launchctl setenv
AMULE_ENGINE_IOS_LOCAL 1` first. The Simulator must be arm64: the frameworks
have no x86_64 slice, and the project excludes it. CocoaPods is required, as
on macOS, for media_kit.

Nothing signs the app in the repository. For an iPhone, put your team in a
git-ignored `ios/Flutter/Signing.local.xcconfig`:

```
DEVELOPMENT_TEAM = <your team id>
```

A free Apple account works (the app asks for no capability a free team
cannot sign), with its limits: the install expires after 7 days, and a
free team has few App IDs; if it has none left for
`com.fedeveloper.mule4dummies`, the same file may set
`PRODUCT_BUNDLE_IDENTIFIER` to one of yours.

### Windows

On a Windows PC with Visual Studio's «Desktop development with C++» workload
and Git for Windows, from `apps/mulo`:

```sh
fvm flutter build windows --debug   # then build\windows\x64\runner\Debug\Mulo.exe
```

The last step of the build fetches the engine (once, 33 MB, then from a
per-user cache) and copies it into `bin\` next to `Mulo.exe`, with the `bash`
that comes with Git for Windows. At the first start Windows Defender Firewall
asks whether «aMule eDonkey/Kademlia client» may accept connections: allowing
it lets other peers connect to you. Closing the window hides it, as on macOS:
the app and the engine keep running, and the notification-area icon brings
the window back or quits («Esci»); a second `Mulo.exe` only brings up the
first one's window. On quit the app stops the engine (there is
no graceful stop on Windows, so `amuled` skips its exit save); at start it
adopts, replaces or leaves alone an engine already running, as on macOS.

### Linux

No runner folder exists yet. Creating one is
`fvm flutter create --platforms=linux .`, plus two things the command does not
do: `libsecret` (without it `flutter_secure_storage` cannot write), and a
packaging step that copies into the bundle the `bin/` printed by
`../../packages/amule_engine/tool/engine_binaries.sh fetch linux-x64` (or
`linux-arm64`). Without it the app starts and the engine does not.

### TV

`apps/tv` is the TV app, a separate APK for Fire TV and Android TV: it pairs
with a phone by QR, lists the phone's finished files and plays them, driven by
the remote. No engine, no search, no downloads. From `apps/tv`:

```sh
fvm flutter run -d <tv-ip>:5555     # after `adb connect <tv-ip>:5555`
fvm flutter build apk --debug       # one APK, armeabi-v7a and arm64-v8a
```

A release build stops at `checkReleaseSigning` without
`apps/tv/android/key.properties`, like the phone app's, and with **its own
key**: make it with the same `keytool` line (another file, another alias),
and keep it as carefully — lose it, and no update replaces the TV app already
installed. A relative `storeFile` is resolved from `apps/tv/android/app`.

### Releases

A tag `app-v<version>` (`app-v1.0.0`) runs
[`.github/workflows/release.yml`](../.github/workflows/release.yml), which
builds the six downloads and the SideStore source and attaches them to a
**draft** GitHub release, to be looked at and published by hand. The `app-` prefix keeps the app's tags
apart from the repository's other tags (`amule-ios-…`, the iOS engine's). The version in the tag must be
the one in both `apps/mulo/pubspec.yaml` and `apps/tv/pubspec.yaml`, without
the `+build`, which both must carry — it is Android's `versionCode`, and has
to grow from one release to the next — or the run stops.

Tag only a commit whose CI run is green: the release workflow builds, it does
not run the suites again.

```sh
git tag app-v1.0.0 && git push origin app-v1.0.0
```

The two Android keys come from repository secrets (Settings → Secrets and
variables → Actions), written into `key.properties` and a `.jks` only for the
job that builds:

| Secret | Value |
| --- | --- |
| `PHONE_KEYSTORE_BASE64` | the phone app's `.jks`, `base64 -i mulo-release.jks` |
| `PHONE_KEYSTORE_PASSWORD` | its `storePassword` |
| `PHONE_KEY_ALIAS` | its `keyAlias` |
| `PHONE_KEY_PASSWORD` | its `keyPassword` |
| `TV_KEYSTORE_BASE64`, `TV_KEYSTORE_PASSWORD`, `TV_KEY_ALIAS`, `TV_KEY_PASSWORD` | the same, for the TV app's own key |

The macOS DMG is made by `tool/macos_dmg.sh [version]`, which also runs on a
Mac: a release build, the engine checked in the bundle, the whole app signed
again **ad hoc** (no Developer ID, no notarization — so a local
`Signing.local.xcconfig` does not leak into it), and
`apps/mulo/build/dmg/Mulo-<version>.dmg` with the app and an `Applications`
link. The two Windows downloads ship the same folder — the release build,
without `zlib.dll`, with the licences: zipped, and as an installer built with
Inno Setup (pinned in the workflow) from
[`apps/mulo/windows/installer/mulo.iss`](../apps/mulo/windows/installer/mulo.iss).
The iPhone's download is `Mulo-<version>-ios-unsigned.ipa`, a release build
with no signature (SideStore or AltStore sign it with the person's Apple ID),
next to `sidestore-source.json`, the source SideStore and AltStore read. Its
engine is the published `amule-ios-<version>-<revision>` release that the
plugin's `Package.swift` downloads: publish that one first, from the
[`engine-ios.yml`](../.github/workflows/engine-ios.yml) draft, or the `ios`
job stops and says so.

## Testing

Everything runs on the host — no device needed. From the repository's root:

```sh
(cd apps/mulo && fvm flutter test)                # the app (behaviour, goldens, guard tests — the TV's included)
(cd apps/shared && fvm flutter test)              # what the two apps share
(cd apps/tv && fvm flutter test)                  # the TV app's screens
(cd packages/amule_api && fvm dart test)          # the engine client, pure Dart
(cd packages/amule_engine && fvm flutter test)    # the engine plugin, Dart side
(cd packages/amule_player && fvm flutter test)    # the preview player
(cd packages/amule_mcp && fvm dart test)          # the MCP server, pure Dart
(cd packages/amule_lan && fvm dart test)          # the home sharing client, pure Dart
cd apps/mulo/android && ./gradlew :amule_engine:testDebugUnitTest   # the plugin's Kotlin suite (JUnit)
```

```sh
(cd apps/mulo && fvm flutter test --exclude-tags golden)   # behaviour only, no pixels
(cd apps/mulo && fvm flutter test --update-goldens)        # after an intentional UI change — then look at the images (macOS only)
tool/format.sh [--check]                 # format the hand-written files only
tool/coverage.sh                         # coverage, generated code excluded
tool/brand_icons.sh                      # icons and logo from the vector (needs rsvg-convert)
```

`apps/mulo/android/gradlew` is not committed: Flutter writes it on the first Android
build — not on `pub get`; `fvm flutter build apk --config-only`, in `apps/mulo`, writes it
without building anything. The Kotlin suite does not need the engine binaries nor
`key.properties` — but only as `:amule_engine:testDebugUnitTest`: a bare
`./gradlew test` also runs `testReleaseUnitTest`, which goes through
`checkReleaseSigning` and stops without the key.

`apps/mulo/test/architecture_test.dart` is a set of **guard tests**: it reads the source
and fails when a rule of the architecture is broken — layer imports, one place
building the HTTP client and the router, no colours or measures outside
`lib/theme/`, every text translated in every language, `TECH-STACK.md` matching
the pubspecs, and more. `apps/mulo/test/theme/gallery_test.dart` draws every design token
and component, because a wrong colour breaks no assertion. The committed
goldens draw text as blocks; `--update-goldens` also writes real-font copies,
kept out of git, to look at. They are generated and compared on macOS only
(CI runs them in its macOS job); on Linux use `--exclude-tags golden`.

The README's screenshots are rendered by widget tests from test fixtures
(fake engine data, documentation-reserved IP addresses), not captured on a
device:
[`apps/mulo/test/screenshots/readme_screenshots_test.dart`](../apps/mulo/test/screenshots/readme_screenshots_test.dart)
(the phone and the desktop window) and
[`apps/tv/test/screenshots/readme_screenshots_test.dart`](../apps/tv/test/screenshots/readme_screenshots_test.dart)
(the TV), tagged `screenshots` and skipped by default. To regenerate them, on
a Mac, from `apps/mulo` and from `apps/tv`:
`fvm flutter test --run-skipped --tags screenshots --update-goldens`.

CI ([`.github/workflows/ci.yml`](../.github/workflows/ci.yml)) runs analysis,
formatting and every suite on each pull request, each push to `main` and each tag, builds the Android
APK and the macOS app, and starts the bundled engine in a smoke test.

## Project rules

The architecture, the conventions and the reasons behind them are written down
in [CLAUDE.md](../CLAUDE.md) — it is the project's rulebook, for human and AI
contributors alike, and the guard tests hold the code to it. How to contribute
is in [CONTRIBUTING.md](../CONTRIBUTING.md); how to report a vulnerability, in
[SECURITY.md](../SECURITY.md).

```text
apps/mulo/        the app
  lib/              bootstrap, config, models, services, providers, screens, widgets, router, theme, l10n
  test/             mirrors lib/, plus test/support/ and the guard tests (the TV's included)
  assets/           the logo
  android/, macos/, windows/  the platform runners
apps/tv/          the TV app: lib/, test/, android/
apps/shared/      what the two apps share, and the font (Plus Jakarta Sans, OFL)
packages/         amule_api, amule_engine, amule_player, amule_lan, amule_mcp
tool/             repository scripts: format, coverage, brand icons, macOS DMG, search survey anonymiser
docs/design/      the mockups and the brand references
docs/plans/       the design plans: home streaming and its protocol, the TV app, series grouping
docs/vendor/      what third-party software really does: aMule, media_kit, Android, macOS, Windows, Fire TV
```
