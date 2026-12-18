# TECH-STACK.md

What each library does, and **why that one**.

The rules on how to use them are in [CLAUDE.md](CLAUDE.md); this file only
says what they are for, for whoever arrives on the project and finds twenty
names in `apps/mulo/pubspec.yaml`.

This list is **hooked to the manifest**: a guard test in
`apps/mulo/test/architecture_test.dart` checks that the packages named here and the ones
declared in `apps/mulo/pubspec.yaml` — and in `packages/amule_api/pubspec.yaml` and
`packages/amule_engine/pubspec.yaml`, the engine client and plugin, in
`packages/amule_player/pubspec.yaml`, the preview player, in
`packages/amule_mcp/pubspec.yaml`, the MCP server, and in
`packages/amule_lan/pubspec.yaml`, the home sharing client, and in
`apps/tv/pubspec.yaml` and `apps/shared/pubspec.yaml`, the TV app and what the
two apps share — are the same. A
dependency added without a line here fails the suite — which is the only way a
document like this does not turn into archaeology within a month.

---

## State, injection, reactivity

### `hooks_riverpod` · `riverpod_annotation` · `riverpod_generator`
The container for state and dependencies. It exposes the services built by the
bootstrap, holds the state the UI observes, handles loading/data/error and the
lifecycle of the cache. `riverpod_generator` writes the providers from the
annotations: you declare a function, you get a typed provider.

**Why not `provider` or `bloc`**: Riverpod is the only one of the three that
lets a dependency be replaced from outside (`ProviderScope(overrides:)`)
without a `BuildContext`, and that is what makes a notifier testable with a
`ProviderContainer` instead of a widget tree.

### `flutter_hooks`
Local state of a widget without writing a `StatefulWidget`: a controller, an
animation, a flag that lives as long as the screen. It is the answer to the
rule «a one-shot action does not need a notifier».

---

## Network

### `dio`
The HTTP client. It is here for the **interceptors**: authentication,
rewriting, logging. Built only once per process, in `bootstrap.dart` (and, in
the MCP server, its own composition root) — a second `Dio` built on the spot
would skip the chain, and the request would fail in a way nobody can explain.

### `retrofit` · `retrofit_generator` · `json_annotation` · `json_serializable`
The client on top of `dio`, and the serialization of the DTOs. The interface
with the endpoint annotations
(`packages/amule_api/lib/src/api/amule_api_client.dart`) and the DTOs
(`packages/amule_api/lib/src/api/amule_dtos.dart`) **are written by hand**:
`amuleapi` publishes no OpenAPI spec to generate them from, so the de-facto
spec is that file, kept in step with the upstream documentation (see
`docs/vendor/amule.md`). Generated, and untouchable, is only the `.g.dart` that
comes out of it.

Why retrofit even without a spec: the calls stay one-line declarations —
method, path, parameters — and the code that executes them, where a wrong
query name would go unnoticed, is written by the generator.

All four are declared by `packages/amule_api`, not by the app: the client and
its DTOs live there, and the app reaches the engine only through that package.

---

## Home sharing

The phone serves its finished files to paired devices on the home network;
the client side is `packages/amule_lan`, pure Dart, and the phone's server is
Kotlin in the engine plugin (CLAUDE.md, *Home sharing*; the protocol is
`docs/plans/home_streaming_protocol.md`).

### `crypto`
SHA-256 and HMAC-SHA256 for `amule_lan`: the certificate fingerprint a phone
is pinned by, the hash of a token, the MAC of a pairing announce and the proof
of a claim. Written by the Dart team, pure Dart, and already in the lock
through the toolchain. **Why not `dart:io`'s TLS alone**: the pin is a hash of
the certificate the phone presents, computed by us in `badCertificateCallback`,
and `dart:io` has no hash function of its own.

### `multicast_dns`
How a client finds its phone again after the phone's address changed: a
DNS-SD browse of `_amule-lan._tcp`, keeping only IPv4 A records, each address
then tried with the pinned client. Pure Dart, from the Flutter team, so the
package stays a `dart test` suite. Never part of pairing: an mDNS answer is
anyone's to give, and only the pinned certificate says it is the phone.

### `qr`
The pairing QR the desktop and the TV show: the encoding only, drawn by each
app's own painter (`apps/mulo/lib/screens/phone_pairing/widgets/pairing_qr.dart`,
`apps/tv/lib/screens/pairing/widgets/pairing_qr.dart`) with the theme's
tokens. **Why not `qr_flutter`**: it still depends on `qr` 3, and a widget of
its own would bring colours and sizes from outside the design system.

**Outside the pubspec, Kotlin, tests only: `org.json:json`** (a
`testImplementation` of the engine plugin, pinned in its `build.gradle.kts`).
The JUnit suite reads the shared protocol fixtures with `org.json`, which the
plugin already uses from the framework; on the JVM the framework's copy is a
stub that throws. **Why not `kotlinx.serialization`**: a new runtime
dependency and a compiler plugin on a reusable plugin, for test input. It is
not a `###` heading because those are the pubspec's packages, and the guard
compares them.

---

## AI agents

### `dart_mcp`
The Model Context Protocol, server side, for `packages/amule_mcp`: the
JSON-RPC over stdio, the tool list with its schemas and annotations, the
argument validation against those schemas. Written by the Dart team, pure
Dart, so the server compiles to one executable with no Flutter.

**Why not writing the protocol by hand**: the framing, the initialisation
handshake and the protocol versions are what goes wrong first, and none of it
is ours to decide.

### `args`
The command line of the MCP server (`--api-url`, `--keychain-account`,
`--launch-app`…), with its `--help`. Already in the lock through the
toolchain; declared because the server imports it.

---

## Persistence

The project **has no local database**, and not by oversight: the state —
searches, downloads, shared files, preferences — lives in `amuled`, which keeps
it on disk on its own. A local copy would be a second truth to reconcile with
the first on every event of the stream.

### `flutter_secure_storage`
The system keychain, for two things. The desktop engine's per-install
secrets: the `amuleapi` password and `amuled`'s `ECPassword`, generated at
first start, reached only by `EngineSecretRepository`
(`packages/amule_engine/lib/src/repositories/engine_secret_repository.dart`),
in the engine plugin, which declares it. And the phones a desktop or a TV is
paired with — each one's certificate pin and its token, which is worth a
password to that phone's files — reached only by `PairedPhoneRepository`
(`apps/shared/lib/repositories/paired_phone_repository.dart`), in
`mulo_shared`, which declares it too because it imports it. On Android the engine does not need it: the
secret is generated and kept by the plugin's Kotlin side
(`AmuleSecretStore.kt`), which is also what starts the daemon.

The keys are never renamed: renaming the engine's means new secrets, and an
already-configured daemon that refuses the login; renaming the phones' means
an empty list, and every phone paired again with a QR.

---

## Navigation

### `go_router`
The routes, declarative, with the parameters in the path. It supports deep
links, which is in the end the reason for the rule «never pass objects through
`extra`»: an object passed on the side makes the route unusable from a link and
crashes the app after the process has been killed.

The `GoRouter` is built only once, by `bootstrap.dart`, like the HTTP client:
that is where a service receives the callback with which it signals a route
change, and a router born inside a provider cannot be reached from there.

---

## Texts and presentation

### `material_ui`
Material's widgets, theme, icons and translations. Until Flutter 3.50 they were
`package:flutter/material.dart`; 3.50 deprecates that library in favour of this
package, whose 1.x releases are the same code moved out of the framework. It is
declared by the app and by the preview player, the two that draw Material
widgets. The app's localization delegates come from here too
(`GlobalMaterialLocalizations.delegates`, in `appLocalizationsDelegates`): the
ones of `flutter_localizations` are not read by these widgets.

### `flutter_localizations` · `intl`
The translated texts, via `gen-l10n` from the `.arb` files. `intl` is what
knows that in Italian the decimal separator is a comma and the month is written
differently: formatting by hand locks a single language into the code.

`intl: any` on purpose — the version is pinned by the Flutter SDK through
`flutter_localizations`, and a constraint written in the pubspec would
contradict it at the first minor release.

---

## Media

### `media_kit` · `media_kit_video` · `media_kit_libs_video` · `media_kit_libs_android_video` · `media_kit_libs_ios_video` · `media_kit_libs_macos_video` · `media_kit_libs_windows_video`
The «Anteprima» (preview) player: a preview of an audio/video file while it
downloads, to check it is the right file. `media_kit` drives libmpv (with
FFmpeg inside), `media_kit_video` draws its frames in a Flutter `Texture` (on
the TV the player hands mpv an Android `SurfaceView` of its own instead), and
`media_kit_libs_video` ships the prebuilt native libraries (an arm64 `.so` set
on Android, xcframeworks on iOS and macOS, DLLs on Windows). Used by `packages/amule_player` only,
behind its `PreviewPlayerGateway`; a guard keeps `package:media_kit` out of
everything but the one gateway file that implements it.

Why libmpv and not `video_player`: the file arrives in pieces, and the player
has to read it over HTTP from a server that answers `416` for a missing start
and holds a read open across a gap. mpv tolerates both and lets us reload at a
time instead of seeking (a held read blocks every seek); the platform players
(ExoPlayer, AVPlayer) give no control over either. The app pins exact
versions, as direct dependencies in its `apps/mulo/pubspec.yaml` (and the TV
app in `apps/tv/pubspec.yaml`, Android's carrier only), while the package
allows compatible ranges (`^`), as a package other apps depend on must: FFmpeg
decodes untrusted media in-process, so what we ship is pinned and an upgrade is
a decision, not a `pub upgrade` side effect. `media_kit_libs_video` itself
takes the per-platform carriers of libmpv and FFmpeg
(`media_kit_libs_android_video`, `media_kit_libs_ios_video`,
`media_kit_libs_macos_video`, `media_kit_libs_windows_video`) under a caret,
so the app pins those too: they are the code that actually decodes. What it
all does when tried is in `docs/vendor/media_kit.md`. Licences: media_kit is MIT; libmpv and FFmpeg are
LGPL, dynamically linked (see `packages/amule_player/NOTICE`).

### `androidx.media3:media3-exoplayer`
The TV's player: Android's Media3 (ExoPlayer), in `packages/amule_player_media3`,
a Kotlin plugin behind a `PreviewPlayerGateway` of its own, which hands a file
it refuses to the mpv gateway above. On the TCL Google TV only a **tunneled**
video reaches the hardware video plane, and with it the TV's own frame-rate
handling: a 24p film plays at 60 Hz as the TV's own player shows it, where mpv
on a `SurfaceView` stays wherever the panel was (`docs/plans/tv_video_plane.md`,
sections 10 and 11). The TV only: the phone streams files still downloading,
whose held reads and `416`s Media3 does not tolerate, and its APK carries no
Media3 (guarded).

Why our own plugin and not `video_player`: `video_player` runs on the same
Media3, but exposes neither tunneling nor what the fallback decides on — which
tracks Media3 extracted and can decode, whether the file can seek, the error's
code family. One module only, `media3-exoplayer` (it brings `-common`,
`-container`, `-database`, `-datasource`, `-decoder`, `-extractor` and Guava),
never the HLS, DASH, SmoothStreaming, RTSP, UI, session, FFmpeg or extra
data-source modules: the player opens one progressive file over HTTP (guarded).
The plugin declares a plain version, as a reusable plugin must; the TV pins the
exact one with `strictly` on every `androidx.media3` module of its release
classpath (`apps/tv/android/app/build.gradle.kts`, guarded): Media3's extractors
parse files from strangers in our process, so an upgrade is a decision, read
with its release notes. 1.11.1, the stable release when it was built
(2026-12-06); the measurements of section 10 were on 1.9.2. Licence: Apache-2.0,
Guava too (`apps/shared/assets/licenses/media3/`).

---

## Diagnostics

### `logger`
The log, **one line per event and only in debug**. Built in one place only and
injected; whoever does not receive it does not log. The filter is not a matter
of style: request bodies pass through it, and in release they would end up in
`logcat`. The MCP server builds its own, in `bin/`, only with `--verbose` and
only on stderr: its stdout is the protocol.

---

## Development and verification

### `build_runner`
The engine that runs the annotation-driven generators: Riverpod, retrofit,
json. Not every generator in the project goes through it — see `build.yaml`
for the order and the exclusions.

The generator chain resolves `analyzer` 13.x today (13.3.0 in the lock), and
nothing outside our own constraints holds it there: it can move to `analyzer`
14. Not done yet — it is a step of its own, followed by a full regeneration
and the whole suite.

### `pigeon`
Generates the bridges between Dart and native code, typed on both sides: the
engine plugin's to the Kotlin foreground service and to the Swift engine
runner on iOS, from the schema in
`packages/amule_engine/pigeons/`, the app's to the desktop runners (the
finished-file notification and the folder picker on macOS, the folder picker
on Windows), from the schema in `pigeons/`, and the player's to its Android
surface (the references mpv draws on, the frame-rate vote), from
`packages/amule_player/pigeons/`. A hand-written
channel would have names and types kept equal by the memory of whoever writes
it. Development only: the output is committed. Each side that owns a bridge
declares it.

### `meta`
The annotations the pigeon output imports (`engine_bridge.g.dart`,
`desktop_shell.g.dart`, `player_surface.g.dart`). Declared by the engine plugin
and the player because a package declares what it imports (inside the
workspace an undeclared import still compiles, outside it does not), and by
the app for its own bridge; its version is the one the Flutter SDK pins.

### `flutter_test`
The suite's framework, and the engine of the widget tests.

### `test`
The suites of `packages/amule_api`, `packages/amule_mcp` and
`packages/amule_lan`, which are pure Dart: `fvm dart test` runs it
with no Flutter binding. `test: any` on purpose — inside the workspace its
version is fixed by `flutter_test`, through `test_api`.

### `fake_async`
Time that is moved instead of waited for. It is for everything driven by a
timer: a test that really waits is a slow and flaky test.

### `alchemist`
The goldens: the reference images of the components. It is the only way to
**look at** a theme — a wrong token breaks no assertion, it can only be seen.
Configured in `test/flutter_test_config.dart` with alchemist's two sets: the
«CI» goldens, text drawn as blocks, committed and checked by CI; and the
«platform» goldens, real fonts, machine-dependent, kept out of git and
checked only on the Mac that wrote them — those are the ones to look at.

alchemist 0.14 still builds its frame with `package:flutter/material.dart`, so
its `theme` would be the old library's, which our widgets do not read: the
gallery wraps each scene in `AppTheme.light` and a `Material` of `material_ui`
itself (`_goldenTest`).

### `flutter_lints`
The base of the analysis rules. What the project adds, and what it tried and
discarded, is written in `analysis_options.yaml`.

### `yaml`
Read by the guard test, to compare `pubspec.yaml` with what the theme and this
document declare.

**Outside the pubspec, on the host: `rsvg-convert`** (librsvg, on the Mac
`brew install librsvg`). It rasterises the vector mark in `tool/brand/` into the
Android icons, the macOS `AppIcon` and the header logo, from
`tool/brand_icons.sh`. Only whoever
regenerates the icons needs it: the output is committed. It is not a `###`
heading because here those are the pubspec's packages, and the guard compares
them.

**Why not `flutter_launcher_icons`**: it reads only PNGs, so it would need
intermediate source PNGs, and it applies an inset of its own to the adaptive
foreground that would have to be set to zero. Writing the mipmaps straight from
the vector keeps the sizes in one place.

**Outside the pubspec, on the host: CMake and Ninja** (on the Mac `brew
install cmake ninja`), with Xcode. They build the iOS engine from aMule's
source (`packages/amule_engine/tool/engine_ios.sh`): aMule's build is CMake,
and its iOS configuration is generated for Ninja, whose `-t commands` gives
the link line the script turns into the two frameworks. Into that build go
three libraries that are no Dart package and that the other platforms get
inside aMule's own archives: **wxWidgets 3.3.4** (wxBase and wxNet, built as
static libraries for iOS), **Crypto++ 8.9.0** and the **Boost 1.92** headers
(Asio and Beast), each pinned by SHA-256 in
`packages/amule_engine/amule_release.properties`. They are aMule's own
dependencies at the versions phase 0 ran on the iPhone, not choices of ours.
Only whoever rebuilds the engine needs CMake and Ninja — the macOS job of
`.github/workflows/engine-ios.yml` and a developer trying a patch: the app
takes the published frameworks, which the plugin's Swift package declares
as SwiftPM binary targets (downloaded and checked by SwiftPM: no CocoaPods
for the plugin, whose `prepare_command` would not run for a pod taken by
path). Its decisions are tested with **Swift Testing** (`import Testing`,
which ships with Xcode's Swift toolchain), run by `swift test` on the Mac.

**Outside the pubspec, on the release runner: Inno Setup 6.7.1**, which
compiles `apps/mulo/windows/installer/mulo.iss` into the Windows installer.
Only the release workflow needs it (`.github/workflows/release.yml`, the
`windows` job): it installs it through Chocolatey at that exact version and
checks the version on `ISCC.exe` itself, because the copy on GitHub's Windows
image moves with the image. Why that one: it builds a per-user installer
(`PrivilegesRequired=lowest`, no administrator and no UAC prompt) from one
plain-text script kept in the repository, with an uninstaller and the Apps
list entry included, and it needs no signing certificate to install — an MSIX
does, and the release is not signed yet.
