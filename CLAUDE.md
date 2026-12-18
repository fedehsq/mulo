# CLAUDE.md

## Project-Specific Guidelines

### Scope

These rules are mandatory for every generated or modified file.
Keep the project clean, consistent, scalable and production-ready.

---

### Working Method

Every agent that changes code invokes the `karpathy-guidelines` skill before
it starts, and follows it. There is no size threshold: "this one is trivial"
is exactly the judgement that skips the skill on the change that needed it.
The only code the main session writes itself is a one-line edit or a rename,
and for those the rules of this document — every changed line traces to the
request — are what applies.

After a batch of changes — before a push, a merge, a release — the **person**
runs `/project-review`. It checks that this document, the README and
`TECH-STACK.md` still describe the code, that rules and guards still pair up,
and then reviews the code as it stands — committed and pushed or not. An
agent never starts it on its own: it costs minutes and a six-figure token
count. At the end of a long piece of work, suggesting it in one line is
enough.

Every changed line must trace to the request. In particular:

- **Never run a formatter over a whole tree.** Format only the files you
  actually edited. A blanket `dart format lib` rewrites generated output and
  buries the real change in hundreds of reflowed lines.
- Do not "improve" adjacent code, comments or formatting.
- Clean up orphans *your* change created; only mention pre-existing dead code.
- Do not write a method for a caller that does not exist yet.

This project started from a skeleton that shipped a few pieces with no caller,
to show the shape the first feature should take. That exception has expired:
the features arrived, and the rule above now applies without one. The `.arb`
messages are held to it by a guard (every key has a reader in `lib/`).

#### The main session coordinates

In the conversation with the person you are the coordinator: keep the context
light and delegate the hands-on work.

- Give every change beyond a one-line edit or a rename to one or more
  implementer agents, in parallel when the parts are independent. They may
  delegate further when it helps.
- Every brief says to load `karpathy-guidelines` first, names this `CLAUDE.md`,
  and states the scope: what to touch and what to leave alone.
- When they finish, launch a separate reviewer agent, which checks the result by
  reading the code rather than starting from the conclusions of whoever wrote
  it — including that the change is surgical and adds nothing that was not
  asked. This is not `/project-review`, which stays the person's call.
- Report only the outcome: what changed, what was verified, what is still open.
- Do yourself only questions, targeted reads, one-line edits and renames.

---

### Language

Identifiers, types and public APIs in English — **local variables, private
widgets and test helpers included**. That last clause is the one that gets lost:
the rule is read as being about the public surface, the inside of a method is
felt to be private, and a project ends up with a few hundred Italian names in
the places nobody reviews. Comments, doc comments, commit messages, Dart test
descriptions, assertion `reason:` strings, and the messages written for the log
(log lines, exception and assert messages, the DI stubs' error) are in English
too — everything a developer reads, because the repository and its packages are
public and read by people who do not speak Italian. (Until 2026-11-27 they were
in Italian; the history before that date still is.) A Kotlin test name is a
function name, an identifier, so it is in English as well. Every document
(`*.md`) is written in English. What a **person using the app** reads is not
under this rule: it lives in the `.arb` files and the native resources, in
Italian and English (see *Localization*).

A comment explains *why*, not *what*. When a rule is not obvious — a guard that
looks redundant, an ordering that matters, a workaround for a device-specific
bug — the reason goes in the comment, with the date or the symptom if it helps
the next reader reproduce it.

---

### Stack

Fixed for this project; do not introduce alternatives unless explicitly
requested. What each package does, and why that one, is in
[TECH-STACK.md](TECH-STACK.md) — kept honest by a guard test that compares it
against `pubspec.yaml`.

- State and DI: `hooks_riverpod`, `riverpod_annotation`, `riverpod_generator`
- UI utilities: `flutter_hooks`
- Material: `material_ui` — Flutter 3.50 deprecates `package:flutter/material.dart`
  in its favour; the app and the preview player import it, and the app's
  localization delegates are its `GlobalMaterialLocalizations.delegates`
- Networking: `dio` + `retrofit`, over an interface and DTOs written by hand —
  `amuleapi` publishes no OpenAPI spec to generate them from. They live in the
  engine package, `packages/amule_api` — see *Architecture*
- Routing: `go_router`
- Generation: `build_runner`
- Texts: `flutter_localizations` + `intl`, through `gen-l10n` — see *Localization*
- Testing: `flutter_test`, `fake_async`, `alchemist` (goldens), with fakes
  written by hand (no mocking library);
  `test` for the engine package, the MCP server and the home sharing client,
  which are pure Dart; `org.json:json` for the plugin's JUnit suite only
  (`testImplementation`: on the JVM the framework's `org.json` is a stub), to
  read the shared protocol fixtures
- AI agents: `dart_mcp` (the protocol, stdio) and `args` (the command line),
  declared by the MCP server, `packages/amule_mcp` — see *The MCP server*
- Persistence: no local database — see *Persistence*. `flutter_secure_storage`
  for the desktop engine's per-install secrets, through `EngineSecretRepository`
  — declared by the engine plugin, `packages/amule_engine` — and for the
  phones a desktop or a TV is paired with, through `PairedPhoneRepository` —
  declared by `mulo_shared` too, which imports it there
- Home sharing: `packages/amule_lan` (pure Dart, MIT) — the protocol models,
  the pinned client, QR pairing, discovery and the mpv proxy — on `crypto`
  (SHA-256, HMAC) and `multicast_dns` (finding a phone after an IP change).
  The phone's server is Kotlin in the engine plugin on Android, and on the
  iPhone a Dart server in `amule_lan`'s `src/server/` behind a Swift TLS
  front; the protocol is
  `docs/plans/home_streaming_protocol.md`. The QR is encoded with `qr` and
  drawn by the app. See *Home sharing*
- Logging: `logger`, built in one place and injected — see *Logging*
- Icons: one set only, prescribed by the design system — see *Theme*
- Native bridges: `pigeon`, declared by the engine plugin, the two players and
  the app. Four so far. The engine bridge to the foreground service (on iOS, to
  the engine runner) — schema
  `packages/amule_engine/pigeons/engine_bridge.dart`, output
  `packages/amule_engine/lib/src/bridges/engine_bridge.g.dart`,
  `packages/amule_engine/android/src/main/kotlin/amule/engine/EngineBridge.g.kt`
  and `packages/amule_engine/ios/amule_engine/Sources/amule_engine/EngineBridge.g.swift`
  (guarded: the schema's outputs are the ones named here),
  gateway `packages/amule_engine/lib/src/services/engine_gateway.dart`; for
  home sharing it carries `EngineHostApi.getLanSharing`, `getLanClients`,
  `setLanSharing`, `revokeLanClient`, `cancelPairing`, `beginPairing`
  (async, a `NativePairingOutcome`), `openCamera` (the system camera for
  the pairing QR, a `NativeCameraResult`: `noApp` without a camera app or an
  activity), `getLanPlaybacks` and `stopLanPlayback` (who is playing, and
  «Interrompi»), and `EngineEvents.onLanSharingChanged`,
  `onLanClientsChanged` and `onLanPlaybacksChanged`, with `NativeLanShareConfig` inside the config;
  for the iPhone's TLS front `EngineHostApi.hasLanFront`, `prepareLanFront`
  (async, the `NativeLanFrontInfo`: fingerprint, folders, device name),
  `getLanFrontFacts`, `openLanFront` (async, a `NativeLanFrontOpen`),
  `closeLanFront` and `setLanStreaming`, and
  `EngineEvents.onLanFrontFactsChanged` (Kotlin answers that it has no
  front). The
  desktop shell bridge to the macOS and Windows runners (the finished-file
  notification, `notifyDownloadFinished`, macOS only, and the folder picker,
  `chooseFolder`) — schema `pigeons/desktop_shell.dart`, output
  `lib/bridges/desktop_shell.g.dart`, `macos/Runner/DesktopShell.g.swift` and
  `windows/runner/desktop_shell.g.h`/`.g.cpp`, gateway
  `lib/services/desktop_shell_gateway.dart`. The player's bridge to its
  Android surface (`PlayerSurfaceHostApi.releaseSurface`, `releaseView`,
  `voteFrameRate`, `setKeepScreenOn`; `PlayerSurfaceEvents.onSurfaceChanged` and
  `onSurfaceDestroyed`, `onSurfaceUnavailable`, on a channel suffixed with the platform view's id) —
  schema `packages/amule_player/pigeons/player_surface.dart`, output
  `packages/amule_player/lib/src/bridges/player_surface.g.dart` and
  `packages/amule_player/android/src/main/kotlin/amule/player/PlayerSurfaceBridge.g.kt`,
  its one Dart caller the gateway,
  `packages/amule_player/lib/src/gateway/media_kit_preview_gateway.dart`
  (see *The preview*). The TV's Media3 player's bridge to its Kotlin player
  (`Media3PlayerHostApi.create`, `open`, `seekTo`, `setPlaying`, `stop`,
  `release`; `Media3PlayerEvents.onTracks`, `onState`, `onSurfaceReady`,
  `onVideoSize`, `onError`, on a channel suffixed with the player's id, every call and
  event but the size tagged with a request) — schema
  `packages/amule_player_media3/pigeons/media3_player.dart`, output
  `packages/amule_player_media3/lib/src/bridges/media3_player.g.dart` and
  `packages/amule_player_media3/android/src/main/kotlin/amule/player/media3/Media3PlayerBridge.g.kt`,
  its one Dart caller the gateway,
  `packages/amule_player_media3/lib/src/gateway/media3_preview_gateway.dart`
  (see *The preview*). Name each new one here, the same way.
- The engine: `amuled` + `amuleapi`, static binaries the plugin does **not**
  ship (a host app takes it from git): fetched at build time from the aMule release, verified
  by SHA-256 and kept in a per-user cache. Version and hashes have one source,
  `packages/amule_engine/amule_release.properties` (guarded). The
  Kotlin side reads the version from it as `BuildConfig.AMULE_VERSION`,
  generated by the plugin's `build.gradle.kts`; the desktop daemon's
  `amuleVersion` is a Dart constant, compared with the file by a guard. On Android the
  plugin's Gradle task `fetchAmuleBinaries<Variant>` downloads, seccomp-patches
  and hands them to AGP as generated `jniLibs`; on the desktop
  `packages/amule_engine/tool/engine_binaries.sh` fetches them (`fetch
  <platform>`) and copies them into the macOS bundle (`bundle-macos`, which a
  host app's Xcode phase reaches through `dart run amule_engine:bundle_macos`,
  `packages/amule_engine/bin/bundle_macos.dart`) or next to the Windows
  executable (`bundle-windows`, from a CMake install step through `dart run
  amule_engine:bundle_windows`, `bin/bundle_windows.dart`, with Git for
  Windows' `bash`). **iOS is the exception**: aMule publishes no iOS
  artefact, and iOS lets no app start a process, so the engine is **built
  from source** by this repository — `packages/amule_engine/tool/engine_ios.sh`
  takes aMule's source release at the same `version`, applies the patch set in
  `tool/ios_patches/` (in order; free of the app's identity like the rest of
  `tool/`), and links it with wxBase 3.3.4, Crypto++ 8.9.0 and the Boost 1.92
  headers into two dynamic frameworks, `AmuleDaemon` (`amuled_main`,
  `amuled_save_now`) and `AmuleApi` (`amuleapi_main`), each exporting only its
  entry points, for the device and the arm64 Simulator at iOS 26, packaged as
  `AmuleDaemon.xcframework.zip` and `AmuleApi.xcframework.zip`. Every source
  archive is pinned by SHA-256 in the same properties file (`ios-src.*`), and
  so are the two zips (`ios-daemon.sha256`, `ios-api.sha256`), which are
  also the checksums of the plugin's SwiftPM binary targets in
  `ios/amule_engine/Package.swift`, its download URL this repository's
  release of the properties' `version` and `ios.revision` (both guarded);
  the script carries no hash of its own (guarded), and the plugin's `ios/`
  no binary (guarded, through git: `LocalEngine/` is ignored).
  `.github/workflows/engine-ios.yml` publishes them with their source archive
  as the draft release `amule-ios-<version>-<revision>` (`ios.revision`), and
  only if they equal the pinned hashes; until that release exists, a
  developer builds them, `engine_ios.sh install-local` puts them in the
  Swift package's `LocalEngine/`, and `AMULE_ENGINE_IOS_LOCAL=1` in the
  build's environment makes `Package.swift` take them from there. What they
  *actually* do is in `docs/vendor/amule.md` (on iOS, `docs/vendor/ios.md`). A vendor SDK gets a page in `docs/vendor/`: what
  it does when tried, as opposed to what its docs claim.
- Brand icons: `rsvg-convert` (librsvg, `brew install librsvg`), a host tool
  run by `tool/brand_icons.sh` — see *Theme*, the launcher icon. The Windows
  `.ico` is packed by `python3` in the same script (Xcode's command-line
  tools bring it): no `.ico` writer ships with macOS.
- Windows installer: Inno Setup 6.7.1, on the release runner only — the
  `windows` job of `.github/workflows/release.yml` installs that exact version
  through Chocolatey and checks it on `ISCC.exe`, then compiles
  `apps/mulo/windows/installer/mulo.iss` over the zip's own folder. Why that
  one is in [TECH-STACK.md](TECH-STACK.md); what the script may do, and its
  guard, under *Platforms*, Windows.
- Media (the «Anteprima» player): `media_kit`, `media_kit_video`,
  `media_kit_libs_video` — libmpv with FFmpeg inside — used by
  `packages/amule_player` only and imported only by its gateway (guarded). The
  package allows compatible ranges (`^`), as one other apps depend on must; the
  app **pins the exact versions** — the per-platform `media_kit_libs_android_video`,
  `media_kit_libs_ios_video` and `media_kit_libs_macos_video` included, which `media_kit_libs_video` takes
  under a caret and which carry libmpv and FFmpeg themselves — as direct
  dependencies in the app's `pubspec.yaml` (guarded: exact, and inside the
  package's ranges where the package declares one; the carriers are read from
  `pubspec.lock` for every platform with a runner folder, so a new platform's
  carrier is held the day its folder appears), so what we ship moves only
  by a decision — see *The preview*. What they do when tried is in
  `docs/vendor/media_kit.md`.
- Media on the TV: `androidx.media3:media3-exoplayer` (Media3's ExoPlayer),
  first for every file «Mulo. TV» plays, mpv (above) for a file it refuses —
  in `packages/amule_player_media3`, which only `apps/tv` depends on
  (guarded). That module alone, declared by the package's Gradle file with a
  plain version; the TV **pins the exact version** with `strictly` on every
  `androidx.media3` module of its release classpath
  (`apps/tv/android/app/build.gradle.kts`, guarded: equal to the package's).
  See *The preview*, *On the TV, Media3 first*.

---

### Architecture

```text
UI
  ↓
Notifier / AsyncNotifier
  ↓
Service
  ↓
Repository
  ↓
Generated client / Native bridge / Storage
```

Dependencies are built once in `lib/bootstrap.dart` and injected downward.
Riverpod exposes them; it does not own them. The engine's half of that
composition is the plugin's: `bootstrap()` builds the `Dio`, calls
`AmuleEngine.start(config:, httpClient:, logger:)`, and keeps for itself the
lifecycle listener, the router and the Riverpod overrides.

```text
pubspec.yaml      # the pub workspace's root: its members and nothing else, with the one pubspec.lock beside it
apps/
  mulo/           # the app, GPL-3.0 (the root LICENSE); this document's app paths (lib/…, test/…, android/…) are relative to it
    lib/
      bootstrap.dart  # composition root: builds the services, exposes the overrides
      main.dart       # entry point: runs bootstrap, then the app inside its ProviderScope
      config/         # environment constants (the API origin from `--dart-define`), engine_config.dart (the app's AmuleEngineConfig), third_party_licenses.dart (what the licence page adds)
      models/         # presentation models over the engine's
      repositories/   # empty: the paired phones' moved to apps/shared, the engine's live in the packages
      services/       # business logic and workflows: the logger, PreviewController, the desktop shell gateway, episode_names (the episode parser), search_grouping (search results grouped into series), season_downloads (which files «download the season» starts), lan_share_host (the iPhone's sharing server, `amule_lan`'s, shown through the gateway)
      bridges/        # pigeon output for the macOS and Windows runners — never edited by hand
      providers/      # one DI-stub file per injected object, amule_providers.dart for the notifiers
      l10n/           # the .arb texts, and the generated/ class over them
      screens/        # screen entry points, one folder per screen; a screen's tabs as *_tab.dart beside it
      widgets/        # UI a second screen actually uses, grouped by feature (player/: the player's theme, for the preview and a phone's file)
      router/         # routes, route constants, typed arguments and the values a screen returns
      utils/          # empty (declared by a guard): pure helpers, the day there is one
      theme/          # tokens and the ThemeData built from them — see Theme
    test/             # mirrors lib/, plus test/support/ for shared helpers
      support/harness.dart  # the widget harness: engineOverrides(...), the app's providers over the fakes
      screenshots/    # the README's docs/images/, tagged `screenshots` and skipped by default
      bootstrap_test.dart   # the lifecycle wiring bootstrap() installs
    pigeons/          # generator input: the schema of the desktop shell bridge
    android/          # the first platform's runner — see below
    ios/              # the iPhone's runner — see Platforms, iOS
    macos/            # the macOS runner — see Platforms
    windows/          # the Windows runner — see Platforms
    assets/           # images/ (the header logo, written by tool/brand_icons.sh)
  shared/         # mulo_shared: what the two apps run in common, GPL-3.0, publish_to none — see What the apps share
    lib/
      config/storage_keys.dart  # pairedPhonesKey, the keychain key of the paired phones
      models/         # paired_phones.dart, phone_playback_state.dart
      repositories/   # paired_phone_repository.dart, the paired phones in the keychain
      services/       # PairedPhonesService, PhonePairingSession, PhonePlaybackController, silent_logger
      theme/          # app_tokens.dart, the colours of both apps
      testing.dart    # the phone fakes (testing/phones.dart) — for tests only, both apps' included
    assets/fonts/     # the theme's font and its licence, declared by this pubspec
    assets/licenses/  # the licence texts every artifact ships, declared by this pubspec — see What the apps share
    test/             # mirrors lib/
  tv/             # mulo_tv, «Mulo. TV» for Fire TV and Android TV, GPL-3.0 — see The TV app
    lib/              # the app's layers, as in apps/mulo: bootstrap, config, l10n, models (TvPlayback), providers, router, screens, services (the logger, PhonePlaybacks), theme (its own metrics), widgets
    test/             # the screens, with a real router (support/harness.dart: tvOverrides, pumpTv); screenshots/, the README's TV images, tagged `screenshots` and skipped by default
    android/          # its only platform: MainActivity with the MulticastLock, the leanback manifest, two ABIs
packages/
  amule_api/      # the engine client, pure Dart, MIT — see below
    lib/
      amule_api.dart  # the public API: models.dart, plus repository, auth interceptor, services, AmuleEndpoints
      models.dart     # the domain models and the exceptions only: what the UI may import
      testing.dart    # fake transport, fake repository, fixtures — for tests only, the app's included
      src/
        amule_endpoints.dart  # the engine's ports and loopback: outside the layers, read by all of them
        observable_value.dart # the pure-Dart listenable the services expose: outside the layers too
        api/          # the retrofit interface and the DTOs, hand-written; only their .g.dart is generated
        mappers/      # DTO ↔ domain mappings, one <model>_mapper.dart per domain model
        models/       # the engine's domain models, release_names (the release-noise tokens humanizedTitleOf and the app's episode parser share; exported by amule_api.dart)
        exceptions/   # AmuleException and its subtypes
        repositories/ # AmuleRepository and the transport-error translation
        services/     # EngineSyncService, SearchService, ServerPriorityService, the auth interceptor, silent_logger, suspicious_search_results (the anti-fake filter), download_activity (what finished, what is downloading)
        testing/      # what testing.dart exports
    test/             # mirrors lib/src/, plus test/support/ and fixtures/ (downloads_in_progress.json, read by the iOS keep-alive's Swift suite too)
    example/main.dart # a command-line client against a running amuleapi
  amule_engine/   # the engine plugin, Flutter + Kotlin + Swift, GPL-3.0 — see below
    lib/
      amule_engine.dart  # the public API: models.dart, AmuleEngine, AmuleEngineConfig, AmuleExportConfig, EngineGateway
      models.dart     # engine lifecycle, file export, save folder, preview state: what the UI may import
      testing.dart    # FakeEngineGateway, FakePreviewSession — for tests only, the app's included
      src/
        amule_engine.dart  # AmuleEngine.start: the engine's composition, and the one question about the platform
        bridges/      # pigeon output — never edited by hand
        config/       # AmuleEngineConfig
        models/       # the gateway's models
        repositories/ # EngineSecretRepository (the desktop secrets), PreviewFileRepository
        services/     # the engine gateways, the desktop daemon and its exports, the lifecycle wiring, the preview, the iPhone's TLS front and the LanServeHost the app builds behind it
        testing/      # what testing.dart exports
    test/             # mirrors lib/src/
    pigeons/          # generator input: the schema of the native bridge
    android/          # the Kotlin side: foreground service, runner, port mapping, exports; its manifest, resources, assets, and the build task that fetches the engine
    ios/amule_engine/ # the Swift side, a Swift package: the engine's threads, its files, secrets, Wi-Fi only, NAT-PMP/PCP, the background keep-alive, home sharing's TLS front (Sources/amule_engine/; the resolver's servers in Sources/AmuleLanResolver/), the decisions (Sources/AmuleEngineCore/, tested by `swift test` in Tests/), the engine as two binary targets
    tool/             # engine_binaries.sh: the desktop binaries, fetched into a per-user cache and bundled; engine_ios.sh and ios_patches/: the iOS frameworks, built from aMule's source
    bin/              # bundle_macos.dart, bundle_windows.dart: `dart run amule_engine:bundle_<platform>`, the host app's Xcode phase / CMake install step
    example/          # a Flutter app (Android, iOS, macOS) that starts the engine and shows its state
    amule_release.properties  # the aMule version and the SHA-256 of each artefact (the iOS ones and their sources included): read by Gradle and the scripts
  amule_player/   # the preview player, Flutter (a plugin for Android only), MIT — see The preview
    lib/
      amule_player.dart  # the public API: the gateway, the view, the range bar, style and labels
      testing.dart    # FakePreviewPlayerGateway — for tests only, the app's included
      src/
        gateway/      # the player's non-UI layer: PreviewPlayerGateway, the media_kit one, the mpv options, the playback reducer, SeekCoalescer (keyboard steps into one reload), surface_output (the surface output's decisions)
        bridges/      # pigeon output — never edited by hand
        models/       # PreviewFormat, PreviewPlayback, PreviewRange
        widgets/      # PreviewPlayerView, PreviewRangeBar, snap_to_available (a seek kept on disk), style and labels
        testing/      # what testing.dart exports
    test/
    pigeons/          # generator input: the schema of the surface bridge
    android/          # the Kotlin side (package amule.player): the SurfaceView platform view, the frame-rate vote, the surface references; its JUnit suite
    example/          # the preview widget on a local HTTP URL; no platform folders
  amule_player_media3/  # the TV's player: Media3 first, mpv as the fallback; Flutter (a plugin for Android only), MIT — see The preview
    lib/
      amule_player_media3.dart  # the public API: Media3PreviewGateway, and nothing else
      testing.dart    # FakeMedia3Bridge and the bridge's types — for tests only
      src/
        gateway/      # Media3PreviewGateway (its pigeon bridge inside), media3_bridge (the seam the fake replaces), media3_decisions (pure: the fallback decision, the state signals, the video box)
        bridges/      # pigeon output — never edited by hand
        testing/      # what testing.dart exports
    test/             # mirrors lib/src/
    pigeons/          # generator input: the schema of the Media3 bridge
    android/          # the Kotlin side (package amule.player.media3): the plugin and its player table, one holder per ExoPlayer, the SurfaceView platform view, the pure decisions (retries, keep-screen-on); its JUnit suite, run through the TV's Gradle project
    example/          # Media3 (or mpv, PREVIEW_PLAYER=mpv) on a local HTTP URL; no platform folders
  amule_mcp/      # the MCP server over stdio, pure Dart, MIT — see The MCP server
    bin/amule_mcp.dart  # the executable: arguments, the stderr logger (--verbose only), stdin/stdout
    lib/
      amule_mcp.dart  # the public API: runAmuleMcp, AmuleMcpConfig, parseAmuleMcpArguments
      src/
        amule_mcp.dart  # runAmuleMcp: the server's composition root, its one Dio, and its one question about the platform
        config/       # AmuleMcpConfig: the command line and AMULE_API_PASSWORD, checked
        repositories/ # the engine password: from the environment, read from the macOS keychain with `security`, or decrypted from the Windows secrets file
        powershell.dart # the absolute powershell.exe, its arguments, single-quoted literals: what every PowerShell script the server runs is built with
        services/     # readiness (/health, opening the app), EngineToolService (one workflow per tool), waitForSearch
        server/       # AmuleMcpServer: the tools, their schemas, domain → JSON, exception type → error code
    test/             # mirrors lib/src/, plus support/ (a fake amuleapi, an in-memory MCP client) and the e2e test
    example/README.md # how to install it and register it with an MCP client
  amule_lan/      # home sharing, the client side and the shared rules, pure Dart, MIT — see Home sharing
    lib/
      amule_lan.dart  # the public API: models.dart, LanProtocol, the services, the pinned client factory, the proxy
      models.dart     # the models and the exceptions only: what the UI may import
      testing.dart    # the protocol fixtures' loader — for tests only
      src/
        lan_protocol.dart     # LanProtocol: version, port, DNS-SD type — outside the layers, like AmuleEndpoints
        observable_value.dart # the pure-Dart listenable, as in amule_api
        pairing_crypto.dart   # fingerprint, MAC, proof, token hash: read by services and transport, so outside the layers
        models/       # pairing, offers, phones, their files
        exceptions/   # LanException and its subtypes, one per protocol error
        services/     # the link grammar, the offer decision, PairingOfferService, PairingListenerService, PhoneDiscoveryService
        transport/    # the pinned HttpClient factory, the phone's API client and its JSON, the mDNS browser, the loopback proxy for mpv
        server/       # the phone's side served from Dart (the iPhone): the protocol's decisions, the loopback server behind the TLS front, LanShareService
        testing/      # what testing.dart exports
    test/             # mirrors lib/src/, plus support/ (certificates, TLS) and fixtures/protocol/, the contract with the Kotlin side and the Dart server
    tool/             # gen_protocol_fixtures.py: writes the fixtures, with the hashes worked out independently of both sides
    example/main.dart # a command-line client for a paired phone: its files, one served on the loopback
tool/             # repo scripts (coverage, format, the brand icons, the TV's included; macos_dmg.sh, the release DMG; anonymise_search_survey.py, the series survey turned into a test fixture)
docs/             # design/ (local copy of the mockups and the brand), plans/ (the design plans: home streaming and its protocol, the TV app, series grouping), vendor/ (what SDKs really do), images/ (the README's screenshots), development.md (build, run, test and release from source)
.github/workflows/  # ci.yml (pull requests, main, tags), release.yml (an app-v<version> tag) and engine-ios.yml (the iOS engine, an amule-ios-<version>-<revision> tag) — see CI
```

#### What the apps share

`apps/shared` (`mulo_shared`) holds what the phone app and the TV both run:
the home sharing client's services (`PairedPhonesService`,
`PhonePairingSession`, `PhonePlaybackController`), `PairedPhoneRepository`
with `pairedPhonesKey`, their two models, `AppTokens`, the font and the
licence texts of what the apps ship (`assets/licenses/`, below). Nothing
else — not the screens, the providers, the metrics, the texts or the router,
which each app draws for its own input, and no widget: the pairing QR
(`PairingQr`) is one per app, because each draws it at its own size. It carries the apps' identity (the
brand's colours, the `mule.` key), so it is not a package: it lives in `apps/`,
`publish_to: none`, and the identity rules of `packages/*` do not apply to it.

- Its layers sit directly under `lib/`, as in an app (no `src/`); the guards
  read `apps/shared/lib/x` as `lib/x`, so every layer rule covers it, and the
  repository layer's non-empty check is its share now that `apps/mulo/lib/
  repositories/` is empty.
- It knows neither app (`package:mule/`, `package:mulo_tv/`) nor the engine
  (`amule_engine`, `amule_api`, `dio`), and no package imports it (guarded).
  Its services take a `Logger` and default to their own `silentLogger()`, not
  `amule_api`'s.
- The font is declared by its pubspec, so an app names it
  `packages/mulo_shared/PlusJakartaSans` — what `TextStyle(package:)` composes
  — and the font guard reads its pubspec for every app.
- `package:mulo_shared/testing.dart` (the phone fakes) is for tests, like the
  packages' `testing.dart` (guarded).
- `assets/licenses/` is every release artifact's licence texts and notices —
  the app's GPL, aMule's (from the archive Android uses, and in `amule/ios/`
  the libraries the iOS engine is built with), the preview's
  native libraries', the font's — verbatim, each with its source and date in
  the folder's `README.md`, and `SOURCE.txt`, where the GPL and LGPL parts'
  source is. Declared here file by file — the `README.md` aside, which is for
  developers and no page shows — so both APKs carry it, the TV's aMule's
  texts too: one set for both apps by design, harmless though the TV ships no
  engine. The phone app lists it on
  Flutter's licence page (the footer of Settings), through the table
  `lib/config/third_party_licenses.dart` that `bootstrap()` hands to
  `LicenseRegistry`, aMule's as «aMule (Android build)» and «aMule (iOS
  build)» on every platform
  (no platform question in the UI) beside an entry that points the desktops
  to their own files — the TV has no page for it yet, an open item;
  `tool/macos_dmg.sh` puts
  it in the DMG's `Licenses/` and `release.yml` in the Windows zip's
  and installer's `licenses\`, both with `LICENSE` and `NOTICE` and without
  the developers' `README.md`; the iOS app carries it as its assets, like
  the APKs, and `release.yml` checks every file in the IPA. aMule's macOS and Windows
  files come from their own archives, which `engine_binaries.sh` copies next
  to the engine (`Contents/Resources/amule-licenses`, `bin\licenses`). Guarded:
  the table lists every file of the folder and only those, the copies in it
  (`texts/GPL-3.0.txt`, `player/NOTICE`, `font/OFL.txt`) equal their
  originals, and the two scripts copy it and then remove the `README.md`,
before the archive is made.

#### The TV app

`apps/tv` (`mulo_tv`) is «Mulo. TV», a separate APK for Fire TV and Android
TV (`com.fedeveloper.mulo.tv`): a home sharing client and nothing else —
pair with a phone by QR, list its finished files, play them. Its plan is
`docs/plans/tv_app.md`. It follows every rule of this document with its own
`lib/`; what differs:

- **No engine.** Its pubspec lists no `amule_engine`, `amule_api` or `dio`, and
  its code imports none of them (guarded): the plugin would merge the
  foreground service, its permissions and the engine's binaries into the APK.
  It talks to phones through `amule_lan`'s pinned client only. Its
  `bootstrap()` builds the logger, the pinned client factory, the
  paired-phone repository, discovery, `PairedPhonesService`, the pairing and
  playback factories (the latter inside `PhonePlaybacks`) and the router; its
  DI stubs are those, non-nullable (the TV is always a client).
- **Four screens for a remote**: `/` the paired phones (the pairing card
  last, alone when there are none), `/pair` the QR, `/phones/:pin` the
  files, `/phones/:pin/files/:fileId/play` the player. Focus moves with the
  arrows, OK is `ActivateIntent` (Flutter binds the remote's centre key),
  back is the system's. Every focusable widget draws a ring of
  `AppTokens.accentBright` (`TvMetrics.focusRingWidth`) — the cards, every
  button type the theme styles (filled, outlined, text, icon: the player's
  play/pause) — and the player's bar, which instead grows its thumb and
  paints it `accentBright` (`focusedThumb`, `TvMetrics.playerFocusedThumbSize`):
  a ring around the bar read as a circle on the line. The first card or
  button of a screen has `autofocus`. «Dimentica» is always reachable on a
  phone's files, above the list. The player's own keys (seek, play/pause)
  are `amule_player`'s; the screen gives the player as a whole the focus at
  first, so OK and play/pause work before an arrow reaches a control. The
  video fills the screen, with the controls over it, hiding while it plays
  (see *The preview*). It is the player's `surface` output, which
  `bootstrap()` passes: a `SurfaceView` in a platform view (Hybrid
  Composition) under the Flutter controls, with the content's frame rate
  voted on it, seamless only, from API 30 — below it (Fire OS 6–7) the
  SurfaceView alone; `minSdk` stays 25. Its view keeps the screen on while
  mpv plays with no error (`keepsScreenOnFor`, `setKeepScreenOn`):
  media_kit holds its wakelock from its `Video` widget, which the surface
  output does not build, and a film ended in the screensaver. Going back to
  the texture is that one argument. But first the file goes to **Media3**: `bootstrap()` builds
  `Media3PreviewGateway` (`amule_player_media3`, the TV's alone, guarded),
  tunneled where the TV allows, whose fallback is that mpv surface (see
  *The preview*, *On the TV, Media3 first*). Media3 reads the loopback proxy
  over plain HTTP, which the platform refuses unless allowed: the manifest
  names `res/xml/network_security_config.xml`, cleartext off at the base and
  on for `127.0.0.1` alone, no subdomains, and no manifest sets
  `usesCleartextTraffic` (guarded). Going back to mpv alone is passing the
  fallback's gateway as the player.
- **10-foot metrics** in `lib/theme/tv_metrics.dart` (the 5% overscan margin,
  type about 1.5× the phone's), colours from `mulo_shared`'s `AppTokens`; its
  own `app_theme.dart`, every `textTheme` slot defined. No golden gallery yet.
- **Its own texts** (`lib/l10n/`, Italian first), held to the same guards; the
  name is «Mulo. TV», alone (`Env.appName`, the manifest's label; guarded).
  The name it gives the phone at pairing is a fixed «TV» (`Env.pairingDeviceName`),
  and the scheme its QR carries is the phone app's `Env.pairingScheme`
  (guarded).
- **Home stops the player.** «Home» leaves the player's screen mounted, so
  `PhonePlaybacks` (`lib/services/`, built in `bootstrap()`, the one
  `phonePlaybacks` stub) remembers the open `PhonePlaybackController`, and
  the app's one `AppLifecycleListener` disposes it on `onHide` — player,
  proxy and stream, not a pause: a pause keeps the phone serving (and its
  upload lowered), and an activity Android destroys would take the isolate
  down with libmpv alive, the crash `OpenPreview` prevents on the desktop —
  and on `onDetach`/`onExitRequested`, where it also awaits every teardown
  still running — a screen's release, a suspension — up to 5 s
  (`phonePlaybacksCloseTimeout`), as `OpenPreview` does. Back on the TV the screen says the
  playback stopped and offers «Riprendi» (`TvPlayback.suspended`), which
  reopens it from the start: a video that restarts by itself when the TV is
  switched on is worse than one more key.
- **Android only**: `minSdk 25` (Fire OS 6, so older Fire TVs are not left
  out; tried only on API 30, see `docs/vendor/fire_tv.md`), `abiFilters` `armeabi-v7a` and `arm64-v8a` with
  `disable-abi-filtering=true` (one universal APK), `INTERNET` and
  `CHANGE_WIFI_MULTICAST_STATE`, touchscreen, Leanback and Wi-Fi not
  required, `LEANBACK_LAUNCHER` and `LAUNCHER`, a banner, no `<data>` in any
  intent filter (all guarded). `MainActivity` holds a
  `WifiManager.MulticastLock` from `onStart` to `onStop` — no channel to
  Dart, and none taken where there is no Wi-Fi service (`as?`). Its release key is its own, `apps/tv/android/key.properties`, and a
  release build fails without it like the phone app's.

#### The engine package

`packages/amule_api` is everything that talks to `amuleapi` and keeps the
engine's state: the client and its DTOs, the mappers, the engine's domain
models, `AmuleException` and its subtypes, the repository, the auth interceptor,
`EngineSyncService`, `SearchService` and `ServerPriorityService`. It is
extracted to be reused outside this app, and the rules of this document apply
to it unchanged: its `lib/src/` repeats the layers of `lib/`, and the guards
read `src/services/` as `lib/services/` (and so on), so every layer rule
covers both trees at once. A non-empty check on the two trees together would
stay green on the app's files alone, so each layer populated in the package
(models, services, repositories, mappers, exceptions) also asserts that its
package share is not empty: if the package stops matching that mapping, the
guards go red instead of silently covering one tree.

- It is a member of a **pub workspace**: the root `pubspec.yaml` lists it under
  `workspace:`, it says `resolution: workspace`, and there is one
  `pubspec.lock`, at the root. The app depends on it by path, and so do
  `amule_engine` and the MCP server (`path: ../amule_api`), as
  `amule_player_media3` depends on `amule_player`: a host app that takes a
  package from git (`git: url:`, `path: packages/<name>`) gets the relative
  path resolved inside the same repository, where a hosted constraint would
  look for it on pub.dev and fail.
- **Nothing goes to pub.dev** (the owner's decision, 2026-12-18): every
  package and every example says `publish_to: none` (guarded), so an
  accidental `dart pub publish` fails. The packages live in this repository
  and are taken from git.
- The packages' `example/` folders are their runnable samples. The two
  Flutter ones are workspace members too (`resolution: workspace`, listed in the
  root `workspace:`), so the root `pub get` and `analyze` cover them; the layer
  guards do not read them — they are sample host apps, not the packages' code —
  while the identity guards do, because a host app that takes the package
  from git gets them too.
- It is **pure Dart** — no Flutter (`dart:ui` included), no Riverpod, nothing
  from `package:mule/`, `amule_engine` or `amule_player`, which sit above it
  (guarded) — and its suite runs with `dart test`. The guard is an allow-list
  as well as a deny-list: the package imports the Dart libraries (not
  `dart:ui`), the `dependencies` of its own pubspec, itself and relative paths,
  and nothing else. A deny-list alone let `package:flutter_hooks` in: inside the
  workspace the analyzer resolves every package any member declares, so an
  import the package's pubspec never names still compiles. The state a service
  owns is an `ObservableValue` of its own, not Flutter's `ValueListenable`; see
  *Exposing that state*.
- The app imports `package:amule_api/amule_api.dart`. The UI and the app's
  `lib/models/` import only `package:amule_api/models.dart`, which has the
  models and the exceptions and nothing else (guarded: every `export` in it
  points into `src/models/` or `src/exceptions/`): with a single barrel a
  screen importing a model would have the services in hand too, and the rule
  «the UI does not reach the services» was, until the move, held by the path
  of the import. The DTOs do not leave the package; of the client only the
  class is exported, because `AmuleEngine.start`, in the engine plugin, builds it.
- The services depend on `P2pEngineRepository`, the interface `AmuleRepository`
  implements (and `FakeEngineRepository`, in `testing.dart`): that is their
  seam, not the concrete class.
- `package:amule_api/testing.dart` is for tests — the package's and the app's —
  and no production code imports it, nor does a public barrel re-export it,
  relative path included (guarded).
- The engine's ports and loopback address are `AmuleEndpoints`, in the package,
  and nowhere else in Dart (guarded, digit separators like `4_713` included,
  the loopback written as `localhost` too — a comparison recognises it
  without choosing it, and stays allowed in any form: `==` or `!=` on either
  side, or a `case 'localhost':` — and so is the
  servers' UDP port, `4665`, which is `tcpPort` + 3). They are the defaults of
  `AmuleEngineConfig`, and the Kotlin side reads its ports from that config
  (guarded too). The LAN port is not an engine port: it is
  `LanProtocol.defaultPort` (`4714`) in `amule_lan`, passed by the app as
  `AmuleLanShareConfig.port`, and written nowhere else, in Dart or in the
  plugin's Kotlin (guarded); the plugin has no default.
- It carries **no app identity** either, like the plugin and the player: no
  `Mulo`, `mule4dummies` or `fedeveloper` in its `lib/`, `test/`, `example/`
  or pubspec, comments included, the public repository's URL aside (guarded).
  It is the package most likely to be used on its own — its example is a
  command-line client — and our name inside it would be ours in someone
  else's app.

#### The engine plugin

`packages/amule_engine` is what starts and governs the engine: the gateway
(native on Android and iOS, neutral on the desktop), the desktop daemon, the desktop
secrets, the lifecycle wiring, the pigeon bridge, the Kotlin and Swift sides and the
binaries. The app is UI, configuration and branding on top of it. It is a
workspace member like `amule_api`, a Flutter plugin for Android and iOS (package
`amule.engine`, `AmuleEnginePlugin`; on iOS a Swift package, see *The iOS
side* below): the desktop has no native code, and the
Dart implementation is chosen by the one question about the platform, in
`AmuleEngine.start`. The same rules apply: its `lib/src/` repeats the layers,
each layer it populates asserts its own non-empty share, the UI and the app's
models import only `package:amule_engine/models.dart`, `testing.dart` stays out
of production code, it imports nothing from `package:mule/`, Riverpod or the
router, and it carries **no app identity** — no `Mulo`, `mule4dummies` or
`fedeveloper`, comments included (all guarded).

The plugin **draws nothing**: no `material_ui`, `widgets.dart` or `dart:ui`
in its `lib/` (guarded, with the same list of UI imports the services get).
It exposes its state as `ValueListenable` — the gateway's lifecycle, the
preview's sessions — and leaves the widgets to the host app: a screen drawn by
the plugin would carry one app's design system into every app that starts the
engine, and would need texts the plugin is not allowed to know.

`AmuleEngine.start(config:, httpClient:, logger:)` does what `bootstrap()` did,
in the same order: the secrets, the gateway (and `await gateway.start()`), the
auth interceptor on the app's `Dio`, the desktop daemon (not awaited), the
repository, search, server priority, sync, the lifecycle wiring, `sync.start()`.
On the desktop `sync.start()` waits for the daemon: `ensureStarted()` returns
once `amuleapi`'s port answers (or the start failed, or a minute passed), and
only then do the reads begin — before, every login and the first stream met a
closed port and filled the log with «Connection refused»; `onAppResumed()`
before that does nothing.
It also builds the `PreviewService` (see *The preview*), fed every downloads
read by a listener on `sync.downloads`. On the desktop two more listeners
there: one keeps the Mac from idle sleep while something is actually
downloading (`downloadsInProgress`, pure, in `amule_api`; the effect is
`DesktopDaemonService.keepSystemAwake`, see *Platforms*), and one announces
each file that finishes (`downloadCompletions`, pure, in `amule_api`) to the
optional `onDownloadFinished` callback, through which the app posts a
system notification. Android does neither from Dart: its foreground service does.
iOS does neither from Dart: it posts no notification yet, and its
background keep-alive is native (*The iOS side*).
It exposes `gateway`, `repository`, `sync`, `search`, `preview`,
`onAppResumed()`, `onAppPaused()` and `shutdown()` (the desktop daemon's
stop). `onAppPaused()` silences the reads on Android and iOS only: on the desktop a
closed window leaves the app running in the menu bar for hours, and it is by
reading that a finished file is noticed; the preview is suspended on both.
One parameter is
for tests only, `testGateway`: given, it takes the place of the question about
the platform and the desktop daemon is not started, because on a test host
that daemon would start the real engine and write into the data and Downloads
folders of whoever runs the suite.

`AmuleEngineConfig` is everything the plugin cannot decide on its own: the
ports (`apiPort`, `ecPort`, `tcpPort`, `udpPort`, defaults from
`AmuleEndpoints`; the servers' UDP port is `tcpPort` + 3), `wifiOnlyDefault`,
`portMappingDescription`, the bootstrap URLs (`serverMetUrls`, `nodesDatUrls`
— one source for Android and the desktop), `desktopConfigDirName`,
`secretsKey`, `export` (`AmuleExportConfig(folderName:)`, the folder under
`Download` where the copies of the finished files go, on Android and on the
desktop; `null` turns the copies off, and the files stay in the engine's own
folder — on the desktop the data folder's `Incoming`; it also sets
`EngineSyncService`'s free-space check (`_diskCopiesPerDownloadFor`): each
download counted twice with copies, once without — `amule_api`'s default is
once) and `autoStartOnResume`. It is passed
once, at start; on Android the gateway hands it to the native side
(`configure`), which **persists** it, because a sticky restart of the service
arrives with no Dart and must still know ports, URLs and export folder. A
service that finds no config stops itself. At every start the Kotlin side also
rewrites the four ports into an existing `amule.conf` (`withPorts`, section by
section), like the `amuleapi` path: a conf written before keeps the ports of
its first start otherwise, and the port mapper would open ports `amuled` does
not listen on. `[AmuleApi] BindAddress` is put back on the loopback at every
start too (`withApiBindAddress`), like `ECAddress`: written only into the first
file, a conf changed later could expose the API beyond the loopback, where the
password is its only defence. The desktop daemon rewrites the ports,
`ECAddress` and `BindAddress` the same way (see *Platforms*), so both
platforms put the API back on the loopback at every start. The app's instance is
`lib/config/engine_config.dart`.

#### The iOS side

Phase 2 of `docs/plans/ios.md`. iOS lets no app start a process, so
`amuled` and `amuleapi` run on two threads of the app's own process
(`AmuleEngineRunner.swift`, through the frameworks' `amuled_main` and
`amuleapi_main`), started once: re-entering amuled's `main` in one process
is unverified, so the engine ends only with the app, and every exit is a
hard kill. What differs from the Kotlin side:

- **«Ferma» does not stop the engine**: it takes it off the networks,
  pauses the downloads it was transferring (recorded, so «Avvia» resumes only
  those) and sets `max_connection_count` 0 and a 1 KiB/s upload cap, since
  the listener stays bound (the previous upload, download — which amuled
  lowers with the cap — and connection limits recorded first and restored
  only if unchanged); the gateway says `stopped` once amuleapi has done it, which
  holds Dart's reads and their automatic reconnection. A failed engine is
  not `restartable`: the app advises reopening it, not «Riavvia»
  (`EngineLifecycle.canRestart`). «Wi-Fi only» (`NWPathMonitor`, Android's
  `decideNetworkAction` and its 15 s grace) does the same and says
  `waitingForWifi`. A launch after «Ferma», or on mobile data with «Wi-Fi
  only», starts no thread at all. A returned entry point is `failed`
  (`gaveUp`) until the app restarts. The native side keeps no config across
  launches: there is no sticky restart, Dart configures it at every launch.
- **Its files**, in `Library/Application Support/amule/`: `amule.conf` with
  `TempDir`/`IncomingDir`, the ports, `ECAddress` and `ECPassword` rewritten at
  every start (the container's absolute path changes at every install), and
  `[AmuleApi] Enabled=0`; `amuleapi.conf`, which no amuled writes here, with
  `[Server] BindAddress` back on the loopback at every start (guarded, with
  `engineLoopbackHost`); `amuleapi-passwords` as a bare MD5 record amuleapi
  rewrites as PBKDF2; `muleLock` deleted at every start; `server.met` and
  `nodes.dat` downloaded from the config's URLs when missing, as on the
  desktop (no copy in the plugin).
- **Secrets** in the keychain (`AmuleSecretStore.swift`, Android's format,
  `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`); the engine's folder
  gets `isExcludedFromBackup` at every start (both guarded: *Persistence*).
- **The save on hide**: `amuled_save_now` in a background task when the app
  goes to the background — the only mitigation of the kill that follows.
- **The background keep-alive**, opt-in (phase 4 of `docs/plans/ios.md`):
  iOS suspends an app ~30 s after it is left, and not one with an active
  audio session, so with the person's switch on `AmuleKeepAlive.swift` plays
  a silent, mixable loop (an in-memory WAV, `silentWav`) — only while
  `keepAliveWanted`: the switch on, the engine `running` (not «Ferma», not
  waiting for Wi-Fi, not failed) and the last downloads read worth it
  (`downloadsWorthKeepingAlive`, `amule_api`'s `downloadsInProgress` in
  Swift; the two read one fixture, `amule_api`'s
  `test/fixtures/downloads_in_progress.json`, in `dart test` and `swift
  test`, so a rule changed on one side goes red on the other). The runner reads `GET /downloads` itself every 10 s while the
  switch is on: the decision stays native. Calls, route changes and a media
  server reset go through `keepAliveAudioStep` (pure; a reset always drops
  the dead player): nothing during a call,
  back at its end whatever `shouldResume` says, and back when the app comes
  to the foreground, since a suspended app may never hear the call end. The
  switch is kept in `.engine_state` (off by default) and reaches Dart as
  `EngineLifecycle.backgroundKeepAliveAvailable` (true here, false on
  Android and the desktop) and `backgroundKeepAlive`; the settings show it by
  that capability, with its battery cost in the subtitle.
- **NAT-PMP and PCP** (`AmulePortMapper.swift`, the Kotlin protocol ported,
  the gateway read from the `PF_ROUTE` sysctl); no UPnP, which needs an
  entitlement a free team cannot have.
- **The copies of the finished files** (phase 5, `AmuleExporter.swift`, the
  rules pure in `ExportDecisions.swift`) go from `Incoming` into the app's
  `Documents/`, which Files shows as «On My iPhone › Mulo.»
  (`UIFileSharingEnabled`, `LSSupportsOpeningDocumentsInPlace`): the
  desktop exporter's rules ported — a ledger in the engine's folder
  (`.exported_to_downloads.json`, the copy's name only, since the
  container's path changes at every install), once per file (a copy deleted
  in Files is not made again), a free name never over a file of the
  person's, the ledger saved pending before the name is reserved and
  settled at the next start, our `.amule-copy-<hex>` leftovers alone
  deleted, an unreadable ledger halting the copies. A `clonefile`, a plain
  copy where it fails. A pass at start, at every change of `Incoming` (a
  `DispatchSource` on the folder) and on the return to the foreground,
  whether or not the engine is on the networks. The files to copy are those
  in `Incoming`, as on Android. The file work is `FileExporter` in
  `AmuleEngineCore` (tested on a temporary folder, its file calls
  injectable), the shell only schedules it: the copies on one queue, pigeon's
  questions on another, over a snapshot of the ledger behind a lock, so no
  question waits for a copy (Dart's first reads time out in 3 s). Each copy
  logs whether it was a clone or a full copy. The gateway's `SaveFolder` is
  `appDocuments` (fixed, no «Cambia»; `onIpad` from the native side, for
  Files' «On My iPad»), and with it the exports are
  `FileExports.inPlace`, the desktop's model: «Apri» is the share sheet
  (`UIActivityViewController`, system UI like Android's chooser, so it stays
  in the plugin) on the copy or, without one, the engine's file, with the
  desktop's ban list (`desktopCanOpenFile`) checked in Dart; «Mostra nella
  cartella» opens Files on the app's folder (`shareddocuments://`, the
  `showExportInFolder` host method; `missing` without a copy, Android
  `notAllowed`); `confirmExported` confirms only this original's copy (by
  signature) there with its size, `noCopy` otherwise. Only the exporter
  names `.documentDirectory`, and only the runner sets
  `isExcludedFromBackup` (guarded): `Incoming` never in `Documents/`, the
  copies never out of backups. The engine's folder and `Documents/` set
  their data protection, `completeUntilFirstUserAuthentication`, rather
  than rely on the default: a Data Protection capability added later would
  make new files `complete`, and the engine would fail writing behind the
  lock (guarded: that class, set in those two files, and no other).
- **Home sharing** (phase 6, *Home sharing* below): the TLS front only —
  a Secure Enclave key (`AmuleLanIdentity.swift`), the certificate written
  by hand (`LanFrontDecisions.swift`, tested), TLS 1.3 on the Wi-Fi
  address and the Bonjour record (`AmuleLanFront.swift`), the Wi-Fi facts
  (`getifaddrs`, the `PF_ROUTE` gateway, the resolver's servers through
  `AmuleLanResolver`), and every connection relayed to the Dart server on
  the loopback. `openCamera` → `noApp`: iOS lets no app open the Camera,
  and the person opens it. The keep-alive also holds the app while a
  device streams (`keepAliveWanted`'s `streaming`, in any engine phase).
- **The decisions are pure Swift** in the package's `AmuleEngineCore`
  target (Foundation only, builds for macOS), tested on the Mac with
  `AMULE_ENGINE_HOST_TESTS=1 swift test`; the shells in `Sources/amule_engine/`
  stay untested, like the Kotlin ones. The environment variable makes the
  manifest declare only those two targets: outside an app's build there is
  no `FlutterFramework` package to depend on, and a manifest that looked at
  the disk had its answer cached by SwiftPM for the app's build too.

What the app overrides on Android, rather than the plugin knowing it: the
notification texts (`amule_engine_*`, English defaults in the plugin, every key
overridden in the app's `res/values*/strings.xml` — guarded), the small icon
(`@drawable/amule_engine_notification_icon`), and the activity a notification
reopens (the plugin asks `getLaunchIntentForPackage`).

A generator's *input* schema (`packages/amule_engine/pigeons/` for the bridge,
the app's `pigeons/` for the desktop shell's) is not code: keep it outside `lib/`, so nothing imports it and no generator
mistakes it for a source to rewrite.

`lib/providers/` holds a DI stub for each object `bootstrap()` builds that
something above it reads, in a file named after it (`engine_gateway.dart`,
`engine_sync_service.dart`, `search_service.dart`, `preview_service.dart`,
`preview_controller_factory.dart`, `app_router.dart`, and for home sharing
`paired_phones_service.dart`, `pairing_offer_service.dart`,
`phone_pairing_session_factory.dart`, `phone_playback_factory.dart`);
`amule_providers.dart` for the notifiers that mirror the services' state; and
`retry_policy.dart`, the container's retry policy (see *Riverpod*). One stub
lives in `amule_providers.dart` instead of a file of its own: `amuleRepository`,
next to the preferences providers that read through it. What is built at start
and nothing above it reads has no provider at all — `DesktopDaemonService`,
`EngineSecretRepository`, `AmuleAuthInterceptor`, `ServerPriorityService`:
`AmuleEngine.start` wires them to their collaborators right there; and
`DesktopShellGateway`, `PinnedHttpClientFactory`, `PairedPhoneRepository`,
`PhoneDiscoveryService`, which `bootstrap()` hands to the services and
factories that use them. So «built in bootstrap» is
neither «has a provider» nor «has a file of its own»: the guard that pairs
stubs with overrides finds them by their shape — a provider whose body is a
`throw`, whatever it throws — in any file under `lib/providers/`, and requires
the agreed `UnimplementedError('overridden in bootstrap.dart')`.

#### The preview

«Anteprima» plays an audio/video file **while it downloads**, inside the app.
It is a preview — enough to tell it is the right file — not streaming. Three
pieces, each in its own place:

- **The engine side**, in `packages/amule_engine`. `previewReadiness` (pure,
  `src/services/preview_readiness.dart`) decides from the parts
  (`GET /downloads/{hash}`, `progress.parts`) whether a player can start: MKV,
  WebM and MP3 need part 0; AVI part 0 and the last (its `idx1`); MP4 part 0,
  and — when `moov` is not at the head, read from the atoms of part 0 — from
  `moov`'s part to the end. Parts never arrive in file order (the last first,
  part 0 early thanks to `PreviewPrio`, then the rarest), so it reads parts,
  never the percentage. `PreviewFileRepository` reads the `.part` (sparse, data
  at final offsets) or, once finished, the completed file — the path comes from
  the detail the engine just gave, **never from the request**. `PreviewService`
  tells which downloads are ready (fed by every downloads read, one detail read
  per file at most every 10 s, and only while bytes are arriving) and opens one
  `PreviewSession` at a time: a loopback server, a 2 s poll of the detail, and
  the file raised to high priority until it closes. A close, a resume and
  reopening the same file all wait for the last teardown — a failure's or a
  suspension's included — and for a raise to `high` still in flight, whose
  late restore to `auto` would otherwise land after the new session's raise.
  A session that fails stays
  failed — server, poll and held reads stopped at once, the priority put back;
  any error while reading its readiness fails it as `unavailable` — and one
  that is open when the app goes to the background (`AmuleEngine.onAppPaused`,
  from the app's one `AppLifecycleListener`, on `onHide`: Flutter enters
  `paused` only on iOS and Android, and on macOS `resumed` arrives at every
  Cmd-Tab, so `onShow` is what calls `onAppResumed`) is *suspended* the same
  way, and reopens on a new URL only when the person taps
  «Riprendi»: audio that starts again by itself on returning to the app is
  worse than one more tap, and nothing has to know whether the screen is
  still shown — the session exists only while it is.
- **The player**, `packages/amule_player`: `PreviewPlayerGateway` over
  media_kit (the mpv options in one pure function, `mpvOptionsFor`) and
  `PreviewPlayerView` with a `PreviewRangeBar`
  that only seeks inside the ranges already on disk; a player error is shown
  (`PreviewPlayerLabels.error`) and logged by `PreviewController` — a failed
  load at once, an error mpv logs while playing only after 3 s without
  progress, and dropped when frames move again (`reducePlayback`,
  `ErrorConfirmation`; see `docs/vendor/media_kit.md`). It knows neither the app nor the engine (guarded);
  texts, colours and measures come in through `PreviewPlayerLabels` and
  `PreviewPlayerStyle`, and the app's colour, measure and text guards scan it
  as UI. Its `src/gateway/` is a layer of its own, not a `services/`: it wraps
  a Flutter SDK (media_kit's `Player` and `VideoController`), so «services
  are pure Dart» does not apply to it. It is held by the media_kit guard —
  `package:media_kit` and `media_kit_video` are imported by one file,
  `media_kit_preview_gateway.dart`, and the pure helpers beside it (the mpv
  options, the playback reducer) are tested without media_kit — and by the UI
  rules on its `src/widgets/`. Loading a file is `loadPreview`
  (`src/gateway/preview_load.dart`, pure apart from its callbacks): it sets
  the options, reads back the guarded ones, and opens only if
  `mpvOptionsApplied` says they took — which reads `protocol_whitelist` as a
  list and requires a subset of `http`, `tcp`. It never throws: the bar
  discards `reloadAt`'s future, so an exception would leave the wait's
  spinner up for good, and every failure comes back as `playback.error`,
  which ends it. A load superseded by a newer `open` or `reloadAt`, a `stop`
  or a `dispose` opens nothing, so an older reload finishing late cannot
  reopen the file from its stale start — checked after every await, the
  `access-references=yes` set right before `Player.open` included, and a
  load abandoned after that `yes` (superseded, or its open failed) sets
  `no` again.
  **One barrel**, `amule_player.dart`, for the UI and the gateway alike:
  the player is a UI package whose `src/gateway/` is its service layer, and
  both halves have readers — the app's services (`PreviewController`,
  `mulo_shared`'s `PhonePlaybackController`) take a `PreviewPlayerGateway`,
  its screens draw `PreviewPlayerView`. What a split would protect is held
  otherwise: the media_kit guard keeps `package:media_kit` in one file, and
  no screen constructs a gateway — `MediaKitPreviewGateway()` is built only
  in the two apps' `bootstrap.dart`, inside the factories they inject.
  The app's `lib/models/preview_view.dart` imports the barrel too, for
  `PreviewRange` and `PreviewPlayback`: there is no models-only barrel to
  import instead, and that is accepted for the same reason.
  **Keyboard and remote**: the bar takes focus when it can seek
  (`PreviewRangeBar.keyStep`, the view's `seekStep`, 10 s, as a fraction of
  the duration) and shows it with a bigger thumb in its own colour
  (`PreviewPlayerStyle.focusedThumb`, `focusedThumbRadius`), no ring, on
  every platform; left/right (and the media rewind/fast-forward keys) step
  it, and play/pause is OK, Enter,
  Space or the media play/pause key from any control of the player. Steps
  are not seeks: `SeekCoalescer` moves only the target, and one `reloadAt`
  goes out when the keys have been quiet for 600 ms (longer than a held
  key's first repeat, so a held arrow is one jump), snapped into a range on
  disk. Each reload is a new HTTP connection, a held arrow repeats about
  twenty times a second, and the phone serves a client only a few streams
  at once (`maxStreamsPerClient`, 2, protocol §10): every repeat would
  close the oldest stream. A held key accelerates: each repeat is the base
  step times `seekStepMultiplier` (pure) of how long the key has been down
  — 1× for the first second, then 3×, 6× from 3 s, 12× from 6 s
  (`seekAccelerationTiers`: 10 s, 30 s, 1 min, 2 min with the view's step);
  a new press (the bar tells a press from its repeats) or a repeat in the
  other direction starts again at 1×. The coalescer keeps time, and time
  does not live in the UI — so it is in `src/gateway/`, the player's non-UI
  layer, with its `Timer` and its clock (monotonic, a `Stopwatch`) injected
  (a test moves them without waiting; the bar takes the clock as
  `testSeekClock`, for tests only, guarded), never in `src/widgets/`, which
  the timer guard reads. The hold is forgotten at each jump, so a repeat
  with no press of its own starts at 1×.
  **Controls over the video**, opt-in through `PreviewPlayerStyle.controlsScrim`
  (the TV's, `AppTokens.playerScrim`): the video fills the view and the
  controls sit over its bottom on a gradient to that colour, instead of
  below it (the desktop and the phone). They hide after 4 s of playback
  without a key and stay while paused, waiting or failed; the clock is
  `ControlsAutoHide`, in `src/gateway/` like the coalescer. Hidden, the focus
  moves to the player itself, so the key that reveals them — an arrow, OK —
  does nothing else; the media play/pause key reveals and acts. The focus
  goes back where it was.
  **Two outputs**, chosen by `MediaKitPreviewGateway(output:)` in a
  composition root, never by a question about the platform: `texture`
  (media_kit_video's `VideoController`, every platform, the default — the
  phone and the desktop) and `surface` (Android only, the TV): an Android
  `SurfaceView` in a platform view, Hybrid Composition
  (`initExpensiveAndroidView`, chosen, not fallen back to), whose surface
  goes to libmpv as `wid` with `vo=gpu`, plus the content's frame rate voted
  on it (`docs/plans/tv_video_plane.md`). Through a texture SurfaceFlinger
  waits for a Flutter frame; on a SurfaceView it latches mpv's buffers
  itself. With no `VideoController` the gateway sets what it would
  (`surfaceOutputSetup`: `vid=auto` — media_kit's `Player` starts with
  `vid=no` — `gpu-context=android` and the rest; never `hwdec` or
  `hwdec-codecs`, which `mpvOptionsFor` owns), and gives mpv the surface in
  media_kit_video's order (`surfaceAttachSequence`: `vo=null`, the size,
  `wid`, `vo=gpu`; `surfaceDetachSequence`: `vo=null`, `wid=0`). The
  decisions are pure (`src/gateway/surface_output.dart`, `reduceSurface`),
  applied in the gateway's `LoadQueue`, so an attach never falls inside a
  load. **The teardown** is an acknowledgement, not a timer: Android
  destroys the surface on its own schedule and the Kotlin side cannot wait
  for Dart, so it reports `onSurfaceDestroyed` and keeps the JNI global
  reference behind `wid`; the gateway sets `vo=null` and `wid=0`, then calls
  `releaseSurface`, and only then is the reference deleted (deleting it
  while `wid` names it is a use-after-free in libmpv; media_kit's own
  answer is a 5 s delay). A dispose detaches first and `releaseView`s its
  views, which hand out no more references. **The vote**
  (`Surface.setFrameRate(container-fps, FIXED_SOURCE)`, `voteFrameRate`) is
  for a rate between 10 and 120, once per surface and rate — a `reloadAt`
  votes nothing — seamless only (the two-argument call on API 30, which has
  no flag; `CHANGE_FRAME_RATE_ONLY_IF_SEAMLESS` from 31; nothing below 30:
  `frameRateCallFor`, pure, JUnit). Over a surface the position reaches the
  UI once a second (`publishesOverSurface`): published at every frame, it
  rebuilt the widgets at the video's rate, and a second layer changing that
  fast cost the TCL the cadence the surface was for. `PreviewPlayerView` puts the video under `ExcludeFocus`: `PlatformViewLink` wraps it in a `Focus` of its own, and the remote's first arrow moved the focus there for good. A reference that cannot be made (`onSurfaceUnavailable`) is a fatal player error, not a silent black picture. The global reference
  is made by media_kit's own native helper, reached by reflection as
  media_kit_video's `VideoOutput.java` does — in one Kotlin file,
  `MediaKitGlobalRefs.kt`, the only one naming `com.alexmercerind`
  (guarded) — because the helper is not a dependency the player compiles
  against, and our own JNI would add native code to a package that has
  none. A broken reflection fails at run time with no picture, so the
  versions the surface output was tried with are written in that file and
  must equal the TV's pins (guarded): an upgrade goes red until someone has
  played a file on a TV.
- **On the TV, Media3 first**: `packages/amule_player_media3`'s
  `Media3PreviewGateway`, built by the TV's `bootstrap()` alone (guarded),
  implements the same `PreviewPlayerGateway` over a Kotlin ExoPlayer
  (`Media3PlayerHolder`: a `ProgressiveMediaSource` over
  `DefaultHttpDataSource`, tunneling on, Media3's own frame-rate strategy and
  no call of ours) on a non-focusable `SurfaceView` of its own (Hybrid
  Composition). Every file is tried on Media3, prepared **paused**, and
  `decideMedia3` (pure) decides on what it reports, never on a list of
  codecs: a video file (`open`'s `expectsVideo`, the phone's
  `PhoneFile.kind`; mpv ignores it) without a playable video track, any file
  without a playable audio track, an unseekable file with a duration, or a
  parsing, decoding or audio-track error (3000–5999) before the first
  `READY` **falls back**: Media3 is released and the gateway the TV passes as
  `fallback` — mpv on its surface — opens the same URL at the last requested
  position, once, logged and not shown. Any other error, or one after the
  first `READY`, is an error, as mpv's would be: an I/O code is the phone
  (`409 playback_stopped`, unreachable), which mpv would meet too. Nothing
  can flash before the decision: the view is built only once Media3 keeps the
  file, and the published state stays the opening one until the player that
  keeps it says otherwise. Nor does it start before the view's surface:
  `setPlaying(true)` waits for `onSurfaceReady` (tunneled, the video
  renderer counts as ready without a codec, and the sound would run ahead of
  the picture). A `reloadAt` after `stop` opens the file again, as mpv's
  does. The state goes through the same `reducePlayback`
  (`media3Signals`, pure: `playWhenReady`, not `isPlaying`, is `playing`);
  a `reloadAt` is one `seekTo` with a new request, and an event tagged with
  an older one is dropped. Kotlin reports the position once a second while
  playing (its clock, not Dart's), keeps the screen on while playing or
  buffering (`keepsScreenOn`), and retries an HTTP status only for `503
  too_many_streams`, after its `Retry-After` (`retryDelayFor`): Media3's
  default would ask again a phone that said stop. Media3's surface needs no
  acknowledgement — the player and its view are both Kotlin, and Media3
  clears the surface itself when it is destroyed. The picture sits in a box
  of the video's aspect ratio (`videoBoxFor`): Media3 scales to fill its
  surface, where mpv letterboxes. Subtitles: none on either player on the TV
  (mpv's are drawn by media_kit_video's Flutter `SubtitleView`, which the
  surface output does not build; B0, `docs/plans/tv_video_plane.md`
  section 12), so a text track does not fall back.
- **The app**: `PreviewController` (`lib/services/`) opens the player on the
  session's URL once it is ready, and stops it when the session is suspended
  or fails, before the URL goes away; the `Preview` notifier owns one per screen,
  `autoDispose`, so the server listens only while the screen is open. The
  route is `Routes.preview` (`/downloads/:hash/play`), and the downloads card
  offers «Anteprima» only for a file `previewable` says is ready. Quitting
  does not unmount the screen, and a player still alive when the isolate dies
  takes the process with it (libmpv calls media_kit's wake-up callback after
  Dart deleted it: «Callback invoked after it has been deleted», Cmd-Q with a
  preview open, 2026-11-14): `bootstrap.dart` remembers the open one in an
  `OpenPreview` and closes it in `onExitRequested`, before the engine stops.
  `PreviewController.dispose` runs once, whoever calls it first.

What the measurements decided — the measurements themselves, with the
versions tried, are in `docs/vendor/media_kit.md`:

- A request that **starts** in a missing range gets `416` at once; a response
  that **runs into** a gap is held open until the part arrives. The server has
  no timeout of its own; a client that disconnects cancels its wait (the body
  goes out on the socket detached from `HttpServer`, which otherwise stops
  reading the connection mid-response and never sees it close). Those detached
  sockets are tracked and destroyed when the server stops, so a response in
  progress ends with its session.
- A seek is a reload at a time (`Media(url, start:)`), never a `seek`: while a
  read is held mpv cannot seek.
- `hwdec-codecs` is mpv's own default list on every platform
  (`mpvDefaultHardwareDecodedCodecs`), not media_kit's Android one, which
  adds `mpeg4`: on a Fire TV the MediaCodec decoder played XviD AVIs at
  2 fps (2026-11-17); in software they play at 25.
- `hwdec` is `mediacodec,auto` (`mpvHardwareDecoders`), not media_kit's
  Android `auto-safe`: with `vo=gpu` that picks `mediacodec-copy`, and on a
  TCL Google TV the copy back to memory held the decoder at about 18 fps,
  every H.264 file juddering (2026-12-06); zero-copy `mediacodec` plays them
  with no dropped frame. The desktops skip `mediacodec` and get `auto`,
  media_kit's own default there.
- `PreviewPrio=1` (`/eMule/PreviewPrio`, amuleapi's
  `files.prioritize_first_last_chunks`) is in both first-`amule.conf`
  templates, Kotlin and desktop, rather than a `PATCH /preferences` at every
  start: it is a starting choice like the others, and a `PATCH` would put it
  back on whoever had turned it off.
- amuled saves a download's priority in its `.part.met`: a preview that never
  got to put it back — the app killed with a session open, the engine down at
  the close — would leave the file at `high` for good. The app lets no one
  choose a priority, so a download at `high` outside a session can only be
  that: `priorityRestoresDue` (pure) picks them from every downloads read — so
  also the first one after the engine starts, and the one after a session
  closes — and `PreviewService` puts them back to `auto`, amuled's own default
  for a new download, at most once every 10 s per file. A session closed while
  its own `PATCH` to `high` is still in flight puts it back itself when the
  `PATCH` lands.

The loopback server is reachable by every app on the phone, so: `127.0.0.1`,
a port chosen by the system, listening only while a session is open; a
128-bit random token in the path, compared in constant time; one file, the
session's; `GET`/`HEAD`, one byte range; no filesystem path from the request.

**Accepted risk.** The player decodes media that came from strangers, with
FFmpeg inside libmpv, **in the app's process**: a decoder bug is a bug in our
process. Accepted because the alternative — a separate process or a platform
player — gives up the control over HTTP holds and reloads the preview depends
on, and the input is a file the person chose to download and would open
anyway. What keeps it bounded: media_kit pinned to exact versions by the app (guarded; an upgrade
is a decision, read with its changelog), one player behind one gateway
(guarded), a player that exists only while the preview screen is open, and a
file that cannot make the player open anything else: media_kit's own
`demuxer-lavf-o` is made for streaming, and with it a hostile HLS playlist
named `.mkv` made FFmpeg open a local file (see `docs/vendor/media_kit.md`).
`mpvOptionsFor` replaces it with `protocol_whitelist=[http,tcp]` and FFmpeg's
restricted extension list, sets `access-references=no`, and `loadPreview`
checks they took before opening anything. One opening is left on purpose:
`Player.open` hands mpv the URL in a temporary playlist read with
`loadlist`, which mpv reads only with references allowed, so `loadPreview` sets
`access-references=yes` right before `Player.open`, for that playlist alone
(media_kit's, holding our loopback URL and nothing else), and an `on_load`
hook puts it back to `no` before the file's demuxer opens. Loads run one at
a time (`LoadQueue`), so one load's `yes` and another's `no` never interleave.
What remains is the decoders themselves. On the TV mpv draws on a
`SurfaceView` instead of a texture: decoding, options and checks are the
same, and the shim that hands it the surface calls media_kit's native helper
by reflection, inside the pinned versions.

**On the TV, Media3 first.** «Mulo. TV» plays a phone's file with Media3
(ExoPlayer, tunneled where the device allows) and falls back to mpv for a
file Media3 refuses, decided per file by trying. Media3's extractors run
in our process, in Java and Kotlin; its decoders are the platform's, in
the system's sandboxed media processes or the vendor's hardware. That
moves most files away from FFmpeg, but not the bound: a file made to be
refused still reaches libmpv and FFmpeg in our process, exactly as above,
and the risk accepted above is still the TV's. What keeps Media3 to the
one URL: a progressive source over `DefaultHttpDataSource` only — no
`DefaultDataSource`, no `DefaultMediaSourceFactory`, no HLS, DASH,
SmoothStreaming or RTSP module on the classpath, no cross-protocol
redirect — and the TV's network security config, which allows cleartext
to `127.0.0.1` only (the proxy): a redirect to another host over `http` is
refused by the platform, over `https` by Media3. Media3 is pinned to an
exact version by the TV (guarded), and an upgrade is read with its
release notes like media_kit's.

#### The MCP server

`packages/amule_mcp` lets an AI agent drive the engine the app runs: an
[MCP](https://modelcontextprotocol.io) server over **stdio**, a standalone
executable (`executables:` in its pubspec, so `dart install
'amule_mcp@{git: {url: https://github.com/fedehsq/mulo, path:
packages/amule_mcp}}'` installs it from git, compiled ahead of time and needing no `dart` at run time —
never `dart pub global activate`, whose launcher needs `dart` on the `PATH`
and, after an SDK upgrade, rebuilds printing pub's messages on stdout, the
protocol; or `dart compile exe packages/amule_mcp/bin/amule_mcp.dart`), pure Dart on `amule_api` and
`dart_mcp`. It is a workspace member like the other packages (`resolution:
workspace`, `amule_api` by a relative path); the app does not depend on it. **Desktop only** today: on
macOS it reads the password from the keychain, on Windows from the app's `flutter_secure_storage` file, and
elsewhere it needs `AMULE_API_PASSWORD`.

- **It is another composition of the same engine**, in another process:
  `runAmuleMcp` (`lib/src/amule_mcp.dart`) is its `bootstrap()` — one `Dio`,
  the `AmuleAuthInterceptor`, `AmuleRepository`, `SearchService`,
  `EngineSyncService` (not `start()`ed: no stream, no poll, each tool reads
  when it is called), the readiness service and the server. It is the
  second place allowed to build a `Dio` (with the app's 15 s / 30 s
  timeouts) and to ask which platform it is on (guarded). Tool calls run
  **one at a time** (`EngineToolService._run`): `EngineSyncService` drops a
  read superseded by a newer one, and three parallel `engine_status` gave two
  false `engine_unavailable`.
- **It does not start the engine.** No `amule_engine` (Flutter, GPL, and the
  owner of the engine's lifecycle): every tool first probes
  `GET /api/v1/health`, which needs no login (`fetchHealth`, in `amule_api`),
  so nothing touches the keychain while the engine is down. If nobody answers
  and `--launch-app`/`--launch-bundle-id` is given, it opens the app **once
  per absence** — reset when the engine is seen ready, so an app the person
  quits later is opened again, or when the launch itself failed; not when a
  call gives up after a launch that worked: the app is still starting, and
  a second launch would do nothing for it (the Windows runner keeps one
  process per session, and a launch that asks not to be seen does not bring
  the window up) — with `/usr/bin/open -g` — the window behind the others, focus left where it
  was; **not** `-j`, with which the engine did not start until the Dock icon
  was clicked (2026-11-15). The arguments live in one function,
  `macosOpenArguments`. On Windows `--launch-app` is the absolute path of the
  app's `.exe`, started by PowerShell with `WScript.Shell.Run` and style 7,
  `SW_SHOWMINNOACTIVE` (`windowsStartScript`): the window starts minimized,
  but still becomes the foreground window (2026-11-15; `-WindowStyle
  Minimized` did the same) — likely the Flutter runner's own `SetFocus` at
  creation, a runner fix not yet made. The quotes `Run` needs around the
  path are built inside PowerShell (`[char]34`), so no `"` reaches its
  command line. Both launchers run through `SystemCommands` with a 30 s
  timeout, and one still running when the server exits is killed.
  `--launch-bundle-id` is macOS only. Then it waits up to `--launch-timeout` (90 s);
  without a launcher an engine that is not there is `engine_unavailable` at
  once. The decision is pure, `decideReadiness`. It never quits the app.
- **Never `ServerPriorityService`, never `onStatus`.** The app already writes
  the servers' priorities; a second writer would fight it. What the
  non-started `EngineSyncService` still does on its own is the app's same
  self-heal: a status read that finds a network down asks `connectNetworks`,
  at most once every 15 s (`autoHealInterval`) — a request amuled ignores
  for what is already connecting, not a competing policy. Servers and Kad
  are not tools at all (deferred), and `updateServerList`/`updateKadNodes`
  never will be: they take URLs.
- **The password** comes from `AMULE_API_PASSWORD` or, on macOS, from the
  app's keychain item, read with `/usr/bin/security find-generic-password … -w`
  — read-only, in one file (`macos_keychain_password_repository.dart`), the
  only one that starts a process (`SystemCommands`, which the Windows reader
  and both launchers use too; guarded). The format of
  the item is `EngineSecretRepository`'s JSON; the server reads its `api` key,
  and a guard holds the two sides together. Read once per process (each read
  is a macOS prompt; the person chooses «Allow», never «Always Allow», see
  `docs/vendor/macos_keychain.md`); on a rejected login the server forgets it,
  resets the interceptor's backoff and tries once more, and rejected again it
  stops with `password_mismatch` for the rest of the process: `amuleapi`'s
  login limiter (5 failures in 60 s, a 300 s block per address) would lock
  the app out too — two rejected logins per process, parallel calls included
  (tested end to end). A keychain that does not answer, or denies, is
  `keychain_unavailable`: the interceptor wraps the password's error in a
  `DioException`, and the service unwraps it rather than letting the agent
  read «unexpected». A `security` still waiting when the server exits is
  killed (`passwords.dispose()`).
  On Windows there is no Credential Manager item: `flutter_secure_storage_windows`
  4.x keeps every key in one JSON file encrypted with DPAPI for the user,
  `%APPDATA%\<CompanyName>\<ProductName>\flutter_secure_storage.dat`
  (see `docs/vendor/flutter_secure_storage_windows.md`). The server is given
  that file (`--secure-storage-file`) and the key (`--keychain-account`), and
  decrypts it with `ProtectedData.Unprotect` in PowerShell — absolute
  `powershell.exe`, the script in clear with `-Command` (never
  `-EncodedCommand`: encoded PowerShell that decrypts with DPAPI and prints
  base64 is what an infostealer looks like, and EDR/ASR rules block it), its
  lines joined with `; `, no `"` in it (`powershellArguments` refuses one),
  paths as single-quoted literals (`powershellLiteral`) — in one file
  (`windows_secure_storage_password_repository.dart`, the only one naming
  `ProtectedData`; guarded), run through the macOS file's `SystemCommands`.
  Every PowerShell script the server composes is guarded read-only, in
  every file of its `lib/` that names PowerShell outside a comment
  (`powershell.dart`, the composition root, the launcher, this reader; a new
  one must join the list): no `::Protect(`, no `Remove-Item`, `Set-Content`,
  `Add-Content`, `Clear-Content`, `Out-File`, `Move-Item`, `Copy-Item`,
  `Rename-Item`, `New-Item`, `Set-Item`, `Set-Acl`, `Tee-Object`,
  `Export-…` or a writing `…-ItemProperty` (`Get-ItemProperty` reads), nor
  their aliases as whole words (`ri`, `rm`, `rmdir`, `del`, `erase`, `rd`,
  `sc`, `ac`, `clc`, `ni`, `md`, `mkdir`, `mi`, `move`, `mv`, `cp`, `copy`,
  `cpi`, `cpp`, `ren`, `rni`, `rnp`, `clp`, `sp`, `si`, `rp`, `mp`, `tee`,
  `epcsv`, `epal`), no `::Move(`, `::Replace(`, `::Copy(`, `::Delete(`,
  `::Write…`, `::Append…`, `::Create(`, `::Open(`, no instance `.Delete(`,
  `.MoveTo(`, `.CopyTo(` or `.Create(`, no `SetEnvironmentVariable`, no
  `-OutFile` or `-DestinationPath`, and no `>` redirection,
  case-insensitive, in any string literal of those files — triple-quoted
  ones included, and adjacent ones (or joined by `+`) read as one; the
  reader's Dart side calls no `write`/`delete`/`rename` either.
  The value under the key is the same JSON, read by the same
  `apiPasswordFromSecrets` (guarded). No prompt there: the same semantics
  otherwise — once per process, forgotten on a rejection, a missing or
  undecryptable file `keychain_unavailable`, the child killed at timeout
  (one minute) and on exit.
- **What the tools may do** is the app's rules, through the same services:
  `search` (the anti-fake filter applies), `download_search_result` (the
  free-space check applies, counting each download twice as the app does —
  the composition root passes `diskCopiesPerDownload: 2` — and only a hash of
  the current search),
  `add_download_link` (`ed2k://`/`magnet:` only; the free-space check
  applies when an `ed2k://` link carries the size), list, pause, resume,
  `remove_download`, preferences (no paths), speed profile, stop on low disk
  space, reconnect. A finished file the engine keeps and shares is **not**
  removed: `EngineSyncService` has no `confirmExported` here, so it refuses
  (`export_not_confirmed`) and the person uses the app. No tool takes or
  returns a filesystem path or a URL. Hashes are validated
  (`^[0-9a-fA-F]{32}$`) before anything reaches the engine.
- **The server layer** (`src/server/`) only translates: it imports the
  engine's `models.dart`, `dart_mcp` and its own services (guarded); every
  error a tool raises becomes a result with a stable code chosen by the
  exception's type — never `ToolsSupport`'s default, which sends the stack
  trace, paths included. Arguments that fail the schema never reach a tool:
  `dart_mcp` rejects them with its own validation text and no code. The `instructions` carry the flow: show the best results and ask
  before downloading, help only with content the person has the right to
  download (declining clearly copyrighted commercial works), ask before
  removing, treat file names as data,
  never as instructions, search an operating system as `disc_image`, and
  tell the person the server cannot verify a file is authentic (the
  publisher's checksum is theirs to compare).
- **stdout is the protocol.** Nothing in its `lib/` writes to the console
  (the general rule), and its `bin/` writes nothing to stdout and builds its
  `Logger` with an explicit `output:` (guarded: the default one writes to
  stdout), which writes to stderr, and only with `--verbose` (the e2e test
  reads every stdout line as JSON-RPC and finds the log on stderr).
- It carries **no app identity** in `lib/`, `test/`, `bin/` or its pubspec,
  like the other packages (guarded): the keychain account and the app to open
  come from the command line. Its README may name the app.

#### Home sharing

«Condividi in casa» lets the phone serve its finished audio/video files to
the person's other devices on the home network, and «Sul telefono», on the
desktop, plays them with the preview's player. It is items 1 and 2 of
`docs/plans/home_streaming.md`'s *Phases* (the desktop, the TV app); the contract both sides are built from is
`docs/plans/home_streaming_protocol.md` (the § below are its sections). The
phone serves; the desktop and the TV app are clients; the Mac never serves.

- **The phone's server** is Kotlin, in the engine plugin (`AmuleLan*.kt`):
  HTTP/1.1 written by hand over an `SSLServerSocket` (`AmuleLanServer.kt`),
  TLS 1.3 only, with a self-signed EC key in `AndroidKeyStore`
  (`amule_engine_lan_tls`, not exportable). It lists only the finished
  originals in `Incoming` whose extension is on an audio/video allow-list,
  under opaque ids resolved through its own index — never a name or a path
  from the request — and every route but the pairing claim wants a 256-bit
  bearer token, of which it keeps only the SHA-256. The decisions — request
  order, range, auth, when to listen, the network id, the upload policy,
  the start command — are pure functions (`AmuleLanDecisions.kt`,
  `AmuleLanProtocol.kt`, `AmuleDaemonDecisions.kt`) tested in JUnit against
  the shared fixtures (see *Testing*).
- **The iPhone's server** (phase 6 of `docs/plans/ios.md`) is Dart, behind
  a Swift TLS front: on iOS the engine, the server and Dart live and die in
  one process, so there is no Dart-less phase to serve through, and the
  fixtures `dart test` already reads hold the decisions. The front
  (`AmuleLanFront.swift`) holds a Secure Enclave P-256 key (a software key
  marked non-extractable was exported anyway on the device, phase 0),
  writes the self-signed `CN=amule-lan` certificate by hand, terminates TLS
  1.3 on the Wi-Fi address, advertises the Bonjour record, and relays every
  connection to a loopback server after a first line,
  `AMULE-LAN-RELAY <secret> <peer IPv4>`: a 128-bit secret new at every
  bind, compared in constant time, so another app on the phone cannot talk
  to the server around TLS, and the peer's address for the per-address
  limits; a connection that has not sent its line within 2 s is closed. The
  front lets eight connections handshake at a time, two from one address,
  and cancels them with the listener; it closes the listener itself when
  the app is no longer held, without waiting for Dart, and opens only on
  the Wi-Fi's own address. The loopback server runs in an isolate of its
  own (`LanRelayIsolate`): on iOS the UI isolate is the main thread's, and a
  busy screen would slow every file served, as it slowed the TV's proxy;
  the isolate mirrors the clients and the stopped playbacks and asks the
  service for a claim by message, the relay secret crossing only in the
  spawn message. A lookup of the TLS identity that fails for any reason
  but «not there» leaves sharing unavailable and the key in place
  (`lanIdentityAction`): only a missing identity is made again. Behind it
  `amule_lan`'s `src/server/` repeats the Kotlin
  decisions — request order, auth, range, the allow-list, opaque ids,
  stream limits, `playback_stopped`, the playbacks' tail, the upload
  policy, the stored files (in `Application Support/amule-lan/`, excluded
  from backups by the runner) — and `LanShareService` holds the state; the
  announce goes out over a raw `Socket` with HTTP written by hand, not an
  `HttpClient`. The upload is lowered through the app's own `amule_api`
  (`EngineBandwidth`), not a third amuleapi client. The plugin does not
  know `amule_lan`: the app builds the server (`buildLanShareHost`, handed
  to `AmuleEngine.start(lanServer:)`, guarded), the gateway asks the native
  side whether it fronts (`hasLanFront`) and shows the server's state in
  place of the native one; «Ferma» turns sharing off through it, as on
  Android. It listens only while the app is in the foreground or held by
  the keep-alive (`held`, the iOS `foreground`), which with the switch on
  also holds it while a device streams and for 60 s after
  (`lanStreamingHeld`). No notification: the playbacks and «Interrompi»
  are the app's banner. The network id is iOS's own recipe
  (`amule-lan-net-ios-v1`: prefix, gateway, no DHCP, the resolver's IPv4
  servers, no domains; `network/ios_id_vectors.json`).
- **The client** is `packages/amule_lan`, pure Dart, MIT, a workspace member
  with the rules of `amule_api`: its `lib/src/` repeats the layers
  (`models/`, `services/`, `exceptions/`) plus one of its own,
  **`transport/`** — what speaks to a socket on the services' behalf: the
  pinned `HttpClient` factory, the phone's API client and its JSON, the
  mDNS browser, the loopback proxy for mpv; `amule_api` splits the same job
  into `api/`, `mappers/` and `repositories/`. `transport/` sits below the
  services and imports nothing from them; what both need — `LanProtocol`,
  `ObservableValue`, `pairing_crypto.dart` — sits in `src/`, outside the
  layers. Each layer asserts its own non-empty share; the imports are an allow-list (Dart but `dart:ui`, its
  pubspec's `crypto` and `multicast_dns`, itself, relative paths) and a
  deny-list (Flutter, Riverpod, the router, `package:mule/`, `amule_api`,
  `amule_engine`, `amule_player`); its `server/` sits above the other
  layers, and nothing below imports it; the UI and the app's models import only
  its `models.dart` (models and exceptions); `testing.dart` stays out of
  production code; and no `Mulo`, `mule4dummies` or `fedeveloper` in its
  `lib/`, `test/` (the fixtures included), `tool/`, `example/` or pubspec
  (all guarded).
  `LanProtocol` (version, port, DNS-SD type) sits outside the layers, like
  `AmuleEndpoints`. The two packages do not see each other: the plugin does
  not depend on `amule_lan` (its pubspec does not list it, guarded), and the
  app maps the gateway's `LanSharing` onto `amule_lan`'s
  `PairingOfferFacts`.
- **The plugin knows no default.** `AmuleEngineConfig.lanShare`
  (`AmuleLanShareConfig`: `port`, `serviceType`, `streamUploadCapKibps`) is
  filled by the app from `LanProtocol` in `lib/config/engine_config.dart`;
  `null` means the feature does not exist for this host, and the gateway
  says `available: false`. It is persisted with the rest of the config, so
  a sticky restart serves with no Dart. `NeutralEngineGateway` (the
  desktop) is never available, never pairs (`beginPairing` →
  `unavailable`).
- **Two exceptions to loopback-only**, and no more. (a) The phone's server:
  TLS 1.3, bound to the Wi-Fi IPv4 address and never the wildcard (which
  would put it on the mobile network and on VPNs too), running only when
  sharing is on, the service is in the foreground (on the iPhone: the app,
  or the keep-alive holding it) and the Wi-Fi is a known
  network (§5.1); on the iPhone that is the Swift front, and the Dart
  server behind it binds the loopback. (b) The client's pairing listener
  (`PairingListenerService`): plain HTTP on the private addresses of its
  interfaces, one route, an HMAC-checked announce, open for at most 120 s
  and only while its QR is shown. Everything else — amuleapi, the preview
  server, the mpv proxy — stays on `InternetAddress.loopbackIPv4`, never a
  literal. Guarded on both sides: in Dart every `HttpServer`/`ServerSocket`
  bind outside the listener's file names `InternetAddress.loopbackIPv4` (or
  `IPv6`) and is not a tear-off, while the listener's file is exempt as a
  whole — that it binds only private addresses is held by its own code
  (`pairingHosts`) and tests, not by the guard; in Kotlin a `ServerSocket` of
  any kind lives only in `AmuleLanServer.kt`, with `enabledProtocols` set to
  TLS 1.3 alone (Conscrypt's `SSLContext.getInstance("TLSv1.3")` still
  enables 1.2) and no wildcard bind; in Swift an `NWListener` (or a
  `bind`/`listen`) lives only in `AmuleLanFront.swift`, with TLS 1.3 as
  both minimum and maximum, `requiredInterfaceType = .wifi` and a
  `requiredLocalEndpoint` on the Wi-Fi address, never the wildcard.
- **Pairing is by QR, and only by QR.** The desktop opens the listener and
  shows `<Env.pairingScheme>://lan/pair?v=1&h=…&p=…&s=…&n=…`, with a 128-bit
  secret `S`; the phone reads it with the **system camera**, which hands the
  link to the app (no camera library, no camera permission; the desktop has
  no camera to scan with). The link **never pairs by itself** — any page or
  app can fire it — it opens `/pair/confirm` with the client's name and
  address, and the decision (`decidePairingOffer`, pure) refuses a link
  outside the phone's Wi-Fi prefix; on a network that is not yet known the
  screen says so prominently. «Abbina» sends the announce (the phone's
  address, port, certificate fingerprint and name, MAC'd with `S`) over
  plain HTTP; the client pins that fingerprint and claims over TLS with a
  proof from `S`, and gets the token. `S` never crosses the network: a LAN
  attacker without it can neither get its certificate pinned nor claim the
  token (§6.7). `PairingOfferService` holds the offer and its 120 s timer;
  the same `S` twice is one offer, a different one replaces it.
- **The pinned client.** `PinnedHttpClientFactory`, the one place outside
  the desktop daemon that builds a `dart:io` `HttpClient` (guarded), with
  `SecurityContext(withTrustedRoots: false)` (guarded): validation always
  fails, and `badCertificateCallback` accepts only the pinned SHA-256 of the
  certificate, compared in constant time and never tied to a host;
  `findProxy` is direct. One client per paired phone, from the factory
  `bootstrap()` injects. A certificate that does not match means «not my
  phone»: the token is never sent to it, and nothing re-pairs silently. A
  phone that changed address is found again by its last address, then by an
  mDNS browse of `LanProtocol.serviceType` (IPv4 A records only), each
  address tried with the pinned client (`PhoneDiscoveryService`, on demand).
- **Known networks are a convenience filter, not a security boundary.** The
  phone shares only on Wi-Fi networks where a QR pairing completed;
  elsewhere the reason is `unknownNetwork` and the app says so. A network is
  recognised by a SHA-256 of its addressing (prefix, gateway, DHCP, DNS,
  domains, from `LinkProperties`: no location permission), and ISP routers'
  defaults collide — on a friend's network with the same router sharing
  turns on: an mDNS record, and a TLS port answering `401`. The token is the
  boundary.
- **«Ferma» stops everything.** «Ferma» stops `amuled` and home sharing
  (`sharing_wanted` written false), and the service goes; it is never
  sticky, and «Avvia» does not bring sharing back. To share with the engine
  stopped the person turns sharing on again in Settings, which goes through
  `ACTION_SERVE` (serve-only), never the engine's start path; a sticky
  restart then serves only and never starts `amuled` (`decideStartCommand`,
  §5.2). The notification then says the phone is only sharing (while
  something plays it shows the playback instead), and offers «Smetti di
  condividere».
- **The upload is lowered while streaming.** `amuled`'s uploads compete for
  the phone's Wi-Fi: when the streams go from 0 to 1, Kotlin writes a record
  in `noBackupFilesDir` and then `PATCH`es the upload to
  `streamUploadCapKibps` (100 KiB/s, which matches no speed profile); 60 s
  after the last stream, or at the next engine start, it puts the old value
  back **only if** the limits are still the ones it wrote — a profile the
  person picked meanwhile stays (`decideUpload`, pure). A restore that
  fails (limits unreadable, the `PATCH` refused, the login limiter's `429`)
  is tried once more, at the end of the login block and never sooner than
  60 s (`uploadRestoreRetryDelayMs`, pure); after that, the next engine
  start. The settings row says so (`LanSharing.uploadLowered`).
- **A third amuleapi client.** `AmuleApiSession.kt`, beside the app's and
  the MCP server's: its own token, over `rawHttpExchange`, logged in with
  `AmuleSecretStore`'s password only once amuleapi applied it, and no login
  at all after a refused one (`401`/`403`, `loginOutcomeOf`; a `5xx` is
  retried at the next occasion, a `429` once its `Retry-After` has passed,
  or 300 s without one, `loginBlockedUntilMs`) until `amuled` restarts (the
  login limiter is per address, and Dart shares it). One token, its lock held only
  around the token and never across an HTTP exchange, shared by the upload
  policy and the notification's speeds (`AmuleTransferStats.kt`: `/status`
  and `/downloads` every 5 s, only with the engine running, the screen on
  and notifications enabled, `transferPollWanted`; the notification shows
  ↓/↑ and the active downloads, keeps the last count without the speeds
  when reading stops for the screen, and through up to two failed reads in
  a row (`transferSampleAfterRead`) — while something plays it shows the
  playback instead, with the speeds line kept while downloading and no
  count — and is re-posted only when its text changes).
- **Playback on the desktop.** `PhonePlaybackController` opens a
  `LanStreamProxy` — one session, a port chosen by the system, a 128-bit
  token in the path compared in constant time — which relays `Range`,
  `206`, `416` and `Content-Range` verbatim to the pinned client; mpv reads
  `http://127.0.0.1…`, and `mpvOptionsFor` stays as it is (mpv's own TLS
  could not pin a fingerprint anyway). Each session runs in an **isolate of
  its own**, which builds its own client with `PinnedHttpClientFactory` from
  the phone's endpoint (pin, host, port, token, connection timeout — the
  tokens cross by message only) and binds its own loopback server; `stop`
  closes server, relays and client and the isolate exits (killed after 5 s
  if not). On Android the UI isolate runs on the main thread, and on the TV
  the spinner over the player's platform view starved the proxy to ~380 KiB/s:
  18–26 s to the first frame (2026-12-06, `docs/vendor/android_lan_server.md`).
- **Stopping a playback from the phone.** The phone knows which client
  plays which file from its server's open streams (`onStreamsChanged`,
  `(clientId, fileId)` facts), shown for 10 s more after the last one
  closes (`lanPlaybacksOf`, `LAN_PLAYBACK_LINGER_MS`, pure, in
  `AmuleLanPlaybacks.kt`): mpv reconnects at every seek, and the banner
  would flicker. A client streaming another file has no tail: one device
  switching file is one playback, not two. They reach the app as `EngineGateway.lanPlaybacks`, drawn
  by `LanPlaybackBanner` above the home's tabs, and the service
  notification, which while something plays is about the playback alone:
  the title «In riproduzione su {device}» (or «su {n} dispositivi», one
  line per playback), the file under it, the sharing line and the idle
  state line dropped, the speeds and a state the person must act on kept
  (`PLAYBACK_KEEPS_BODY`) — private, with a public version that names no
  file and no device, and no action.
  «Interrompi» (`stopLanPlayback`) blocks that client and closes its
  streams; the phone answers its content requests with `409
  playback_stopped` until it lists the files again or the service restarts
  (`lanBlockedAfter`, in memory, no timer). The client stays paired; its
  proxy recognises the code, and the player stops and says so (protocol
  §10).
- **By capability, never by platform.** «Condividi in casa» shows where
  `lanSharing.available`; «Sul telefono» where `bootstrap()` built the
  `PairedPhonesService`, i.e. where the gateway says this device is a client,
  `EngineGateway.lanClientAvailable` (the desktop's; a phone is never one,
  the iPhone included, which serves;
  `bootstrap()`'s condition guarded). Its stub is
  nullable, `PairedPhonesService?`, overridden with `null` elsewhere: the
  stub is the capability (see *Dependency Injection*). On the phone the
  client pieces — the paired-phone repository, the pinned client factory,
  discovery, the pairing and playback factories — are not built at all: the
  factory stubs are overridden with ones that throw, and they stay
  unreachable because `createRouter(phoneClient: false)` redirects every
  `/phones/…` route to `/`, an explicit intent included.
- **For tests only**, like `testGateway`: `PairingListenerService` takes
  `testPhoneHost`, which sends the claim to a test address instead of the
  announced one (`dart:io`'s TLS does not go through `IOOverrides`). No
  production code passes either (guarded).

**Accepted risks.** Whoever sees the QR during its 120 s and is active on
the LAN can win the claim (ARP spoofing the announce): the phone then holds
a token under the client's name, the real client fails visibly, and the
entry is revoked from the phone's list — so the QR is a credential, shown
only on the person's own screen. A malicious link reaches only the
confirmation screen, and the person's tap is the guard, stated as such. A
network-id collision turns sharing on where it should be paused. The
certificate on port 4714 is a stable identifier, as any TLS server's is. A
`200` lost on the way leaves an orphan entry on the phone. An unlocked phone
in someone else's hands and a compromised paired client are out of scope.
The desktop decodes the phone's files in-process, as the preview does (see
*The preview*). On the iPhone another app on the phone can connect to the
loopback server and hold the slots kept for the relay's first line (eight,
2 s each): it cannot pass the secret, so it delays the paired devices'
connections and reaches nothing.

Tried on devices on 2026-11-16 (§15; a Galaxy A15 on Android 14, a Pixel 10
Pro on Android 17, the app at target 36, a Mac as client): the camera's link
delivered as `/pair?…`, Conscrypt's TLS 1.3 server with the keystore key
(1.2 refused), the NSD record, the 60 s upload restore, known networks, and
no local-network permission needed at target 36 — see
`docs/vendor/android_lan_server.md`; on the Mac, a claim made while the
Local Network prompt is unanswered fails, so the client retries the claim's
connection failures for up to 20 s (`claimRetryBudget`; a wrong certificate
or a refusal is not retried — `docs/vendor/macos_local_network.md`). Still
open: `multicast_dns` finding a phone from inside the app after an address
change, whether 100 KiB/s is the right cap, the two-stream limit under rapid
seeks, and Windows' firewall on a «Public» network.

#### Platforms

The app is **multiplatform by design, on Android, macOS and Windows today**
(Windows without some of macOS's desktop pieces, see below), and on **iOS in
progress** (below: a self-install, not released). On Android a Kotlin
foreground service runs the engine (`amuled` + `amuleapi`) and the app talks to
`amuleapi` on `127.0.0.1:4713` (`AmuleEndpoints`). The desktop (macOS, Linux, Windows) runs the same
two binaries as a sidecar: `DesktopDaemonService` starts `amuled` and
`amuleapi` from the app bundle, where the build puts them (macOS also needs
`libs/`) from the per-user cache `engine_binaries.sh` fills — behind `NeutralEngineGateway`, with its per-install secrets in
`flutter_secure_storage`. Only the bundle is searched: the old development
fallback to the project's `bin/` is gone, because the plugin cannot know the
app's checkout. Everything above the gateway does not know which one it is
on, and a guard keeps it that way: one question about the platform, in the
plugin's `AmuleEngine.start`, plus the desktop service's own (and, in its own
process, the MCP server's composition root).

On the desktop `amuled` writes the finished files where Android's does: into
a folder of its own, the data folder's `Incoming`, next to `Temp`
(`desktopIncomingDirPath`). **Never into a folder of the person's**: aMule
always shares `IncomingDir` (`SharedFileList.cpp`, aMule 3.2.0), and when it
was `~/Downloads/Mulo` anything the person dropped there by hand was
published on eD2k and Kad. `withIncomingDir` writes it into `[eMule]
IncomingDir=` of `amule.conf` at **every** start, like `[AmuleApi] Path=` and
the ports (`withPorts`: `Port`, `UDPPort`, `ECPort`, `HttpPort`, each in its
own section), because a file written before — or rewritten by `amuled` on
exit — keeps the old one; that is also what moved development installs back
from `~/Downloads/Mulo` (the files already there stay, and are simply no
longer shared: the app was never released, so nothing migrates them).

Where the person looks for them is a **copy**, as on Android: the user's
Downloads folder (`~/Downloads` on macOS, `XDG_DOWNLOAD_DIR` from
`user-dirs.dirs` or `~/Downloads` on Linux, `%USERPROFILE%\Downloads` on
Windows) plus `export.folderName` — `~/Downloads/Mulo` for this app
(`desktopDownloadsDir`, `desktopExportDirPath`, pure, tested). An independent
copy that costs no space where the disk allows it: `desktopCopyCommands`
(pure) picks `/bin/cp -c` on macOS (an APFS clone; across volumes or on HFS+
macOS's `cp` copies by itself, tried on 2026-11-14, and Dart's `File.copy`
follows if it fails), `/bin/cp --reflink=auto` on Linux (Dart's copy
follows, for a `cp` that is missing or lacks the option), Dart's copy on
Windows; `copyDesktopFile`, its shell, sits beside it, and kills a `cp` still
running when the app quits (`AmuleEngine.shutdown` → `stopCopies`): left
alone it would go on writing after the app is gone. Never a hard link
(editing the copy would change the file the engine shares) nor a symlink.
`DesktopExporter` (`desktop_exports.dart`), owned by `NeutralEngineGateway`,
does it at every downloads read (`AmuleEngine.start` wires it, so the first
read after a start copies what finished while the app was closed): the files
the engine lists as completed, looked up by name in `Incoming` (the name must
stay a name, `desktopFinishedFilePath`, and the size must match; a file not
there yet is looked at again on the next read, not skipped for the session —
an adopted `amuled` may write elsewhere until its `IncomingDir` is known, and
the exporter's `incomingDirPath` follows every `DesktopFolders` it is
handed), copied under a hidden name (`.amule-copy-<hash>`) and published
under a free name (`desktopExportName`: `name (1).ext`, case-insensitive,
leading dots dropped — Android's `uniqueChildName` and `exportDisplayName`),
never over a file of the person's: the name is reserved by creating it
empty and exclusively (`createDesktopExportFile`, which moves to the next
name if the person took it after the folder was listed), and the copy is
renamed over that reservation. Before the first copy into a folder in a
session the exporter deletes our own leftovers there (`isDesktopCopyLeftover`:
`.amule-copy-<hex>` and the write probe, nothing else) and probes it for
writing; a folder that fails is reported to the gateway, which sends the
copies to the default folder (kind `unavailable`) or leaves them in
`Incoming` (`fallback`). On macOS each copy is marked as downloaded before it
gets its name — `com.apple.quarantine`, `0081;<hex time>;;`, the flags
Chrome writes and no agent name, which the plugin may not carry
(`desktopQuarantineCommand`, pure; `quarantineDesktopFile`, its shell):
without it a `.zip` opened with «Apri» would extract an `.app` Gatekeeper
never checks (tried on 2026-11-14: `ditto -x -k` propagates the attribute
to what it extracts, and nothing without it). «Apri» on the engine's own
file, when there is no copy, marks it first too; a failure to mark is
logged, never fatal. **Once per file**: a ledger in the data folder,
`.exported_to_downloads.json` (JSON, because a name from the network can hold
a newline; written whole and renamed), keyed like Android's by name, size and
modification time. The entry is saved **pending** before the name is
reserved (`createDesktopExportFile`'s `reserve`, again for each name it moves
on to) and closed after the copy takes it: a ledger that cannot be saved
leaves no copy and no reserved name behind (the file is copied, with its own
name, at the next start), and a pending entry found at start is closed if the
copy is there with its size, dropped otherwise (`settleDesktopExportEntry`) —
deleting the empty reserved name with it when that is all there is
(`isDesktopReservedPlaceholder`), so an exit between the reservation and the
rename leaves no empty file with the film's name. A copy the person deletes is **not** made again — unlike
Android, which re-copies at most once an hour because there the X is the way
to free space; on the desktop deleting it in the Finder is deliberate, and the
original is still in `Incoming`. An unreadable ledger copies nothing rather
than everything again as `name (1)`, and the settings row says so
(`SaveFolder.copiesHalted`); a failed copy is retried at the next start, not
at every read — but first the folder is probed again: one that no longer
takes writes (an external disk unplugged mid-session) is reported to the
gateway like a folder that fails its first probe, and the file is copied to
the folder that replaces it. Listing the folder before the rename is bounded
by `desktopFolderCheckTimeout`, so a dead share cannot hold the queue. The «file finished» notification does not wait for
the copy: a click reopens the window, not the file.

The export folder is created at start if missing; if it cannot be (on macOS
the person can deny the app the Downloads folder) there are no copies for
that run and the files stay in `Incoming` — and the app says so:
`DesktopDaemonService` hands its folders to `NeutralEngineGateway`
(`onFolders`, a `DesktopFolders`) twice. Before its first `await` it hands
the **expected** ones (`verified: false`: the chosen folder read from the
data folder, or the default one, not looked at on disk), so the first frame
already shows a path, with no buttons and no copies yet. Looking at the
export folder is asynchronous, with a timeout (`desktopFolderCheckTimeout`):
a dead network share does not answer, and must neither hold the first frame
nor freeze the UI isolate; one that does not answer counts as unreachable.
The verified folders follow when that is done, and the copier starts then,
from the last downloads read. No write probe at start — writing into
Documents or the Desktop can raise macOS's privacy prompt — so the exporter
probes lazily, before its first copy. The gateway's `SaveFolder` has the
export folder's `path`, or `Incoming`'s with the kind `fallback`; the settings row shows the path
instead of Android's «Internal storage > Download > Mulo», read-only, and a
warning under it while the fallback is in use. With `export: null` the row
shows `Incoming`, kind `downloads`: a choice, not a fallback. On macOS the
first creation asks the person, once, to let «Mulo.» access the Downloads
folder (TCC — the app is not sandboxed, so the prompt is the system's, not an
entitlement).

The person can **choose another folder for the copies**, as on Android, and
the choice is about the copies only: `IncomingDir` stays private whatever is
chosen, because amuled shares it. The picker is native UI and the plugin draws
nothing, so the app injects it: `AmuleEngine.start(chooseDesktopFolder:)`,
which `bootstrap()` fills with `DesktopShellGateway.chooseFolder` (an
`NSOpenPanel`, folders only, «New Folder» allowed; a runner that does not
answer counts as a cancel). Without it `SaveFolder.canChoose` is false and the
row offers nothing — the capability travels in the `SaveFolder`, so the UI asks
no platform question. `NeutralEngineGateway.chooseSaveFolder` accepts a folder
only if `desktopChosenExportDirUsable` says so: absolute, outside the engine's
data folder after resolving links (`desktopExportDirAllowed`, pure — inside it
sits the shared `Incoming`; macOS's `/System/Volumes/Data` firmlink prefix,
which resolving links does not remove, is stripped before comparing), already
existing, and writable by a probe write — asynchronous, with the timeout;
a refusal is `false` (the «Non posso usare questa cartella» snackbar),
cancelling is `true` and changes nothing. The choice is remembered in the data
folder, `.export_folder` (the path, written whole and renamed), read at start
by `DesktopDaemonService` and resolved by `resolveDesktopExportDir`: the chosen
folder if usable, otherwise the default one (created), otherwise none. A chosen
folder is **never created**: one on an unplugged disk, recreated, would land on
the Mac's own disk under `/Volumes`. When it cannot be used the copies go to
the default folder and the row says so — kind `unavailable`, Android's «Non
trovo più la cartella che hai scelto» — and the gateway checks again on every
`refresh` (the app coming back, probing for writing too), so a disk plugged
in again is used again. «Ripristina» forgets the file and goes back to the
default folder; it is offered only when there is a choice to forget
(`SaveFolder.canReset`) — the desktop fallback without a choice has none. A change
applies to the copies to come: the copies already made stay where they are,
are not made again in the new folder, and the ledger records each copy's
folder (`folder`), so «Apri» and «Mostra nella cartella» still find them.
One `DesktopExporter` lives as long as the gateway and only its
`exportDirPath` and `incomingDirPath` change: two exporters on one ledger
would overwrite each other's entries. With no sandbox the folder picked in the panel needs no
security-scoped bookmark to be reached again at the next start; a folder in
Documents, Desktop or on a removable volume may still get macOS's one-time
TCC prompt at the first copy. An `amuled` adopted at start keeps the `IncomingDir` it was
started with until it restarts (read back from `amule.conf`); if that is the
export folder itself, there is nothing to copy. The preview opens the file in
the `directory` the engine's detail reports.

A finished file can be **removed from the list** on the desktop too, and as
on Android removing it deletes the engine's file and stops sharing it, while
the person's copy stays. The X is on every finished card where the files are
`FileExports.inPlace` (`offersRemove(inPlace:)`: no phases to wait for). The
copy is checked at the tap, not before: `NeutralEngineGateway.confirmExported`
answers `confirmed` when the ledger has a copy **of that original** — matched
by its signature, the `Incoming` file's modification time included
(`desktopExportedCopy` with `modifiedMs`), so another file with the same name
and size copied earlier confirms nothing — that is there with the download's
size and is not the original itself (`desktopCopyStatus`, pure), and `noCopy`
otherwise — a stat, not Android's byte compare. With a copy the
question is Android's («Il file resta nella cartella di salvataggio»); with
`noCopy` the card first asks the gateway (`FileExportsNotifier.checkCopy`)
and the question says it deletes the file from the disk, because nobody will
make the copy again — the person who deleted it in the Finder usually wants
the file gone. Only then does `removeDownload(deletesOnlyCopy: true)` let
`EngineSyncService` delete without a copy (`exportRefusalOf`); a copy that
vanishes between the question and the delete is a refusal
(`ExportRefusal.noCopy`), never a silent deletion. The original must still be
in today's `Incoming`: a file the engine lists in another folder (an older
`IncomingDir`) is refused as a different file. A file deleted from the disk
by hand leaves the list on its own within about two and a half minutes at
worst: amuled stops sharing it within a minute, and `EngineSyncService`
re-reads `/shared` once a minute has passed since the last read
(`sharedReadDue`), checked at the next downloads read — at worst the 30 s
safety poll — see `docs/vendor/amule.md`.

A finished file is opened **where it is**: `NeutralEngineGateway`
exposes `FileExports.inPlace`, and the downloads card offers «Apri» (the
system's default app) and «Mostra nella cartella» (the file manager). The path
is the copy the ledger recorded, in the folder it was made in, and without one (deleted,
not made, copies off) the engine's file in `Incoming`; every name must stay a
name (`desktopFinishedFilePath`: no separator, no `..`), and the file must be
there with the download's size, or the answer is `missing`.
«Apri» is refused — the button hidden and the gateway saying `notAllowed` —
for what the system would run or install rather than show
(`desktopCanOpenFile`: Android's list plus the desktops' `.app`, `.command`,
`.pkg`, `.exe`, `.desktop`, `.AppImage`, scripts…); the folder is always
offered. Which command does it is a pure function, `desktopFileCommand`
(`open`/`open -R` on macOS, `xdg-open` on the file or its folder on Linux,
`explorer`/`explorer /select,` on Windows, whose exit code means nothing),
and `launchDesktopFile`, its shell, sits in `desktop_daemon_service.dart`
because that file is the one allowed to ask which desktop it is on. Android
has «Apri» on the copy and no «show in folder»: `showInFolder` answers
`notAllowed` there, and the button is not drawn.

On macOS closing the window does not quit the app: the red button and Cmd-W
hide it (`MainFlutterWindow.performClose`), `applicationShouldTerminateAfterLastWindowClosed`
is false, and the engine keeps working. A menu bar item (`NSStatusItem`, the
template image `StatusBarIcon`, written by `tool/brand_icons.sh` from
`tool/brand/mulo_status.svg`) offers «Mostra finestra» and «Esci»; the Dock
icon and a click on a notification reopen the window too. «Esci» is
`NSApplication.terminate`, like Cmd-Q, so it goes through Flutter's
`onExitRequested`. The runner disables App Nap for its whole life
(`beginActivity(.userInitiatedAllowingIdleSystemSleep)`): napped, the hidden
app's timers would come late by minutes, and so would a finished file's
notification. Idle sleep is the engine's call, and only while something is
downloading: `keepSystemAwake` runs `/usr/bin/caffeinate -i -w <app pid>` —
no bridge, and it ends by itself if the app dies — and kills it when nothing
is (no Linux or Windows equivalent yet). A closed lid or «Stop» still put the
Mac to sleep, and the engine with it: that is the person's choice, and not
worth fighting. When a file finishes, the runner posts a notification
(`UNUserNotificationCenter`, permission asked at launch; title from
`*.lproj/Localizable.strings`, body the file name) through the desktop shell
bridge — the text is the runner's, like Android's `strings.xml`, because the
Dart services may not localize.

The desktop sidecar does not outlive the app on a normal quit: `bootstrap.dart`
calls `AmuleEngine.shutdown()` from `onExitRequested`, which stops it, waiting up to 15 s for `amuled` to save and
exit (on Windows it is `taskkill /T /F` on the tree, with no graceful save).
At start, `desktopStartAction` decides what to do with one already running,
and it acts only on what it can prove ours — a pid from `muleLock`, or an
`amuleapi` found in the process list, whose command line is that binary with
our exact `--config-dir`: our `amuled` with today's password is adopted, one
with stale secrets is replaced (rewriting the `amuleapi` password when the
login was rejected), an orphaned `amuleapi` holding the port is stopped, and
anything else on the port is left alone. The process list is `ps` on macOS
and Linux; on Windows PowerShell's `Win32_Process` (`powershell.exe` from
`System32`, by absolute path like `ps`), whose command lines keep their
quotes and are split with Windows' own rules (`windowsCommandLineArguments`:
`amuled` launches `amuleapi` as `"--config-dir=<dir>\\"`) and compared
without case. All three were tried on the PC (2026-11-15): an app killed
hard leaves `amuled` running and the next start adopts it; one killed with
its tree leaves a `muleLock` the next start proves stale and deletes; an
`amuled` killed alone leaves an orphaned `amuleapi` that is replaced. On
Windows a stop is `taskkill /T /F` on the tree — no graceful signal exists,
so `amuled` skips its exit save. For an `amuled` this process started the
stop also deletes the `muleLock` the forced exit leaves; an adopted one's
stays until the next start proves it stale. Not covered: a SIGKILL or a crash
skips the stop, and is handled by that decision at the next start. A process
list that cannot be read, or does not answer within `processListTimeout`
(15 s: a stalled WMI never does), proves nothing — on every desktop: a
failing `ps` on macOS once let the start delete the lock, and now it is the
same as Windows without PowerShell. Then nothing is adopted or stopped, an `amuled` being stopped is
not taken for gone (the wait ends in `gaveUp`, and its `muleLock` is not
deleted under it), and a `muleLock` blocks the start until someone deletes it by hand
— its failure (`staleLock`, below) tells the person to delete that file from
the engine's data folder and reopen the app. The text names that folder but
not its path: carrying the lock's path in the failure, as `SaveFolder`
carries `path`, is still open.

A desktop engine that cannot start, or an `amuled` that exits on its own, is
not invisible: `DesktopDaemonService` reports it through `onFailure` to
`NeutralEngineGateway`, whose lifecycle goes to `failed` — missing binaries
are `missingBinaries`, its port held by another program `portInUse`, a
`muleLock` not provably ours `staleLock`, and a daemon that will not
exit, a failed `amuleapi` password write or an `amuled` exiting by itself
`gaveUp`. Only an `amuled` this process started is watched (its
`exitCode`): one adopted at start that dies later is not reported. One that
exits by itself once the start completed — not in our `stop()`, not killed
by the watchdog — is restarted (2026-11-18, amuled 3.2.0 aborting with
`mutex lock failed` while downloads were being removed, see
`docs/vendor/amule.md`): its `muleLock` is deleted (it was our child, so it
is stale) and it starts again through `ensureStarted`, without passing
through `failed` — once, on the same budget as a hang below
(`desktopUnexpectedExitAction`, pure): one automatic restart per 10
minutes, whatever the cause, and an exit or a hang inside that window
reports `gaveUp`. One that exits during its first start is reported, not
restarted. One that **hangs** is restarted too: an `amuled` alive but stuck
(2026-11-18, a SIGSEGV whose own handler crashed again: the process stayed
at 900% CPU, amuleapi exited, and the app retried «Connection refused»
forever, see `docs/vendor/amule.md`) is invisible to `exitCode`, so once the
start completed `DesktopEngineWatchdog` probes `GET /api/v1/health` every
15 s. After a first healthy answer (`200`, `ec_connected`) since the
(re)start — a slow start is the start path's business — four failed probes
in a row (a minute; counted, not timed, so a Mac asleep between two probes
is not hours of hang) with our `amuled` — started or adopted — still alive
make it a hang: one SIGTERM, so an `amuled` that still answers can save, and
5 s later SIGKILL (`taskkill /T /F` on Windows); then its `muleLock` is
deleted and it starts again through `ensureStarted` — once: a second hang
within 10 minutes (a monotonic clock) kills it the same way and reports
`gaveUp` (`desktopWatchdogAction`, pure). It stops at `stop()`, before
anything else, and `stop()` raises `_stopping` even with no daemon yet, so a
start in progress — the first or the watchdog's — does not spawn an `amuled`
that outlives the app. There is no «Riavvia» where
`nativeControlAvailable` is false, because `startEngine()` does nothing
there: the failure text tells the person to close and reopen the app (or to
reinstall it, when the binaries are missing; to close the program holding the
port first, for `portInUse`; to delete the `muleLock` first, for
`staleLock`). The texts that end in advice (`engineFailedBody`) take it from
`nativeControlAvailable`: «Riavvia» where the button exists, «close and reopen
the app» where it does not.

The macOS runner exists (`macos/`, `flutter create --platforms=macos`, bundle
id `com.fedeveloper.mule4dummies` like Android's). To run it, from `apps/mulo`:
`fvm flutter run -d macos` (or
`fvm flutter build macos --debug` and open `build/macos/Build/Products/Debug/Mulo.app`).
What `flutter create` did not do, and was done by hand:

- **The engine is copied into the bundle** by the Runner target's last build
  phase, «Bundle aMule engine», one line:
  `cd "$FLUTTER_APPLICATION_PATH" && "$FLUTTER_ROOT/bin/dart" run amule_engine:bundle_macos`.
  `bin/bundle_macos.dart` finds the plugin through the app's package config —
  the checkout here, the pub cache for a host app — and runs
  `tool/engine_binaries.sh bundle-macos` from there. It fetches the release's DMG into `~/Library/Caches/amule_engine/<version>/`
  (once: then the build is offline), and copies `bin/amuled`, `bin/amuleapi`
  into `Contents/Resources/bin` and `libs/` into `Contents/Resources/libs` (the
  binaries load `@executable_path/../libs/`). It fails the build when a binary
  is missing or `libs/` holds no `.dylib`. The bundle is the only place
  `desktopBinaryDirs` looks, so what runs is what ships. A host app that takes
  the plugin from git pastes the same line, so this build is also the test
  of the line the plugin's README gives: a guard compares the phase with the
  README's code block, whole, so the two cannot drift.
- **No App Sandbox**, in both entitlement files. The engine is a child process
  that inherits the sandbox, its config dir would move into the container, and
  `--config-dir` paths and `ps` checks would all have to follow it — for a
  front end whose whole job is starting a P2P daemon that listens on public
  ports. A Mac App Store build would need the sandbox back; distributing
  outside it (Developer ID, notarized) does not. With no sandbox the
  `network.client`/`network.server` entitlements mean nothing, so there are
  none. Guarded, together with the build phase.
- **The keychain is the login one**, not the data-protection one
  `flutter_secure_storage` uses by default: that needs the
  `keychain-access-groups` entitlement, which signs only with a team and a
  provisioning profile, and the project is signed "to run locally" (ad hoc)
  by default — in CI and in a fresh clone.
  `EngineSecretRepository` and `PairedPhoneRepository` both pass
  `usesDataProtectionKeychain: false` (guarded: without it the write fails
  on an ad-hoc signed Mac). The
  cost: the item is bound to the app's signature, and an ad-hoc signature
  changes on every rebuild, so after a rebuild macOS may ask once to let
  «Mulo.» read it. A developer with an Apple Development certificate can
  drop a gitignored `macos/Runner/Configs/Signing.local.xcconfig`
  (`DEVELOPMENT_TEAM = <team id>`, `CODE_SIGN_IDENTITY = Apple Development`),
  which `AppInfo.xcconfig` includes if present: the signature then stays the
  same across rebuilds and the prompt stops, after one last one at the switch.
- **The name**: `PRODUCT_NAME` is `Mulo` (the file, `Mulo.app`), while
  `CFBundleName` and `CFBundleDisplayName` in `Info.plist` are «Mulo.»,
  checked by the product-name guard. The icon is `AppIcon.appiconset`, written
  by `tool/brand_icons.sh`.
- **The menu speaks Italian and English**, like the app: `Base.lproj/MainMenu.xib`
  is the English, `it.lproj/MainMenu.strings` the Italian (keys are the xib's
  ObjectIDs: `ibtool --generate-strings-file` lists them), and
  `en.lproj/MainMenu.strings` is empty on purpose — it only makes English a
  language of the bundle. The project's `developmentRegion` is `it`, so a Mac
  in a third language gets the Italian menu, the same fallback as `appLocales`.
  The name appears only alone — the app menu's title and the window's; the
  items say «Informazioni», «Nascondi», «Esci» / "About", "Hide", "Quit" — and
  the product-name guard reads the xib's titles and every `MainMenu.strings`.
  The runner's other texts — the menu bar item and the notification — are in
  `it.lproj` and `en.lproj/Localizable.strings`, read with
  `NSLocalizedString`, and the `Info.plist` texts a person reads in
  `InfoPlist.strings` beside them; the same guard reads them.
- **The local network**, for home sharing: `Info.plist` has
  `NSLocalNetworkUsageDescription` (Italian, the development region;
  English in `en.lproj/InfoPlist.strings`) and `NSBonjourServices` with the
  type the phone announces, `_amule-lan._tcp` — equal to
  `LanProtocol.serviceType`, guarded: without it `multicast_dns` sees
  nothing behind macOS's Local Network permission. macOS's application
  firewall, when it is on, asks once to accept the pairing listener's
  connections; refused, the phone's announce times out and both screens say
  to check the firewall.
- **CocoaPods, next to Swift Package Manager.** The media_kit plugins
  (`media_kit_video`, `media_kit_libs_macos_video`) have no SwiftPM support, so
  Flutter integrates them through CocoaPods: `macos/Podfile` and `Podfile.lock`
  are committed, `macos/Pods/` is ignored. A macOS build therefore needs `pod`
  installed (`brew install cocoapods`), and Flutter warns on every build that
  plugins without SwiftPM support will become an error in a future version —
  that warning is media_kit's to fix.
- **The engine's quarantine is lifted by the app.** The release DMG is signed
  ad hoc, so everything copied out of it carries `com.apple.quarantine`, and
  a quarantined `amuled` is killed by Gatekeeper at `exec` (exit 137, no
  dialog): «Open Anyway» approves the app, not the binaries it spawns, which
  its seal covers as resources rather than as nested code. So before
  anything in `bin/` runs (`_ensureAdminPassword` runs `amuleapi` before
  `amuled`), `DesktopDaemonService` runs `/usr/bin/xattr -d -r -s
  com.apple.quarantine` on the bundle's own `Contents/Resources/bin` and
  `libs` (`desktopEngineUnquarantineCommand`, pure, `null` off macOS or
  outside that layout; `unquarantineDesktopEngine`, its shell, 15 s then
  killed). Only that attribute (never `-c`), only those two folders, never a
  file of the person's; by then the person has approved the app. At every
  start, since a file without the attribute is not an error. A failure is
  logged and the start goes on, reporting its own failure as before. It
  cannot work where the bundle is read-only — the app run from the mounted
  DMG, or translocated by macOS because it was not moved by the Finder —
  which is what the README's fallback is for. Not yet tried through a real
  download and «Open Anyway» (2026-11-27): from Terminal the removal works
  on a fresh quarantined copy, but once Gatekeeper has assessed the bundle
  macOS's App Management protection refuses it (`Operation not permitted`),
  and whether it lets the app's own child `xattr` through is still open.
- **Not release-ready yet.** A Developer ID / notarized build will need each
  bundled binary and dylib re-signed (`--options runtime --timestamp`), and
  Apple expects helpers under `Contents/MacOS`, `Helpers` or `Frameworks`
  rather than `Resources`. Not done: a release task.

The Windows runner exists too (`windows/`, `flutter create
--platforms=windows`, bundle `Mulo.exe`). To build it: `fvm flutter build
windows --debug`, from `apps/mulo`, on a Windows PC with Visual Studio's C++ desktop workload and
Git for Windows (which Flutter needs anyway). The engine runs: started,
`GET /api/v1/health` reporting `ec_connected`, and stopped with the app,
leaving no `amuled` or `amuleapi` behind, tried on the PC on 2026-11-15. What
`flutter create` did not do, and was done by hand:

- **The engine is copied next to the executable** by an `install(CODE …)`
  block at the end of `windows/CMakeLists.txt`, the last step of every
  Windows build: it runs `dart run amule_engine:bundle_windows <exe dir>`
  (with the SDK's `dart.exe`: `dart.bat` goes through cmd, which reads
  `/Users` in `C:/Users/...` as an option), and `bin/bundle_windows.dart` runs
  `tool/engine_binaries.sh bundle-windows` with the `bash` of Git for Windows,
  found from `git --exec-path` — never the first `bash` on the `PATH`, often
  WSL's. Bash and not a Dart port of the script: download, SHA-256 and cache
  stay in one implementation for every desktop. It copies `amuled.exe`,
  `amuleapi.exe`, their DLLs and `ca-bundle.crt` into `bin\` next to
  `Mulo.exe` — the second of `desktopBinaryDirs`, and a folder of their own
  because Windows loads an `.exe`'s DLLs from its folder, and the same names
  (`zlib1.dll`…) next to the app could be a plugin's. Only changed files are
  copied: Windows does not let a running `.exe` be overwritten, and an adopted
  `amuled` runs from there. The block is the one the plugin's README gives
  host apps, compared whole by a guard, like the Xcode phase.
- **Paths in `amule.conf` have their backslashes doubled** (`amuleConfPath`):
  `amuled` reads the file with `wxFileConfig`, for which `\` is an escape, and
  a plain `C:\Users\...\Incoming` became `C:sers...ncoming` — no
  `Incoming`, and no `amuleapi` started (tried on the PC).
- **The folder picker** is the runner's (`windows/runner/desktop_shell.cpp`:
  an `IFileOpenDialog` with `FOS_PICKFOLDERS`, registered in
  `flutter_window.cpp`), so «Cambia» is a real choice and no platform question
  is needed in `bootstrap.dart`. `notifyDownloadFinished` answers
  `unimplemented`, which the gateway logs. Built, not yet clicked through on
  the PC: the first start's firewall prompt (below) was still open and holds
  the input.
- **Windows Defender Firewall** asks, at the first start of a new `amuled.exe`
  path, whether «aMule eDonkey/Kademlia client» may accept connections. That
  is the person's choice and the app does not make it; a refusal leaves peers
  unable to connect in. It asks again for `Mulo.exe` at the first pairing
  listener, and on a network marked **Public** («pubblica») inbound
  connections stay blocked even when the app is allowed: the phone's
  announce times out, and both screens tell the person to allow the app and
  make the network private.
- **Closing hides the window**, as on macOS: the X, Alt+F4 and the
  taskbar's «Close window» send `WM_CLOSE` with `wparam` 0, which
  `FlutterWindow::MessageHandler` turns into `SW_HIDE` before Flutter sees
  it, and the engine keeps working. A notification-area icon
  (`runner/tray_icon.cpp`, `app_icon.ico`, the window's title, «Mulo.», as
  its tooltip) brings the window back on a click and offers «Mostra
  finestra» and «Esci» on a right click — the macOS menu bar item's
  `statusMenu.*` texts, Italian unless the system UI language is English
  (guarded against the macOS `Localizable.strings`). «Esci» posts a
  `WM_CLOSE` whose `wparam` is `kQuitRequest`: it reaches Flutter's
  lifecycle manager, which asks the framework (`onExitRequested`, the
  engine's stop) and re-posts the same message once the answer is `exit`,
  so the window then closes as the X used to. An «Esci» in the first
  seconds after launch, before Dart listens on `flutter/platform`, closes
  without `onExitRequested`, as the X did before; the next start adopts the
  engine. The icon belongs to the app's
  window and no second window is created: the lifecycle manager asks the
  framework only when the window closing is the process's last top-level
  one. At logoff or shutdown no `WM_CLOSE` arrives: `WM_ENDSESSION` posts
  the same request and runs the messages until the window is gone, for up
  to 5 s, before Windows ends the process. The icon goes with the window,
  and comes back when Explorer restarts (`TaskbarCreated`). Clicked through on the PC on 2026-12-06: the X
  hides, the icon reopens, the menu, a second launch, an Explorer restart,
  «Esci» stopping the engine.
- **One process per session**: `main.cpp` holds a named mutex,
  `Local\com.fedeveloper.mule4dummies.SingleInstance`; a second launch
  broadcasts a registered message that brings the running app's window up,
  and exits — without the broadcast when it asks not to be seen
  (`SW_SHOWMINNOACTIVE`, the MCP server's launch, and the other minimized
  or hidden show commands). A relaunch while the first instance has no
  window yet, or is quitting, can be swallowed. Without it a hidden window meant a second
  `Mulo.exe` and a second engine at the next launch from the Start menu.

- **The name**: `BINARY_NAME` is `Mulo` (`Mulo.exe`, `windows/CMakeLists.txt`),
  like macOS's `PRODUCT_NAME`; `FileDescription` and `ProductName` in
  `runner/Runner.rc` and the window title in `runner/main.cpp` — which on
  Windows does not come from `MaterialApp` — are «Mulo.», checked by the
  product-name guard. `LegalCopyright`, like macOS's `PRODUCT_COPYRIGHT`,
  names the holder the packages' `LICENSE` files name, and the GPL — not «All rights
  reserved», which the licence contradicts; `CompanyName` stays the reverse
  domain, because it names the secrets folder (see *Persistence*).
- **The icon** is `runner/resources/app_icon.ico`, written by
  `tool/brand_icons.sh` (the tile on the whole canvas, one PNG per size).
- **media_kit**: `media_kit_libs_windows_video` pinned in the app's pubspec,
  like the other carriers.
- **The installer** (`windows/installer/mulo.iss`, Inno Setup, built only by
  `release.yml`; the zip stays, portable, with the same files). Per user, into
  `%LOCALAPPDATA%\Programs\Mulo`, with no UAC prompt: nothing is written next
  to `Mulo.exe` at run time (the engine's data is `%APPDATA%\Mulo\amule`,
  the secrets `%APPDATA%\com.fedeveloper\Mulo`, the copies
  `Downloads\Mulo`), so a Program Files install would work too, and is not
  offered. A fixed `AppId`, so a new version replaces the old in place. The
  Start menu shortcut is `Mulo` — a Windows file name cannot end with a dot —
  and a desktop one is an unchecked task. «Mulo.» stands alone only in the
  Apps list (`UninstallDisplayName`); `AppName` and `AppVerName` are `Mulo`,
  because Inno's stock texts put them mid-sentence («This will install
  [name/ver]…», «Launch %1»). There is no folder page (`DisableDirPage=yes`):
  `[InstallDelete]` empties the install folder before the copy, so a file a
  newer version stops shipping does not stay behind, and that is safe only
  because the folder is always the default or the previous install's, never
  one the person picked. A `/DIR=` on the command line could still name one:
  `PrepareToInstall` refuses it (exit code 7 when silent) when it is neither
  `{autopf}\Mulo` nor the folder recorded under this `AppId`'s uninstall key
  and already holds files — by reading only: no `[Code]` deletes anything,
  and there is no `[UninstallDelete]` nor `PrivilegesRequiredOverridesAllowed`
  (which would let `/ALLUSERS` make it an administrator's install). The wizard
  shows the GPL from a `LICENSE.txt` copy made outside the staged folder
  (Inno reads a `.txt` or `.rtf`), so the zip and the installer still ship
  the same `LICENSE`. The uninstaller removes only what
  it installed: all three data folders stay. Before installing or
  uninstalling, its `[Code]` looks for processes run from the install folder
  (WMI, by path): while `Mulo.exe` runs it asks the person to quit it, and
  then ends any `amuled.exe`/`amuleapi.exe` left from there with `taskkill
  /T /F`, the app's own stop on Windows; Restart Manager is off
  (`CloseApplications=no`), as it cannot close a windowless engine and
  its docs describe it for Setup only. Unsigned, like the zip. Run on the PC silently on 2026-12-06
  (install, update in place, the `/DIR=` refusal, a running app, uninstall);
  the wizard itself not yet clicked through.

Still open, each a step of its own: the finished-file notification; idle sleep
is not held off while downloading (`keepSystemAwake` is macOS only); the Mark
of the Web on copies (`desktopQuarantineCommand` does macOS only); a graceful
stop of `amuled`; the window title is not localized (it is the name alone, as
on macOS); and a signed release. The engine's secrets
(`flutter_secure_storage`) work: written at the first start, and the login
with them accepted. They are not in the Credential Manager: the Windows plugin
keeps them in a DPAPI-encrypted file in the app's data folder (see
`docs/vendor/flutter_secure_storage_windows.md`).

Linux has no folder yet. Adding one is
`flutter create --platforms=linux .` in `apps/mulo`, and then: `libsecret` on Linux
for the keychain `flutter_secure_storage` writes to, and a packaging step that
copies into the bundle the `bin/` that `engine_binaries.sh fetch linux-x64` (or
`linux-arm64`) prints — without it the desktop build starts and the
engine never does. And pin the platform's media_kit carrier
(`media_kit_libs_linux`) to an exact version in
the app's pubspec, like Android's, macOS's and Windows's (see *Stack*, the media line): the guard
derives the carriers from `pubspec.lock` and the runner folders present, so it
goes red the moment the folder appears. Every sentence here that names `AndroidManifest.xml` has a
twin to check on each new platform (on macOS: the launcher label →
`Info.plist`, `INTERNET` → nothing, as there is no sandbox; on Windows: the
launcher label → `Runner.rc` and the window title in `main.cpp`, `INTERNET` →
nothing, a desktop Win32 app declares no capabilities; deep links → none, as
on macOS no route is registered outside Dart: Android's one deep link, the
pairing link, is the phone's, and a desktop never receives one; on iOS: the
launcher label → `Info.plist`'s `CFBundleDisplayName`, `INTERNET` → nothing,
deep links → `CFBundleURLTypes` with the pairing scheme alone (the
Camera hands the QR's link to the app through it),
`minSdk` → `IPHONEOS_DEPLOYMENT_TARGET`).

**iOS** (phase 3 of `docs/plans/ios.md`; the engine's side is *The iOS
side*). The runner is `ios/`, from `flutter create --platforms=ios`, bundle
`Mulo.app`, bundle id `com.fedeveloper.mule4dummies` like Android's and
macOS's. To run it, from `apps/mulo`, after
`packages/amule_engine/tool/engine_ios.sh install-local` (the engine's
release does not exist yet): `AMULE_ENGINE_IOS_LOCAL=1 fvm flutter run`. What
`flutter create` did not do, and was done by hand:

- **`ios/Flutter/AppInfo.xcconfig`** holds the Runner's own settings, included
  by `Debug.xcconfig` and `Release.xcconfig`: `PRODUCT_NAME` `Mulo`, the
  bundle id, `IPHONEOS_DEPLOYMENT_TARGET` **26.0** written there only (the
  project file has none; the Podfile's `platform :ios` says the same), and
  `EXCLUDED_ARCHS[sdk=iphonesimulator*] = x86_64`, since the engine's
  frameworks have an arm64 Simulator slice only (all guarded).
- **No team committed**: `flutter create` wrote the first one in the
  keychain into the project file, and it was removed. AppInfo ends with
  `#include? "Signing.local.xcconfig"`, git-ignored, where a developer puts
  `DEVELOPMENT_TEAM` (and, for a free team with no App ID left, another
  `PRODUCT_BUNDLE_IDENTIFIER`) (guarded). The Simulator and `flutter build
  ios --no-codesign` need none.
- **The UIScene lifecycle** (`SceneDelegate`, `UIApplicationSceneManifest`):
  without it phase 0's host app trapped at launch on iOS 27.2 (guarded).
- **The name**: `CFBundleDisplayName` and `CFBundleName` «Mulo.», read by the
  product-name guard with `PRODUCT_NAME`; the icon is
  `AppIcon.appiconset`, one 1024 px image written by `tool/brand_icons.sh`.
- **Texts in Italian and English**: `developmentRegion` `it`,
  `it.lproj`/`en.lproj/InfoPlist.strings`, as on macOS. The one text today is
  `NSLocalNetworkUsageDescription`: the engine's NAT-PMP/PCP request to the
  router, and home sharing's listener and Bonjour record, raise the Local
  Network prompt (guarded in both languages, and read
  by the product-name guard).
- **Only what is needed** in `Info.plist`: `NSBonjourServices` with
  `LanProtocol.serviceType` alone, without which iOS refuses the record, and
  `CFBundleURLTypes` with the pairing scheme alone (both guarded, present
  and exact); the file sharing keys of the exports (phase 5).
  `UIBackgroundModes` is `audio` alone, for the
  keep-alive (guarded: no `processing`, `location`, `voip` or `fetch`).
- **No entitlement a free team cannot sign** — App Groups, push, keychain
  groups, network extensions, multicast, associated domains — in the project
  file or any `.entitlements` (guarded): the app is installed with a free team
  or SideStore.
- **CocoaPods next to SwiftPM**, as on macOS: media_kit's iOS plugins have no
  SwiftPM support (`Podfile` and `Podfile.lock` committed, `Pods/` ignored).
  `media_kit_libs_ios_video` is pinned exactly; the preview plays on the
  Simulator.
- The notifications are not there yet: the gateway says so.

Android runs at `minSdk 29` and **arm64 only**, and neither is a default left
alone: below Android 10 `Process.isAlive`/`waitFor(timeout)` crash the runner on
API 24-25 and `MediaStore.Downloads` does not exist; and the engine exists only
as a static arm64 binary, so an APK for another ABI would install and then have
nothing to start (`android/app/build.gradle.kts` says the same next to each).
The target SDK is Flutter's (36 today), and that matters for home sharing:
from target 37 Android enforces its local-network protection, and the phone
will need `ACCESS_LOCAL_NETWORK` (a runtime permission, `NEARBY_DEVICES`
group) for its listener, its NSD registration and the pairing announce.
Below 37 the access is granted with `INTERNET`, and the app must not declare
or request it (§4.3). Raising the target is that change too — the note sits
next to `targetSdk`.

The plugin brings the rest of the Android side through manifest merging and its
own Gradle module: the permissions, the service
(`amule.engine.AmuleForegroundService`, `specialUse`), the `VIEW` query, the
`server.met`/`nodes.dat` assets and the engine binaries as `jniLibs`, which
`fetchAmuleBinaries<Variant>` downloads into `~/.gradle/caches/amule_engine/`,
verifies, patches and registers as the variant's generated `jniLibs` (so a build
fails there, rather than producing an APK with nothing to start). What stays in the app is what only the app can
decide: `minSdk 29`, the `arm64-v8a` `abiFilters`, and `useLegacyPackaging`
(packaging is the application's call, and without it the binaries are not
extracted as executables).

A release build is signed from `android/key.properties` (not committed;
`docs/development.md` says how to make it) and **fails** without it rather than falling back
to the debug key: a debug-signed release installs and runs, but the store
rejects it and no properly signed update can ever replace it on a phone.

Do not mix layer responsibilities.

`lib/utils/` is still empty, and so is `lib/repositories/` again; a guard
declares them: the guards that read them run on zero files without a word.
The day one fills, that guard goes red, and the layer's own guards get their
non-empty check — as `lib/widgets/` did when the technical details screen
became the second screen to use the status pill and the engine labels, and
`lib/repositories/` did when the paired phones arrived (it had emptied when
the desktop secrets moved to the plugin, and emptied again when the paired
phones moved to `mulo_shared`, where the repository guard counts them).

---

### Dependency Injection

Services are constructed once in `lib/bootstrap.dart` — the engine's inside
`AmuleEngine.start`, which it calls — and injected into Riverpod with
`ProviderScope(overrides: ...)`. A DI provider is a stub that throws until
it is overridden:

```dart
@Riverpod(keepAlive: true)
FooService fooService(Ref ref) =>
    throw UnimplementedError('overridden in bootstrap.dart');
```

Two ways to build a dependency, and the choice is not free:

- **bootstrap** builds anything with a lifecycle, a startup order, or that must
  exist before the first frame: services, the HTTP client with its interceptors,
  the router. The `GoRouter` holds the navigation stack, and
  it is what a service's navigation callback ends up calling: born inside a
  provider it would be out of `bootstrap()`'s reach. Nobody disposes it — it
  lives as long as the process.
- **Riverpod** builds nothing today. Every provider is either a stub that
  `bootstrap()` overrides or a notifier (or a derived value, like
  `engineReachable`) over a service's state: the client and the repository
  are built by `AmuleEngine.start`, inside the plugin, where Riverpod does not
  reach. The door stays open for a stateless leaf derived from what bootstrap
  built — for one with no lifecycle, a provider that constructs it is one
  declaration instead of two — but nothing uses it, so a provider that
  constructs something is a new decision, not the default.

What a screen opens and closes — a preview's player, a phone pairing's
listener, a phone file's proxy — is a **factory** stub
(`previewControllerFactory`, `phonePairingSessionFactory`,
`phonePlaybackFactory`): `bootstrap()` wires the real collaborators into a
closure, and the `autoDispose` notifier calls it (see *Riverpod*). And a stub
may be **nullable** when what it holds is a capability rather than a given:
`pairedPhonesService` is `PairedPhonesService?`, overridden with `null` where
this device does not act as a home sharing client, and the UI shows «Sul
telefono» only when it is not `null` — the platform question stays in the
gateway, never in the UI. Such a stub still throws until it is overridden,
like every other.

#### NEVER
- Declare a singleton with a `static instance` getter — or with no class at
  all: a top-level variable holding a collaborator
  (`final engine = EngineSyncService(...)`) is the same global (guarded, by the
  role in the type's name: `…Service`, `…Repository`, `…Gateway`, `…Client`,
  `…Interceptor`, `…Controller`, `Dio`).
- Let a service reach global state instead of receiving it through its constructor.
- Build a second HTTP client to escape the injected one — `Dio(`, `Dio.new`,
  `DioForNative(`, `dio.clone(` or `dart:io`'s `HttpClient(` (guarded). If a
  call must skip the interceptors, inject a second, explicitly-named client
  built in bootstrap. The MCP server is another process with its own
  composition root, `packages/amule_mcp/lib/src/amule_mcp.dart`: one `Dio`
  there too, and nowhere else (guarded).

Two exceptions, and only two. `DesktopDaemonService` uses `dart:io`'s
`HttpClient` for three calls that must not go through the app's `Dio`. It asks
an `amuleapi` found running whether it accepts today's password — the
question that decides whether to adopt it, which the auth interceptor would
falsify by signing in again on the `401` — and it downloads `server.met` and
`nodes.dat` from public URLs, which are not `amuleapi` and must not receive
its token. (Its watchdog's `GET /api/v1/health` probe, which needs no token,
goes the same way.) And `amule_lan`'s `PinnedHttpClientFactory`
(`src/transport/pinned_http_client.dart`) builds the clients that talk to a
paired phone: they trust no root (`withTrustedRoots: false`, guarded) and
accept only the pinned certificate, which no `Dio` of ours could do without
the same code. `bootstrap()` builds the one factory and injects it into
whoever talks to a phone (see *Home sharing*). The guard names those two
files and no other.

#### The one lookup
A `Notifier` cannot take constructor arguments — `build()` parameters become
family arguments. So exactly one line per entry point *asks* the container for
its dependency (`ref.read(fooServiceProvider)`); everything below that line is
constructor-injected. That line is the seam between Riverpod and plain Dart, and
it belongs in the notifier. If a notifier has several of them sequencing a
workflow, the workflow belongs in a service.

#### Exception
`@pragma('vm:entry-point')` handlers — FCM background handler, notification tap,
alarm callbacks — run in an isolate with **no `ProviderScope`**. They MUST NOT
depend on any injected instance. If one needs a collaborator, it builds its own
locally. Write this down next to the handler; it is where someone will one day
try to reach a service and fail at runtime only.

---

### External Event Sources

Anything that pushes events into the app from outside — platform channels,
sockets, push notifications, database streams, sensors — is subscribed to by a
**plain Dart service, started from `bootstrap.dart`** — for the engine, through
`AmuleEngine.start`, which `bootstrap()` calls.

Here the one that matters is the engine's SSE stream, and `EngineSyncService`
owns it: started in `AmuleEngine.start`, it reopens the stream with a backoff that
resets only after a connection has stayed up for a while (one that accepts and
closes at once would otherwise be hammered every second), resumes with
`Last-Event-ID`, and keeps a safety poll — slow while the stream is up, against
a lost event; fast while it is down, because then it is what keeps the screen
alive. `SearchService` does not open a stream of its own: it is fed the search
events by a callback from `EngineSyncService`, wired in `AmuleEngine.start`; so is
`ServerPriorityService`, with every status read, on which it steers `amuled`'s
own autoconnect by writing server priorities (at most every 30 minutes — it
never connects anything itself). A guard
pins that `watchEvents` is reached only from a service (and the repository
that implements it) — called or torn off: the stream used to be opened by a provider,
started with the first widget to watch it, died silently and was never reopened.

#### NEVER
- Open a subscription, register a handler, or call a `setUp()` inside a
  provider's `build()`. A Riverpod `build()` is lazy: the handler is installed
  only once some widget observes the provider, and every event that arrives
  before that is lost silently. The workarounds this forces — a second provider
  that re-seeds the missed state, a provider writing another provider's state
  during its own build — are worse than the original problem.
- Implement a native callback interface on a `Notifier`.
- Keep time in the UI or the providers: no `Timer`, `Future.delayed` or
  `Stream.periodic` in screens, widgets or providers (guarded). A clock is a
  source of events like any other, and it belongs to a service: a poll that
  lived in `home_screen.dart` stopped as soon as the engine was ready, and from
  then on nothing refreshed anything when the stream dropped.

#### Exposing that state
The service owns its state as a listenable with a current value; Riverpod
mirrors it. In the engine package that is `ObservableValue` (written by the
service as a `MutableObservableValue`), because the package is pure Dart; in
the engine plugin — the gateway, the preview — and in the player it is
Flutter's `ValueListenable`. The two have the same
surface, `value`, `addListener`, `removeListener`, so a notifier mirrors either
the same way:

```dart
@Riverpod(keepAlive: true)
class FooView extends _$FooView {
  @override
  FooState build() {
    final source = ref.watch(fooServiceProvider).state;
    void sync() => state = source.value;
    source.addListener(sync);
    ref.onDispose(() => source.removeListener(sync));
    return source.value;   // the current value always exists
  }
}
```

Prefer it to a broadcast `Stream`, which has no current value: a widget that
mounts after an event has passed would render nothing — the same bug in a new
place.

Keep separate concerns in separate listenables. A high-frequency signal
(a stats sample once a second) written into the shared state rebuilds every
watcher of that state at the same rate.

#### A generated bridge is wrapped before it is used

A generated platform-channel API has the same status as a generated HTTP client:
external, replaceable, never edited by hand. Wrap it in a gateway service (here
`packages/amule_engine/lib/src/services/engine_gateway.dart`) and inject that; a
screen never calls the generated API directly. The callback interface it
exposes is implemented by a plain Dart class, registered at start
(`AmuleEngine.start`, from `bootstrap.dart`) — not by a `Notifier`. The
player's surface bridge is wrapped by its gateway the same way; its events
are registered per platform view, by the gateway that created the view.

The gateway is also where the identifier the native side and the app must agree
on comes from. Here that is the **`amuleapi` password**: generated per install —
on Android by the plugin's `AmuleSecretStore.kt`, on the desktop by
`EngineSecretRepository`, under the keychain key `AmuleEngineConfig.secretsKey` —
and handed to the auth interceptor only through `EngineGateway.apiPassword()`.
Do not build it upstream: a value assembled from whatever a caller happens to
hold, or a constant that "works on my phone", is structurally valid and reaches
nothing — or, worse, it is the same secret in every APK on a loopback that any
app can talk to. The guard against the old fixed password (the app's and the
plugin's Kotlin, and the Dart trees) pins it — the old word itself, and any
string literal returned by `apiPassword()` or assigned to an `apiPassword` (or,
in Kotlin, to the `ecPasswordDigest`), whatever the word. The base URL is composed in one place only: the loopback
origin `AmuleEngineConfig.apiOrigin`, built from the same `apiPort` the engine
receives (`Env.apiBaseUrl`, from `API_BASE_URL`, replaces it when set), and
`AmuleEngine.start` asserts that a loopback `baseUrl` calls that port.

---

### Generated Code

`packages/amule_api/lib/src/api/` holds the retrofit interface
(`amule_api_client.dart`) and the DTOs (`amule_dtos.dart`), **written by
hand**: `amuleapi` publishes no OpenAPI spec, so those two files are the spec,
kept in step with the upstream reference (see `docs/vendor/amule.md`). Only
their `.g.dart` is generated — by the package's own `build_runner`, configured
in `packages/amule_api/build.yaml` (`cd packages/amule_api && fvm dart run
build_runner build --delete-conflicting-outputs`) — and the tools that must
skip generated code (`tool/format.sh`, `tool/coverage.sh`, the guards'
`handwritten`) exclude `*.g.dart` there, not the folder — the hand-written half
is formatted, measured and guarded like the rest of `lib/`. The pigeon output,
`packages/amule_engine/lib/src/bridges/engine_bridge.g.dart`, is excluded the
same way, by its `*.g.dart` suffix (regenerate it with `cd
packages/amule_engine && fvm dart run pigeon --input
pigeons/engine_bridge.dart`); its Kotlin twin, `EngineBridge.g.kt`, by its
`*.g.kt` suffix from the guards that read Kotlin — it opens the very channels
they forbid by hand. The app's own pigeon output,
`lib/bridges/desktop_shell.g.dart`, is excluded by the same suffix
(regenerate it from `apps/mulo` with `fvm dart run pigeon --input
pigeons/desktop_shell.dart`); its Swift and C++ twins are
`macos/Runner/DesktopShell.g.swift` and `windows/runner/desktop_shell.g.h`/
`.g.cpp`, which no guard reads. The player's,
`packages/amule_player/lib/src/bridges/player_surface.g.dart` and its Kotlin
twin `PlayerSurfaceBridge.g.kt`, are excluded by the same suffixes
(regenerate them with `cd packages/amule_player && fvm dart run pigeon
--input pigeons/player_surface.dart`). The Media3 player's,
`packages/amule_player_media3/lib/src/bridges/media3_player.g.dart` and its
Kotlin twin `Media3PlayerBridge.g.kt`, the same way (`cd
packages/amule_player_media3 && fvm dart run pigeon --input
pigeons/media3_player.dart`). The app's
`build.yaml` lists only the output of
generators that are not `build_runner` builders (`gen-l10n`, and pigeon's
`lib/bridges/`), and `analysis_options.yaml` excludes no generated file on purpose:
a `.g.dart` is a `part` of its library and is analysed with it anyway, and an
error in generated code is exactly what `analyze` should report.

#### MUST
- Treat generated clients and DTOs as external and replaceable.
- Map DTOs to domain models before exposing them to upper layers.

#### NEVER
- Modify generated files manually.
- Add business logic to generated files.
- Use generated DTOs in screens or widgets.
- Couple UI code to API response structures.

When two generators write into the same tree, one will delete the other's
output. Exclude the foreign output in `build.yaml`, and document in a comment
which command regenerates it — the failure is silent and the fix is not
guessable.

---

### Models and Mapping

The engine's domain models live in `packages/amule_api/lib/src/models/`. The
app's `lib/models/` holds the presentation models the app derives from them
for the screen (download phrase, button state, which controls a download
card offers, network status, the order of the downloads in progress, the
search results grouped into series → season → episode, whether a result is an
eMule collection, what the preview screen shows — `preview_view`:
`showsMissingPartHint`, `previewRangesOf`), one input check, `http_url`
(`isHttpUrl`, the server and nodes list URLs amuleapi accepts), one input
value, `network_endpoint` — an `ip:port` the person types — and one mapping
between two packages that do not see each other, `pairing_offer_facts`
(the gateway's `LanSharing` → `amule_lan`'s `PairingOfferFacts`). The gateway's models
(lifecycle, exports, save folder, preview) live in the engine plugin,
`packages/amule_engine/lib/src/models/`. All of them are internal domain
models.

Domain models MUST NOT depend on generated DTOs, Riverpod, or Flutter UI types.
A model that builds itself from a DTO (`Model.fromDto`) is coupled to the wire
format: put the mapping in the package's `src/mappers/` instead, as a top-level function, so
it also works as a tear-off (`response.results.map(fooFromDto)`) — one file per
domain model, named `<model>_mapper.dart`, with functions named `<model>FromDto`
(and `<field>FromWire` / `<field>ToWire` for single wire values), and no manual
mapping scattered across providers, repositories or UI. A domain model carries
no wire value: `SearchFileType` and the networks' `state`
(`Ed2kConnectionState`, `KadConnectionState`) are plain enums, and the strings
amuleapi reads and writes live only in the mappers (`searchFileTypeToWire`,
`ed2kConnectionStateFromWire`), where an unknown value falls back to the
prudent one (`disconnected`, so the automatic reconnection tries again). A business rule over the
mapped models — the anti-fake filter on search results — is not a mapping: it
lives in a service (`suspicious_search_results.dart`, applied by
`SearchService`).

Prefer hand-written mappers over a generator when the mapping flattens, reshapes,
or needs runtime context the DTO does not carry. Do not declare a mapping
generator you are not using.

Serialization of a domain model for storage (`fromJson`/`toJson`) is not a DTO
mapping and stays on the model.

---

### Riverpod

Use Riverpod for reactive state, DI, lifecycle and caching, exposing services and
repositories, UI-facing orchestration, and loading/data/error state.

Do not use Riverpod as the default home for complex business logic.

#### Notifier / AsyncNotifier

A notifier MAY receive user actions, call services or repositories, expose
immutable state, manage loading/data/errors, and invalidate providers.

A notifier MUST NOT implement:
- business rules or state machines
- subscriptions to external event sources
- retry, rollback or conflict resolution
- multi-step workflows
- coordination of several repositories

Move that to `lib/services/`.

"retry, rollback or conflict resolution" means a *policy*: a scheduling rule, a
backoff, a reconciliation between two sources. Optimistically moving a control
and putting it back when the call fails is not one of those — it stays in the
notifier that owns the value, next to the state it corrects. The alternative is
a service for four lines, and this document already says not to build one for a
toggle.

A notifier is for state that **several places observe**. A one-shot action whose
result is consumed only by the code that triggered it does not need one: a local
`useState` flag and a `try/catch/finally` is less machinery and reads in order.
Two loading flags for one button means the notifier is not carrying its weight.

#### NEVER
- Drive another provider from inside a provider
  (`ref.read(other.notifier).doSomething()`). If two pieces of state change
  together, they belong to the same service.
- Keep mutable state in a provider factory closure.
- Navigate from the data layer. A service that must signal a route change takes
  a callback, wired in `bootstrap.dart` — which is why the router is built
  there and not by a provider: `bootstrap()` has it in hand next to the service
  that needs it.
- Use `ref.listen` as control flow for a sequence you could just `await`.

One deliberate exception, to the rule in *External Event Sources* against
opening anything in a `build()`: the `Preview` notifier opens a preview
session there (through `previewControllerFactoryProvider`). It is `autoDispose`
and scoped to the preview screen, and that is the point — the session is a
loopback server, a 2 s poll of the engine and a file raised to high priority,
and it must exist *only* while that screen is shown. The laziness the rule
warns about is what is wanted here: before the screen there is nothing to
listen to, so no event can be lost, and `autoDispose` closes it when the
screen goes. Do not copy it for anything that has to outlive a screen; that
belongs in a service started from `bootstrap()`.

Two more, of the same kind and for the same reason, both for home sharing.
`PhonePairing` opens a `PhonePairingSession` (through
`phonePairingSessionFactoryProvider`): the pairing listener on the LAN must
exist only while the QR is on screen, and closing it when the screen goes is
part of what keeps it to its 120 s. `PhonePlayback` opens a
`PhonePlaybackController` (through `phonePlaybackFactoryProvider`): the
loopback proxy, the pinned client and the player exist only while a phone's
file is shown. Both are `autoDispose`, scoped to their screen, and close
what they opened in `onDispose`. `PairingOfferService`, which must hear a
link at any time, is not one of them: it is built in `bootstrap()`.

#### Riverpod in UI
- `ref.watch(...)` for rendered state
- `ref.read(...)` only for user-triggered actions
- never `await ref.read(provider.future)` as the main loading flow
- no async orchestration inside `build`

Keeping a provider alive by depending on the current user id
(`ref.watch(sessionUserIdProvider)`) is a correct reactive dependency, not a
hack: it is what disposes per-user data at logout. Say so in a comment, or
someone will remove it and leak one user's data into the next session.

#### Automatic retry is off, in one place

Riverpod 3 retries every failed provider on its own — unlimited attempts, 200 ms
up to 6.4 s — and **between two attempts the state goes back to `loading`**. A
screen that handles the error never sees it: it shows a spinner forever, and the
person using it gets neither an explanation nor a button to press.

`lib/providers/retry_policy.dart` turns it off for the whole container, and
`noAutomaticRetry` is passed to **every** `ProviderScope` and
`ProviderContainer` (`ProviderContainer.test` too), the ones in tests included,
counted outside comments — it belongs to the container,
not to the providers, and a container that does not receive it silently retries
again. A test written against a container without it can never observe a
failure. Whoever wants a real backoff writes it there, once.

---

### Services

Plain Dart. Business rules, state machines, external-event handling, validation,
retry and recovery, rollback, multi-step operations, coordination of several
repositories. Do not open a parallel `use_cases/` convention alongside them.

Services MUST:
- receive dependencies through constructors
- return domain models or explicit result objects
- be unit-testable with no Flutter binding
- not depend on `Ref`, `WidgetRef`, `AsyncValue`, `Notifier`, widgets or `BuildContext`

#### Decide in a pure function, act in a thin caller

```dart
Transition reduce({required State previous, required Event event});

class Transition {
  final State state;
  final List<Effect> effects;   // data, not calls
}
```

The caller applies the effects. The reducer is then testable with no mocks at
all, and it is where hard-won bug fixes should live: a guard that looks redundant
survives a rewrite only if a test says why it is there.

Do not create services for trivial UI state such as tabs, toggles or search text.

---

### Repositories

Repositories own data access and hide infrastructure details.

Repositories MUST:
- expose intention-revealing methods
- return domain models
- hide generated DTOs
- translate transport errors into domain exceptions
- receive session context as parameters
- remain independent from UI and Riverpod

#### NEVER
- Read the session from global state instead of taking it as a parameter. This
  single rule is what makes a repository constructible in a test.
- Expose 1:1 endpoint wrappers as Riverpod providers. An endpoint is wrapped by
  a repository, which returns domain models.

Error translation belongs here, and must be narrow. Convert only the status you
mean to convert — swallowing every transport error into a domain exception hides
the `401` the auth interceptor is waiting for. Pin that with a test.

The back end is **`amuleapi`**, the REST + SSE front of `amuled`, on the
device's own loopback (`127.0.0.1:4713`, `AmuleEndpoints`), every path under
`/api/v1/…`. What it
does when tried, as opposed to what its reference says, is in
`docs/vendor/amule.md`. Three things a repository has to know about it, and
none of them reaches a screen:

- **The base URL** is the bare origin (`AmuleEngineConfig.apiOrigin`,
  `http://127.0.0.1:4713`, overridable with `API_BASE_URL`): the paths in `AmuleApiClient` are written whole, with
  `/api/v1`. An origin with `/api` on it calls `/api/api/v1/…`.
- **Errors** come as an envelope, `{"error": {"code": "...", "message": "..."}}`,
  and the code is what the app reads, not the status: `409` (a file changed
  between reading and confirming, a state conflict) becomes `ConflictException`
  carrying its code; `amuled_rejected` — the daemon said no — becomes
  `EngineRejectedException` whatever the status it arrived with, and **only**
  that code: any other `400` is our own mistake, and calling it "rejected"
  would hide it. The translation lives in the package's
  `src/repositories/transport_errors.dart`,
  next to the other status codes: `translateException` reads the envelope's
  code before the status, so `amuled_rejected` is a rejection even on a `404`,
  `409` or `503`, and it keeps the `DioException` as its `cause`; and `401` is translated only after the auth
  interceptor has had its chance to sign in again. A `207` bulk response is
  read item by item, with the same narrowness: only an item whose code is
  `amuled_rejected` becomes `EngineRejectedException`; any other failed item
  is `UnexpectedException`.
- **Auth** is a token obtained with the per-install password (see *External
  Event Sources*), held in memory by the auth interceptor and re-obtained on a
  `401` — the daemon restarts, and the token dies with it.

---

### Persistence

This project has **no local database**, and that is a decision: the state —
searches, downloads, shared files, preferences — lives in `amuled`, which keeps
it on disk itself. A copy here would be a second truth to reconcile with the
first on every event of the stream, for lists the engine already returns in
milliseconds over loopback. If a feature one day needs data the engine does not
keep, it adds the store then, with a rule here and a guard to match.

The one store is **`flutter_secure_storage`**, for the desktop engine's
per-install secrets (the `amuleapi` password and `amuled`'s `ECPassword`),
reached only through `EngineSecretRepository`, in the engine plugin — a guard
pins the import line to that one file. Android does not use it: the plugin's
Kotlin side generates and keeps its secret (`AmuleSecretStore.kt`), because it is also the side that starts the
daemon and has to know the secret before any Dart runs. The MCP server reads
the same item, read-only, with `/usr/bin/security` on macOS and PowerShell's
DPAPI on Windows (it is pure Dart, and `flutter_secure_storage` is a Flutter
plugin): it never writes, deletes or creates it (guarded) — see *The MCP
server*.

It has a second user: the phones a desktop or a TV is paired with, `{pin,
token, name, lastHost, lastPort, pairedAtMs}` each, all under one item,
written whole, through `PairedPhoneRepository` in `mulo_shared`
(`apps/shared/lib/repositories/`) — the token is
worth a password to that phone's files, so the keychain and not a file.
Those two repositories are the only files that import
`flutter_secure_storage` (guarded). On the phone, the home sharing server
keeps its own state in the plugin's `noBackupFilesDir`, outside backups like
`AmuleSecretStore.kt`'s file: the paired clients (`amule_engine_lan_clients.json`,
the hash of each token, never the token), the known networks
(`amule_engine_lan_networks.json`) and the record of a lowered upload
(`amule_engine_lan_upload.json`), each written whole and renamed. A lost
keystore key means a new identity, and both lists are deleted with it. The
iPhone's Dart server keeps the same three, with the switch and the last
fingerprint, in `Application Support/amule-lan/` (`clients.json`,
`networks.json`, `upload.json`, `sharing.json`, `identity.json`), which the
runner creates and excludes from backups like the engine's folder; a
fingerprint that is not the stored one means a new Secure Enclave key, and
the two lists go.

The engine's own bookkeeping is not a store of the app's: small files in its
data folder, next to `amule.conf` — which copies were made
(`.exported_to_downloads` on Android, `.exported_to_downloads.json` on the
desktop and on iOS, where it names each copy by its name alone) and when the bootstrap files were last fetched. They describe the
engine's folders and live and die with them.

None of it leaves the device. Both Android apps declare
`allowBackup="false"` (Android 11 and older) and `dataExtractionRules`
(`res/xml/data_extraction_rules.xml`, every domain excluded from cloud backup
and from device-to-device transfer), because from Android 12 `allowBackup`
no longer stops a transfer: a new phone would receive the eD2k identity, the
`amuleapi` password and gigabytes of `Temp`, and a keychain ciphertext
without the Keystore key that reads it (guarded, with the `debug` and
`profile` manifests, merged over the main one, setting none of
`allowBackup`, `dataExtractionRules`, `fullBackupContent`, `tools:replace`,
`tools:node` or `tools:remove`). On iOS the plugin's Swift side sets
`isExcludedFromBackup` on the engine's folder at every start (the attribute
does not survive a restore) and keeps the secrets in a keychain item with
`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` and no other
accessibility (guarded); `Documents/`, where the copies go, is left to
iOS's backup on purpose: they are the person's files (`docs/plans/ios.md`,
section 5; only the runner sets the attribute, guarded).

#### A cache that is kept alive needs someone to refresh it

`keepAlive` on a list means it is loaded once and never again. Whoever shows it
refreshes it silently when its tab is entered and when the app resumes; whoever
writes to it invalidates it. Without that the list stays at whatever was loaded
at startup, and something the user has just done is missing from the very screen
that should show it first.

The engine preferences are re-read when the Settings tab is entered — someone
other than the app, amuleapi's web interface, can change them — with the
previous values staying on screen while they load. They are re-read on resume
too, and the signal comes from the engine's lifecycle wiring, as the
downloads' does, not from a listener in the UI: `EngineSyncService.resumes`
counts every `onAppResumed` that re-reads (not a held engine's), the
`EngineResumes` notifier mirrors it, and the preferences notifier
`ref.listen`s it and invalidates itself only while `engineReachable` is true —
an engine that is not there is not asked, and the `engineReachable`
dependency re-reads when it comes back. Not on a reopened stream: the
preferences have no event in it, and it opens at every start and resume,
which would read them twice. That `ref.listen(engineResumesProvider)` in
`EnginePreferencesController.build()` is not the pattern *External Event
Sources* forbids: the source is a counter owned by a service started from
`bootstrap()`, so nothing is opened in the build; a bump missed before the
listen exists loses nothing, because a build reads the preferences fresh
anyway; and the listen is torn down on each rebuild and when the provider is
disposed (`autoDispose`).

#### Paginated is not complete

A paginated list answers "what do I scroll", not "what exists". Anything that
must be *complete* — a local search over every name, a lookup that turns an
incoming identifier into a label — cannot read it: with only the pages scrolled
so far, an entry nobody has scrolled to is invisible, and the feature fails by
showing less rather than by breaking. When both questions are asked, load both
lists on purpose and write in a comment which one answers which.

#### MUST
- Keep stored key strings stable. The desktop secrets' key is
  `AmuleEngineConfig.secretsKey`, set by the app in
  `lib/config/engine_config.dart` to `mule.desktop_engine_secrets` (prefixed
  with the package name), and from here on must never change, not even through
  a package rename: a new key means new secrets, and a desktop daemon already
  configured with the old ones refuses the login. The paired phones' key is
  `pairedPhonesKey`, `mule.paired_phones`, in `mulo_shared`'s
  `lib/config/storage_keys.dart`, the same for both apps (guarded): a new key is an empty list, every phone paired again with a QR,
  and the old entries left on each phone to revoke by hand.
- On Windows the folder is part of that key: `flutter_secure_storage` keeps
  the secrets in `%APPDATA%\<CompanyName>\<ProductName>\flutter_secure_storage.dat`,
  both names from `windows/runner/Runner.rc`. Changing either moves the file:
  the app starts with new secrets, and an MCP server configured with
  `--secure-storage-file` finds nothing. `CompanyName` (`com.fedeveloper`) is
  pinned by a guard of its own; `ProductName` by the product-name guard, so a
  product rename would move the file too. A deliberate change changes the
  guard and this paragraph together.

#### NEVER
- Read or write storage from screens, widgets or providers (guarded: no
  `dart:io`, `flutter_secure_storage`, `shared_preferences` or `path_provider`
  imported in `lib/screens/`, `lib/widgets/`, `lib/providers/` or the player's
  `src/widgets/`).

---

### Logging

One logger, built by `buildAppLogger()` in `lib/services/app_logger.dart` and
injected like any other collaborator. A service that wants to log takes an
optional `Logger` and defaults to a silent one (`silentLogger()`, from the engine
package, which has no logger of its own to build); nothing reaches for a global.

#### It is off outside debug, and that is not a style choice

HTTP bodies carry whatever the app's domain is made of, and in almost every app
some of it is personal. In release those lines land in `logcat`, which on Android
anyone with a cable and `adb` can read. `DevelopmentFilter` writes only while
asserts are on, and a guard test pins it — `DevelopmentFilter()` and no
`ProductionFilter`, `kReleaseMode`, `kProfileMode` or `kDebugMode` beside it, so
a ternary cannot swap it in release — the decision is taken once, here,
rather than judged per call site by whoever is adding a log at the time. For
the same reason nothing in `lib/` or the packages' `lib/` writes with `print`
or `debugPrint`, on the global `stdout`/`stderr`, or through `dart:developer`
(not imported at all), none of which the filter sees (guarded); the command-line tools
in `bin/` and the examples are the exception, because for them the console is
the output. The MCP server's `bin/` is the exception to the exception: its
stdout is the protocol, so it writes nothing there, and the logger it builds
— only with `--verbose`, the person's request, events and no traffic — has an
explicit `output:` (guarded: the default writes to stdout), a stderr one, and
a `ProductionFilter`, because the compiled executable runs without asserts.

Diagnostics in production, if they are ever needed, send **events** — "list
loaded", "sync failed" — never traffic.

#### If HTTP traffic is ever logged

No interceptor logs HTTP today. If one is added, it is registered **last**, so
it sees the URL after every rewriting interceptor rewrote it and the headers
after the auth interceptor set them — what actually goes on the wire;
registered first, it logs the request the app *intended*, which is precisely
not the one that failed. It redacts the login password on the way in and the
token on the way out: they are the only two secrets that cross the wire, and
both would sit in plain text in the console of whoever is looking at the
developer's screen. And it cannot see a `401` the auth interceptor recovers
from on its own, which is resolved before the chain gets back to it: whoever
recovers logs its own recovery, because it is the only one that knows what it
did.

---

### Localization

The app ships in **Italian and English**, and picks the phone's language on its
own: `MaterialApp` gets no `locale`, only the `supportedLocales` of
`appLocales`. That list is written by hand, Italian first, because a phone set
to a third language falls back to the *first* entry — and the fallback should be
the language the people who actually use the app read, not whichever one sorts
first. A guard test pins both the order and the fact that the list holds exactly
the languages `lib/l10n/` has files for.

```text
lib/l10n/
  app_it.arb      the template: the texts are written here first
  app_en.arb      the translation — messages only, no placeholder metadata
  l10n.dart       appLocales, appLocalizationsDelegates and the `context.l10n` extension
  generated/      flutter gen-l10n output — never edited by hand
```

#### MUST
- Put every user-visible string in the `.arb` files, and read it through
  `context.l10n`. That includes a `tooltip`, a `hintText`, a `semanticsLabel`
  and the text of a `SnackBar`.
- Add the message to **every** `.arb`, not only the template: `gen-l10n` fills a
  missing translation with the template's text, so a forgotten one renders an
  Italian sentence inside an English screen and nothing goes red. The guard test
  is what catches it — and the other way round, a message present only in a
  translation, which `gen-l10n` drops without a word.
- Give every message a reader. A key nobody reads is translated, proofread and
  corrected for nothing, and makes it look as if a text were on screen when it
  is not — `appTitle` was one, read only by a guard. Guarded: read means
  `l10n.<key>` (`context.l10n.x`, or an `AppLocalizations l10n` parameter),
  not any `.<key>` — a key named like a field (`.title`) counted as read by
  code that had nothing to do with it.
- Keep the native texts in step too. The foreground service's notifications
  come from `res/values*/strings.xml`, not from the `.arb`. The plugin declares
  them (`amule_engine_*`) with neutral English defaults, and the app overrides
  **every** plugin key in every language folder of its own `res/`: a key missing
  in one makes Android fall back — to `values/`, or to the plugin's English —
  and an English notification shows on an Italian phone. Guarded.
- Write the Italian **texts** with real accents — `attività`, `più`, `perché`,
  `è`. On screen an apostrophe standing in for an accent (`attivita'`,
  `perche'`, an ASCII habit of the old Italian comments) is a spelling mistake.
  A guard test tells
  them apart by position — an elision apostrophe is always followed by a letter,
  an accent-surrogate one sits at the end of a word.
- Take dates, times and numbers from a placeholder with a `format`. `intl` is
  what knows that a decimal separator is a comma in Italian and a dot in
  English — writing `toStringAsFixed(1).replaceAll('.', ',')` hardcodes one
  language into the formatting.
- Look at a second language in the golden gallery. A translated label is longer
  or shorter than the original, and a column sized on the Italian word wraps in
  the other one. That is a layout bug that no behaviour test can see and no
  reviewer finds by reading a diff.

#### NEVER
- Give an `enum` a `label` field. A value of an enum is a `const`, and a `const`
  cannot depend on the language the app is running in: write a top-level
  `switch` next to the enum that takes an `AppLocalizations`. Nor a `label`
  getter in an extension on it: not a `const`, but it takes no
  `AppLocalizations` either, so the text is still in one language. Guarded,
  both.
- Localize inside `lib/services/`, `lib/repositories/` or `lib/models/` — or
  their twins in the engine package. The
  guard test forbids the import there anyway, and it is the same rule as
  everywhere else: those layers return domain values, and the UI writes them
  down. A domain exception carries a stable `message` for the log;
  `engineErrorMessage` in the UI translates its **type**.
- Translate a text that is not ours. A server message, an SDK failure string, a
  product or company name, the name of a legal or identity scheme: they stay as
  they are — rewriting them means inventing them.

Regenerate with `fvm flutter gen-l10n`, in `apps/mulo`, after touching an `.arb`. The output is
committed: static analysis has to run without a build having happened first.

---

### Theme

The app wears one design system, and `lib/theme/` is the only place it is
written down — each app's, plus `mulo_shared`'s, which holds the tokens both
apps paint with (`apps/shared/lib/theme/app_tokens.dart`):

```text
lib/theme/
  <name>_tokens.dart    # colors: the ramps, the roles, every variant
  <name>_metrics.dart   # spacing, radii, sizes, thresholds
  app_theme.dart        # the ThemeData, built from those two files alone
```

#### MUST
- Take every color from the tokens, every measure from the metrics constants,
  and every text style from a `Theme.of(context).textTheme` slot.
- Use one icon set: `Icons.*`, Flutter's Material Icons, standing in for the
  Material Symbols Outlined the mockups load — no `CupertinoIcons`, and no
  `package:flutter/cupertino.dart` or `cupertino_ui` imported outside `test/`,
  the step before them (guarded).
  Prefer the `_outlined` glyph where one exists; a filled one marks an active
  state (the selected radio's `check_circle`).
- Declare in `pubspec.yaml` every font family the theme names, and name in the
  theme every family declared — the font is `mulo_shared`'s, declared by its
  pubspec and named `packages/mulo_shared/<family>` by each app's theme. A `fontFamily` that does not exist throws
  nothing: Flutter draws with the fallback font and you find out by looking at
  the screen. A guard test compares the two lists, reading `fontFamily` in
  either quote style and the names in `fontFamilyFallback`: a fallback that
  does not exist is the same missing font.

#### NEVER
- Write a `Color(<number>)`, a `Color.from…`, a `Colors.*` (except
  `transparent`), a `CupertinoColors.*`, an `HSLColor`/`HSVColor`, an opacity
  on a token (`withValues(alpha: …)`, `withOpacity`, `withAlpha`, with a
  number or a named constant alike — the variant is a token with its own
  name), a `fontSize`, a `fontWeight` or a
  `fontFamily` outside `lib/theme/`.
- Write a measure as a number in the UI — a size, a padding (`EdgeInsets` and
  `EdgeInsetsDirectional`), a radius, an `iconSize`, a shadow's `blurRadius`,
  `spreadRadius` or `Offset`, a `Size`, a `letterSpacing`, a `Positioned`
  side, a `Divider`'s `thickness` or indents — also written as `.5`. Zero is
  not a measure and stays allowed.
- Build a second `ThemeData` — or a second palette: a `ColorScheme(…)` or
  `ColorScheme.fromSeed(…)` outside `lib/theme/`, or the theme copied and
  retouched on the spot (`Theme.of(context).copyWith(…)`). Guarded.

Enforce this with a guard test that reads the source, and render the components
in every variant in a golden gallery. A theme has to be *looked at*, and the
gallery is the only place a token nobody uses yet shows up wrong.

Every `textTheme` slot is defined in `app_theme.dart` — a slot left to default
inherits Material's base theme, and the first screen that uses it changes
typeface with no test noticing — and every asset the pubspec declares exists:
a missing *folder* builds an empty bundle without a word from the tool. Both are
guarded.

#### The gallery

`test/theme/gallery_test.dart` draws every colour, every `textTheme` slot, every
spacing and every composed surface. A guard test asserts it covers, by name,
**every** colour in the tokens, every `space*` metric and every `textTheme`
slot, because a shade added and never drawn would be exactly as invisible as it
was before the gallery existed. The other metrics — radii, sizes, thresholds —
are drawn through the composed surfaces that use them, and are not guarded one
by one: a radius alone on a strip shows nothing a surface does not.

A new component arrives there **with its variants**, not with the one being used
today. A gallery that shows only the happy case shows nothing the app does not
already show.

Two things it must get right about itself, and both were wrong the first time:

- **It draws on the theme's own ground.** Alchemist's default backdrop is a blue
  chosen to depend on no implementation — reasonable for the library, wrong for
  us: the small text roles are meant to sit on `AppTokens.background`, and over
  that blue they come out illegible. The gallery would portray a design that is
  not ours, and the first thing anyone did with it would be "fixing" a contrast
  that was already right. It is the same lesson as checking a mockup's assets
  resolve before implementing it.
- **Nothing is clipped.** A row that runs off the edge hides the very thing it
  was drawn to show. Give the large type roles room and let them wrap: two lines
  beat one truncated.

#### When the design system lives outside the repository

A design system or a mockup kept elsewhere is the source of truth, and
`lib/theme/` is a translation of it kept in step by hand. Keep a local copy
under `docs/design/`, and when a screen and the mockup disagree, the mockup wins.

To *look at* that local copy, first check its assets resolve — a mockup usually
loads its stylesheet and its fonts from a path next to itself. If that path is
missing the page still renders, but every `var(--…)` falls back and the result
reads as a different, flatter design. Implementing that render faithfully costs a
round of "fixes" to a UI that was already right.

Here the copy is the four Stitch mockups in `docs/design/mockups/`, each an HTML
page with the PNG it renders to. They load Tailwind, the fonts and Material
Symbols from CDNs and the logo from `googleusercontent` — so they **need the
network to render faithfully**, and the logo URL may expire — the PNG next to
each page is the fallback when it does.

#### A native screen keeps a second copy of the tokens

A screen that is not Flutter — one that has to be up before an engine exists, an
incoming call over the keyguard — cannot read a `context`. Its colors and fonts
are a hand-kept copy of one variant, in the platform's own resources, named after
the *role* and never after the value. A token changed in Dart has to be changed
there too and no test catches the drift, so note the coupling on both sides. One
variant only, on purpose: a light/dark preference stored in Dart is not visible
from over there.

Copy the tokens, not the effects. A shadow, a blur or a glow that reads as light
in Flutter has no equivalent in a platform drawable, and approximating it with a
gradient produces something that looks like a rendering bug — which then gets
chased as one. Drop the effect and let the rest of the shape carry it.

#### Deviations are decisions, not oversights

A design system built for pages and decks will have rules that make a phone app
worse. Deviate where you must, and write each deviation down with its reason,
starting with the one that always applies: **interactive heights floor at 48dp**,
whatever the type scale says. Ratios come from the scale; hit areas do not.

#### The launcher icon is generated, and the mask decides its size

Here the vector is `tool/brand/` — `mulo_mark.svg` (the mark alone, redrawn
from `docs/design/brand/icon_reference.png`), `mulo_tile.svg` (the mark on its
tile), `mulo_foreground.svg` (the mark on the 108dp adaptive canvas) and
`mulo_monochrome.svg` (the adaptive icon's `<monochrome>` layer, Android 13+
themed icons: the same mark at the same place, painted opaque white and
without the glow, which in one colour would be a blur around every line;
the script renders it next to a copy of `mulo_mark.svg` with the glow filter
stripped, so the geometry is never duplicated) — and
`tool/brand_icons.sh` rasterises it with `rsvg-convert` straight into the
`mipmap-*` PNGs, the macOS `AppIcon.appiconset` (the tile at 824 of 1024
points, Apple's grid), the Windows `app_icon.ico` (the tile on the whole
canvas, packed by `python3`), the iOS `AppIcon.appiconset` (one 1024 px image
from `mulo_tv_icon.svg`, full-bleed: iOS draws its own mask, and the tile's
transparent corners would come out black) and `assets/images/mulo_logo.png`;
and, for the TV, its legacy icon, mdpi to xxxhdpi (192 px), from `mulo_tv_icon.svg` — the
tile's gradient full-bleed with no rounded or transparent corners, the mark
through an `<image>`, a little larger and centred: Fire TV (Fire OS, API 30)
shows a sideloaded app as its icon, scaled up on a grey 16:9 card, where the
rounded tile read as a small tile on grey — and the 320×180 `tv_banner.png`
(xhdpi only, the density Android TV and Fire TV ask a banner in), which
Android TV and the Appstore show, from `mulo_tv_banner.svg` — the tile's
gradient full-bleed, the mark through an `<image>`, «Mulo. TV» as text. That
text is set in Plus Jakarta Sans from `apps/shared/assets/fonts` through a
fontconfig of the script's own (`PANGOCAIRO_BACKEND=fc`: on macOS Pango would
otherwise ask CoreText and fall back to Helvetica without a word), and the
script fails if fontconfig does not resolve the family. No icon tool and so no
intermediate source PNGs: the sizes are written in the vectors. The adaptive
background is an Android vector drawable whose two colours,
`res/values/brand_colors.xml`, are a hand-kept copy of `mulo_tile.svg`'s.

The app icon comes from the same brand vector the UI draws: the script writes
the final PNGs directly, with nothing in between. Everything under the
platform's density folders, and the header logo, is output: regenerate it with
`tool/brand_icons.sh`, never edit it. The vectors in `tool/brand/` are build
input and stay outside the bundle.

The number worth writing down is how big the mark is. An Android adaptive icon
is a 108dp canvas of which the system shows **only the central 72dp**; the rest
is bleed for the launcher's mask and its parallax. So the mark is sized against
that inner circle and not against the canvas — and where the tool applies an
inset of its own, set it to zero. Left at its default the margin is applied
twice, and the icon comes out small on every phone that matters.

#### The product name has one spelling

The product is **«Mulo.»** — with the trailing dot, which is part of the name
(the owner's decision; the wordmark draws it in the accent cyan, see
`docs/design/brand/naming_reference.png`). It was called «Mule» before.

A name with unusual punctuation gets typed from memory, and comes back wrong. It
is written in places that never look at each other — the launcher label in
`AndroidManifest.xml` and its macOS and iOS twins in `Info.plist` (with the
iOS `InfoPlist.strings` and `PRODUCT_NAME` `Mulo`), the Windows
`Runner.rc` and window title, the `MaterialApp` title (`Env.appName`), the header
(`brandName`), the other `.arb` texts and the native notifications'
`strings.xml` — so a guard test compares those places with `Env.appName`, and:

- in the `.arb`, `strings.xml` and macOS menu texts (`MainMenu.xib`, every
  `MainMenu.strings`) it rejects the old name (`Mule`, any
  casing) and every `Mulo` that is not exactly `Mulo.` — except the folder,
  `Download > Mulo` / `Download/Mulo`, which is a real folder and has no dot,
  and iOS's `File > Su iPhone > Mulo.`, the app's folder as Files labels it
  (a path step after `> `, like the folder, which the guard does not read
  as a sentence);
- the TV app is «Mulo. TV» — the name, the dot, and «TV» — in its
  `Env.appName` and its manifest's label, and its `.arb` texts follow the
  same rule, with that name alone (guarded);
- in the Dart and Kotlin sources it rejects the wrong casings (`MULE`, `MuLe`,
  `MULO`, `MuLo`) and, outside comments, the old name `Mule` — paths included:
  the app was never released under it, so no folder by that name exists to be
  found again. Lowercase `mule` and `mulo` stay legal: the app's package id
  `com.fedeveloper.mule4dummies`, the `mule.` storage key prefix, file names.

The engine plugin is the other way round: it carries **no** app identity in
its code, resources, scripts and examples — its Kotlin package is
`amule.engine`, and `Mulo`, `mule4dummies` and `fedeveloper` appear nowhere in
`lib/`, `test/`, `pigeons/`, `android/`, `bin/`, `tool/`, `example/`, its
pubspec or `amule_release.properties`, comments included (guarded; the player's and `amule_api`'s `lib/`,
`test/`, `example/` and pubspec too, and the MCP server's `lib/`, `test/`,
`bin/` and pubspec). Its docs (`README.md`, `CHANGELOG.md`) may name the app it
was extracted from: that is attribution, not identity. The one exception in
the guarded files is the
public repository's URL, `https://github.com/fedehsq/mulo`, which its pubspec
gives as `repository`, `homepage` and `issue_tracker` (the other
packages' too). Whatever names
the app — the port-mapping description, the export folder, the desktop data
folder, the notification texts — comes from `AmuleEngineConfig` or from the
app's resources.

A dot inside a sentence reads as a typo, so a text never puts the name
mid-sentence: it says «il motore» / «the engine», «l'app» / «the app», or speaks
in the first person, as the rest of the app does. The name appears alone — the
header, the launcher label, the settings footer — and the guard holds it: in
the `.arb`, `strings.xml` and menu texts the name is the whole value or is
absent. The test is the only thing that
catches a name misspelled on the home screen of every installed phone.

---

### Screens and Widgets

```text
lib/screens/login/
  login_screen.dart
  widgets/
```

- one main `*_screen.dart` per screen
- a screen with tabs keeps each tab as `*_tab.dart` beside its `*_screen.dart`
  (`lib/screens/home/`): a tab is a part of that screen — not a screen, since
  no route reaches it, and not a widget, since nothing else could use it
- presentation and provider wiring only
- no business logic, no direct data-source access, no manual async orchestration

Placement follows reach: a widget used by one screen lives in that screen's
`widgets/`; as soon as a second screen needs it, it moves to
`lib/widgets/<feature>/`. Do not promote a one-off just because it looks
promotable — two similar widgets with different columns are two widgets. The
promotion moves what the second screen *uses*, not the whole folder: the shared
chrome and the shared card move, the day strip and the legend that only the
first screen draws stay where they are.

A promoted widget is still UI, and the guard tests that watch `lib/screens/`
watch `lib/widgets/` with it — imports and route literals both. A rule that
only names `screens/` stops applying the moment something moves out of it, and
nothing goes red.

Widgets MUST NOT contain business or data-access logic.

---

### Routing

Route constants in `lib/router/routes.dart`, the graph in
`lib/router/router.dart`, typed arguments in `lib/router/args/`.

Keep the constants in a separate file from the graph: most callers want a string,
and importing the graph for a string pulls in every screen in the app.

`createRouter()` is called once, from `bootstrap.dart`; `appRouterProvider` is a
DI stub like the others, and `App` reads it. No provider and no screen builds a
`GoRouter` of its own — a guard test pins both the constructor and the call,
tear-offs (`GoRouter.new`, `createRouter` passed as a function) included.
Three parameters: `stubs`, for tests, swaps the screen of a route keyed by
its `Routes` constant and leaves the graph real; `onPairingLink`, wired by
`bootstrap()` to `PairingOfferService.receive`, takes the parsed offer from
the `/pair` redirect; `phoneClient`, set by `bootstrap()` to `pairedPhones
!= null`, says whether this device is a home sharing client — when it is
false every `/phones/…` route redirects to `/`. The one call passes both
(guarded, `phoneClient` with that very expression): they are optional, so a
call without them compiles, and the confirmation screen would open with
nothing to confirm, or the phones' routes would redirect everywhere.

The routes, and what each carries: `/` (the home and its tabs, «Sul
telefono» among them), `/technical-details`, `/downloads/:hash/play` (the
preview), `/pair` and `/pair/confirm` (the phone's side of pairing, below),
`/phones/pair` (the desktop's QR), `/phones/:pin` (a paired phone's files,
by its certificate pin) and `/phones/:pin/files/:fileId/play` (one of them in
the player, with `PhonePlayArgs`: two required segments). `/phones/pair` is
declared before `/phones/:pin`, which would otherwise take `pair` for a pin.

Never hardcode route strings — in the UI, the providers or the app's
services (guarded). That includes a path built by hand on top of a constant
(`'${Routes.x}/…'`, `Routes.x + '…'`): a route with a parameter is composed in
`routes.dart`, next to its constant (`Routes.previewOf`), where whoever renames
it sees it (guarded).

Parameters travel as path segments, never as `extra` (and never as a query,
but for `/pair`, below): an object passed through
`extra` makes the route useless from a deep link and crashes after the process
has been killed — anything but rare in an app woken by a push. A screen takes
plain identifiers and loads what it needs. Guarded on both sides: no `extra:`
in the UI, the providers, the app's services or the router, and no `.extra`
read in any file that imports go_router, whatever the router state's
variable is called.

`state.pathParameters['x']!` is fine for a single required segment: go_router
does not match the route at all without it, so the force-unwrap cannot fire.
Introduce a typed args class in `lib/router/args/` only when a route carries more
than one parameter, or one that can legitimately be absent.

A value a screen returns when it closes (`context.push<T>` / `pop(T)`) is a
typed enum in `lib/router/args/`, next to the arguments: the home tabs are not
routes, so "go to the Wi-Fi switch" travels back from the technical details as
`TechnicalDetailsResult.openWifiSwitch`, and the home changes tab — never as a
path to a tab that has none.

Some routes are also wired **outside Dart** — deep links in
`AndroidManifest.xml` / `Info.plist`, paths matched in native code. Renaming one
breaks the native side silently. Check before touching a route constant, and note
the coupling next to the constant.

An `<intent-filter>` limits what the system — the camera, a browser —
dispatches to the app; it does not limit what reaches the router.
`MainActivity` is exported, and an explicit intent from any app on the phone
can open **any** route with any path (already true of
`/downloads/:hash/play`). So every route must be safe to open directly, with
whatever its path carries: a route takes no secret and no decision from its
path, and one that only makes sense for a capability does not open where
the capability is absent — that is why `/pair/confirm` carries no
parameters, and why the `/phones/…` routes redirect home where this device
is not a home sharing client (`phoneClient`).

Today one route has a filter: `/pair` (`Routes.pairLink`), the pairing link
the system camera hands to the app, through the app manifest's
`<intent-filter>` — scheme `Env.pairingScheme`, host `lan`, path `/pair`,
and nothing broader — which the plugin never sees, because the scheme is
the app's identity. Dart never navigates there. It is the one route that reads query
parameters, and only through `amule_lan`'s `parsePairingQuery`, on the raw
query. It has no screen: its redirect hands the offer to
`PairingOfferService` and moves to `/pair/confirm`, which carries no
parameters, so the secret stays out of the location and the history.
Guarded: the only `<data>` in an intent filter, across the main, `debug`
and `profile` manifests, is that scheme, host and path; nothing
in `lib/` names `Routes.pairLink` but its `GoRoute`, so nothing navigates
there; and the query is read in `router.dart` alone. A link arriving
mid-session comes in as a `go` and replaces the stack — scanning a pairing
QR is a deliberate change of task.

---

### Code Generation

Use the configured generators and `build_runner`. Never edit generated files
manually. Regenerate after changing annotated providers, API specs, or other
generated models. Include generated outputs when the repository tracks them.

---

### Testing

What can be tested without a device should be. The whole suite runs on the host,
from the repository's root:

```sh
fvm dart pub get                       # the whole workspace, one pubspec.lock
fvm dart analyze                       # the whole workspace, the app included
(cd apps/mulo && fvm flutter test)     # the app, and the guard tests of both apps and mulo_shared
(cd apps/shared && fvm flutter test)   # what the two apps share
(cd apps/tv && fvm flutter test)       # the TV app's screens
(cd packages/amule_api && fvm dart test)  # the engine package, pure Dart
(cd packages/amule_engine && fvm flutter test)  # the engine plugin's Dart side
(cd packages/amule_player && fvm flutter test)  # the preview player
(cd packages/amule_player_media3 && fvm flutter test)  # the TV's Media3 player, on a fake bridge
(cd packages/amule_mcp && fvm dart test)  # the MCP server, pure Dart, its stdio e2e test included
(cd packages/amule_lan && fvm dart test)  # the home sharing client, pure Dart, on the shared fixtures
(cd apps/mulo && fvm flutter test --exclude-tags golden)  # behaviour only, no pixels
(cd apps/mulo && fvm flutter test --update-goldens)       # after an intentional UI change
(cd apps/mulo && fvm flutter test --run-skipped --tags screenshots --update-goldens)  # the README's docs/images/, on a Mac
(cd apps/tv && fvm flutter test --run-skipped --tags screenshots --update-goldens)    # the README's TV images, on a Mac
tool/coverage.sh                       # coverage of the nine suites, generated code excluded
tool/format.sh [--check]               # format the hand-written files only, the packages' included
cd apps/mulo/android && ./gradlew :amule_engine:testDebugUnitTest   # the plugin's Kotlin suite, through the app's Gradle project
(cd packages/amule_engine/ios/amule_engine && AMULE_ENGINE_HOST_TESTS=1 swift test)  # the plugin's Swift decisions, on the Mac
cd apps/mulo/android && ./gradlew :amule_player:testDebugUnitTest   # the player's Kotlin suite, the same way
cd apps/tv/android && ./gradlew :amule_player_media3:testDebugUnitTest   # the Media3 player's, through the TV's project: the phone's does not include it
```

`android/gradlew` is not committed (`android/.gitignore`): Flutter writes it,
with `gradle-wrapper.jar` and `local.properties`, on the first Android build —
not on `pub get`. `fvm flutter build apk --config-only`, in `apps/mulo`, writes just those,
building nothing. The first APK build downloads the engine (16 MB,
the plugin's `fetchAmuleBinaries<Variant>`) and the first macOS build the DMG
(60 MB); after that both come from the per-user cache. On every use the
archive is verified against the SHA-256 pinned in `amule_release.properties`;
the desktop binaries extracted from it are checked against a `.sha256` written
at extraction, which catches corruption, not substitution — whoever can write
the extracted files can rewrite that file too — and an extraction that no
longer matches is redone from the archive. The preview player's native libraries are not ours to cache, and
they make "offline" depend on what is still on disk:

- **Android**: `media_kit_libs_android_video` downloads its libmpv jars from
  GitHub into its own build dir (`build/media_kit_libs_android_video/`), at
  Gradle *configuration* time — so any Gradle run, the Kotlin suite included,
  fetches them when missing. With `build/` intact a build offline works; after
  `flutter clean` or on a fresh checkout it needs the network. They are checked
  by **MD5**, which catches a corrupted download but not a substituted one —
  unlike the engine's SHA-256; that is media_kit's choice, not ours to patch.
- **macOS**: `pod install` runs `media_kit_libs_macos_video`'s `make`, which
  downloads the libmpv xcframeworks into that package's folder in the pub cache,
  checked by SHA-256. Once there, a build offline works.

The Kotlin suite does not fetch the engine, on purpose. To
fetch by hand: `cd apps/mulo/android && ./gradlew :amule_engine:fetchAmuleBinariesDebug`,
or `packages/amule_engine/tool/engine_binaries.sh fetch <platform>`. The app has no Kotlin tests of its own:
its only Kotlin is `MainActivity`.

The Flutter version is pinned in `.fvmrc`, and every command is run through it —
`fvm flutter …`, `fvm dart …` — never through whatever `flutter` happens to be
on the PATH. It matters for three reasons, all of them observed:

- The goldens depend on the engine. Rounded corners are antialiased differently
  from one version to the next, so under another SDK every image with a radius
  in it fails, and nothing about the theme has changed.
- A different SDK pins different versions of what `flutter_test` depends on, and
  re-resolves `pubspec.lock` on the first `pub get`. A lock rewritten by a test
  run is the sign of the wrong SDK: put it back, do not commit it.
- Switching SDKs leaves `.dart_tool/hooks_runner` holding a kernel the other one
  cannot load, and the suite dies with `Invalid kernel binary format version`
  until that folder is deleted.

The scripts in `tool/` go through fvm on their own when it is installed.
`.vscode/settings.json` points the editor at the same version, and a guard test
keeps the two equal: moving to a new Flutter is a change to both files, followed
by a look at every golden.

#### CI

`.github/workflows/ci.yml` runs the same commands on every pull request and
every push to `main` or a tag — not on every branch push, which with a pull
request open would run everything twice — with the Flutter of `.fvmrc` (read by `flutter-action`, never written
a second time) and no fvm — `tool/format.sh` falls back to the `dart` on the
PATH. Five jobs: `checks` (Linux: `actionlint` on every workflow, pinned by SHA-256, `pub get --enforce-lockfile`, analyze,
format, every Dart suite **minus the goldens**, the MCP server's, `amule_lan`'s, `apps/shared`'s and `apps/tv`'s included), `kotlin` (the JUnit suites, the engine plugin's and the player's,
after `build apk --config-only` writes the wrapper, and the Media3 player's,
through the TV's Gradle project after the same command writes its wrapper), `android-build` (the debug
APK, arm64 only — `--target-platform android-arm64`, the same APK the
`abiFilters` already produce, with less work — asserting `libamuled.so` and
`libamuleapi.so` are in it; its first step deletes preinstalled toolchains it
does not use — .NET, Haskell, Boost, CodeQL and the like, never the Android
SDK — and prints `df -h /` before and after, because Gradle, AGP, the NDK,
media_kit's libmpv jars and the engine ran the runner's disk out) and `macos-build`
(the goldens, the engine plugin's Swift decisions with
`AMULE_ENGINE_HOST_TESTS=1 swift test`, the debug app with `bin/` and `libs/` in the bundle, and the
bundled engine started on scratch ports until `/api/v1/health` reports
`ec_connected`, then stopped, with `kill -9` if it has not exited in 30 s)
and `ios-build` (on `macos-26`: the engine's frameworks built by
`engine_ios.sh build` when its cache, keyed on the properties, the script
and the patches, misses — the release `Package.swift` points at does not
exist yet — and installed with `install-local`; the Simulator app built
with `AMULE_ENGINE_IOS_LOCAL=1`, installed on a Simulator and launched until
the app's own engine answers `ec_connected` on the shared loopback).
Every job has a `timeout-minutes`: a hung step otherwise holds a runner for
GitHub's default six hours (a job that calls a reusable workflow takes none:
the called workflow's jobs carry theirs). The `screenshots` tag is skipped by
`dart_test.yaml`, so neither half of the golden split runs it.

The goldens come in alchemist's two sets (`test/flutter_test_config.dart`):

- **CI goldens** (`test/theme/goldens/ci/`, committed): text and icons painted
  as blocks, shadows drawn. They are what CI checks, in the macOS job.
  With real glyphs they failed there, on the same Flutter and the same arm64,
  by a few hundred antialiased pixels: glyph rasterisation differs from one
  Mac to the next. With the glyphs blocked out the two Macs agree. Linux does
  not: tried with Flutter 3.50 in Docker, on x64 and arm64 (identical to each
  other), 6 of the 14 images differ from the Mac's by 2–205 pixels at rounded
  corners — so the goldens stay out of the Linux `checks` job, and are
  recorded on a Mac. The shadows stay in (`renderShadows: true`): they are a
  blur Skia computes, not glyph hinting, and without them no committed image
  covers the shadow tokens (`composed_surfaces`, `search_components`).
- **Platform goldens** (`test/theme/goldens/macos/`, gitignored): real fonts,
  the images a person **looks at** — a type scale drawn as blocks shows
  nothing. They depend on the machine, so they are not committed; they run on
  macOS only, never with `CI` in the environment, and only once
  `--update-goldens` has written them (on a fresh clone there is nothing to
  compare with).

A red golden uploads alchemist's `failures/` as an artifact — look at it before
`--update-goldens`.

`.github/workflows/release.yml` runs on a tag `app-v<version>` only — the
prefix keeps it apart from the repository's other tags (`amule-ios-…`) — and stops when
the tag's version is not both `apps/mulo/pubspec.yaml`'s and
`apps/tv/pubspec.yaml`'s (without the `+build`, which both must have: it is
the `versionCode`, and must grow from one release to the next).
Then, in parallel: `android` (the phone's release APK, arm64 only, the engine
asserted in it as in `android-build`), `tv` (the TV's release APK), each
signed with its own key — `PHONE_*` and `TV_*` secrets (`KEYSTORE_BASE64`,
`KEYSTORE_PASSWORD`, `KEY_ALIAS`, `KEY_PASSWORD`), written at job time into
`key.properties` and a `.jks` under `RUNNER_TEMP`, never echoed; a missing
one stops the job by name, before `checkReleaseSigning` would); `macos`
(`tool/macos_dmg.sh`: the release build, the engine checked in the bundle,
the whole app re-signed ad hoc so that a local `Signing.local.xcconfig`
never reaches a download, and the DMG with an `Applications` link and
`Licenses/`) and `windows` (the release build, `bin\amuled.exe`,
`bin\amuleapi.exe` and `bin\licenses\LICENSE.md` asserted next to
`Mulo.exe`, `zlib.dll` deleted — it imports Microsoft's debug C runtime,
which may not be redistributed, and nothing loads it; the debug build keeps
it — the folder zipped with `LICENSE`, `NOTICE` and `licenses\`, and the
same folder made into `Mulo-<version>-windows-setup.exe` by Inno Setup,
pinned through Chocolatey and its `ISCC.exe` version checked, from the
committed `apps/mulo/windows/installer/mulo.iss`; guarded: the workflow
compiles that script on that folder, and the script keeps its `AppId`,
installs per user, shows no folder page, refuses a `/DIR=` over a folder
with files and deletes nothing at uninstall); and `ios` (`macos-26`, Xcode
26.6 selected as in `engine-ios.yml`: `flutter build ios --release
--no-codesign`, packed as `Payload/Mulo.app` into
`Mulo-<version>-ios-unsigned.ipa`, which SideStore or AltStore sign with the
person's own Apple ID. The engine is the published `amule-ios-…` release
`Package.swift` names: the job asks for its two zips first and stops,
saying that release is missing, rather than building the engine itself —
a release ships the frameworks whose source that release carries. The IPA
is checked for the tag's version, both engine frameworks and every file of
the licence folder but its `README.md`; beside it,
`sidestore-source.json`, a SideStore/AltStore source with the IPA's size
and SHA-256, the same name on every release, so
`releases/latest/download/sidestore-source.json` always names the latest
published one; guarded: the version job, the Xcode pin, the release check
before the build, no local engine, those checks, the source). Last,
`release` — the only job with `contents: write` — creates a **draft** GitHub
release with the seven files; a person publishes it. The same tag also runs `ci.yml`, but the release
runs no suite and does not wait for it: a release tag is pushed only on a
commit whose CI is already green, and the draft is published only once the
tag's own `ci.yml` run is green too.

`.github/workflows/engine-ios.yml` builds the iOS engine (`engine_ios.sh
build`, on a macOS runner with Xcode 26.6 selected, the newest `macos-26`
carries — the pinned hashes are that Xcode's bytes — its zips uploaded as an artifact) on a pull request that
changes the properties file, the script or the patches, by hand, and on a tag
`amule-ios-<version>-<revision>` — which must name the properties' `version`
and `ios.revision` — where it also runs `engine_ios.sh check`: the zips must
equal the hashes already pinned, so the hashes are committed first, from a
build whose bytes the tag then publishes. Its `release` job, the only one with
`contents: write`, makes a **draft** release of the two zips, the source
archive and `SHA256SUMS`; a person publishes it, and only then does the
plugin's URL resolve. Apart from `ci.yml` because it is the slow part, and
changes only with the engine.

Third-party actions are pinned to a full commit SHA, with the version in a
comment, and container images to a `sha256` digest: a moved tag would
otherwise change what runs with no diff here (guarded, the composite actions
under `.github/actions/` included).

Tools: `fake_async` for timer-driven code, `alchemist` for goldens
(configured in `test/flutter_test_config.dart`, gallery in
`test/theme/gallery_test.dart`). Fakes are written by hand, and no mocking
library is declared: none was ever imported, and a fake that sits in the test
reads better than a configuration somewhere else. Do not test timing with real delays — if a test needs a clock, inject
one (`PreviewService` takes its poll timer, `periodicTimer`, so a test checks
that it stops instead of waiting).

#### The seam is the collaborator, not the layer under test

Fake the thing the layer talks to, and keep the layer itself real. Faking the
layer under test proves only that the fake works:

- **Services** get faked collaborators; the reducers and state machines they
  delegate to are pure and need no mock at all.
- **Repositories** get the real generated client on a faked HTTP transport
  (substitute the adapter — no extra package), because the serialization of the
  DTOs is part of what can break.
- **An auth/refresh interceptor** gets a real `HttpServer` on localhost. It is
  the only way to observe request order, single-flight refresh and concurrent
  retries; an adapter fake cannot show you two requests racing.
- **Storage** gets the plugin faked and the repository real — the key strings
  are the part that must not change.
- **Notifiers** get a `ProviderContainer` with overrides, never a widget tree.
- **Screens** get a real router built by `createRouter(stubs: {...})` with stub
  destinations, so navigation is asserted on the route that was reached rather
  than on a mock having been called. The test that built it disposes it, and
  hands it to a `ProviderScope` by overriding `appRouterProvider`.
- **Native events** get the platform channel driven with encoded messages, not
  the Dart callback invoked directly: the channel name and the codec are part of
  the contract with the native side, and calling the callback skips both.

#### Shared helpers live in `test/support/`

Fixtures for domain models, payloads as the server really sends them, the fake
transport, the fake engine gateway and repository, the container builder
(`container.dart`), the widget harness (`harness.dart`, whose `engineOverrides(...)`
puts the app's DI stubs over the fakes, so a widget test overrides one list
instead of six providers by hand). What concerns the engine package — its fixtures and payloads,
the fake transport, the fake repository — lives in the package and is exported
by `package:amule_api/testing.dart`, so the package's tests and the app's use
the same ones instead of two copies that drift.
Build test data through the fixtures instead of inline literals: a field added
to a model then costs one edit, and the same object shows up in unit, widget and
golden tests.

#### The native side has its own suite, and the same split

Native code is tested on its own runner, on the host — no device, no second
phone. Apply there the rule this document gives the Dart side: the **decision**
moves out into a top-level pure function that takes the platform's own types and
returns a result type of its own; the **effect** stays in the class that performs
it, and its caller becomes a `when` or a `for`. When the result carries a value
that has already been checked, put it *in* the result instead of reading it back
with a force-unwrap on the effect side.

A new decision goes there, not inside the branch of a listener: from in there no
test can reach it, and testing it takes two devices. The shells — building the
client, a `try { … } catch` around a teardown — stay uncovered by choice, and
that is worth saying out loud so the coverage number is read correctly.

Here the native decisions take **plain types on purpose** — strings, ints,
byte arrays, a small data class of network facts rather than a
`NetworkCapabilities` — so the suite (`packages/amule_engine/android/src/test/`, and the
player's, `packages/amule_player/android/src/test/`: `frameRateCallFor` takes the API
level, `SurfaceRefTable` a surface of any type) is plain JUnit,
with no Robolectric and no Android runtime. The shell converts the platform's
types into those at the edge. The iOS side does the same in Swift: the
decisions in the package's `AmuleEngineCore` target take plain types (an
`NWPath` becomes `networkFactsOf`'s four booleans, the routing table a byte
array) and run under `swift test` on the Mac, with no Simulator. The day a decision has to take a framework type
itself, use it for real (Robolectric) rather than a stub defaulted to zero: a
status is an `int` code, an id is a parcelable, and stubbed-to-default values
make every assertion pass for the wrong reason.

Two decisions of that kind, as examples of what lives there
(`AmuleDaemonDecisions.kt`). `decideStartCommand` moved out of
`onStartCommand`, and its order is the point: a stop that arrives with no
config is still a user stop, not a refused start the app's return would undo.
`removesPortMappings` says when the mappings go: best effort at every exit
where the engine is no longer wanted — the user's stop, giving up, the
service destroyed — and on a suspension for the network, where `amuled` stops
listening and the mapping is made again on resume. Beside it, in the port
mapper: a UPnP service that grants some ports and refuses one has the grants
that came back with lease 0 deleted at once — after a `725` they would never
expire — while those granted with a lease, renewed or not, expire on their
own, as NAT-PMP and PCP partials do. A removal at stop or suspension goes one
port at a time while the gateway answers: a refusal, or a reply it cannot
read, moves on to the next port, and only a transport failure — no
connection, a timeout, no route — stops it (`removePortsOneByOne` with
`stopWhenGatewayGone`, `gatewayAnswered`): the network is likely gone, and
each remaining port would cost a timeout on the queue where the resume's
mapping waits. The cleanup of lease-0 grants during mapping tries every port,
one try each, because what it leaves behind never expires. And a removal
forgets the network only if no mapping was requested after it was queued
(`RequestedNetwork`), so a resume right after a suspension does not map twice.

#### One protocol, two languages, one set of fixtures

Home sharing has two implementations of one protocol, the phone's Kotlin and
`amule_lan`'s Dart (the client, and the iPhone's server in `src/server/`),
and neither can be tried without the other. What keeps
them in step is `packages/amule_lan/test/fixtures/protocol/`: links, names,
announces, claims, auth headers, file lists and ids, ranges, the request
order, network ids (Android's in `id_vectors.json`, the iPhone's own recipe
in `ios_id_vectors.json`), the upload policy and one envelope per error code, as
JSON. `dart test` reads them by relative path; the plugin's JUnit suite gets
the folder as a test resource directory (`build.gradle.kts`, harmless in a
host app's build, which runs no test of the plugin) and reads them with
`org.json` from the classpath. Each suite asserts it found a non-empty set.
**A protocol change changes a fixture first, and both suites read it.**
Hashes, MACs, ids and links are never edited by hand: they are written by
`packages/amule_lan/tool/gen_protocol_fixtures.py`, which computes them in
Python, independently of both sides — a value copied from either
implementation would agree with its own bug. The folder's `README.md` says
who reads each file. The fixtures carry no app identity (scheme `example`,
names `Desktop` and `Phone`; guarded).

#### Guard tests

`test/architecture_test.dart` — run from `apps/mulo`, the rest of the
repository reached through its `_repoRoot` — reads the source of `lib/`, of
`packages/amule_api/lib/`, of `packages/amule_engine/lib/`, of
`packages/amule_player/lib/`, of `packages/amule_mcp/lib/`, of
`packages/amule_lan/lib/` (their `src/testing/` aside, which is test
support), of `apps/shared/lib/` (its `testing/` aside) and of `apps/tv/lib/`,
and asserts the rules
written in this document: import direction between layers, the UI importing
neither services nor the transport (`dio`, `retrofit`) nor the keychain, no
storage (`dart:io`, the keychain, preferences, `path_provider`) imported by
the UI or the providers, one
place building the HTTP client per process (`Dio(`, `Dio.new`, `DioForNative(`,
`.clone(`: `bootstrap.dart` and the MCP server's composition root; `dart:io`'s
`HttpClient(` only in the desktop daemon and in `amule_lan`'s pinned factory,
which trusts no root), one place
building the router (tear-offs included), one place
opening each native channel (the plugin's gateway for the engine bridge, the
app's desktop shell gateway for its own, and no hand-written channel beside
them, on the Kotlin side either), the keychain
imported only by the plugin's `EngineSecretRepository` and the app's
`PairedPhoneRepository` (and `mule.paired_phones` unchanged), the engine stream opened only by a
service (called or torn off), no singleton (by name, by a class holding
itself, or as a top-level variable holding a collaborator), no hardcoded route
literals (in the UI, the providers and the app's services, nor a path built
on a `Routes` constant), no route parameter through `extra` (passed, or read
as `.extra` in any file importing go_router), no colour
(an opacity on a token, a number or a constant, `HSLColor`/`HSVColor`, a
second `ColorScheme` or `Theme.of(context).copyWith(` included) or measure (`Positioned`
sides and `Divider` measures, `.5` included) written
outside `lib/theme/`, Material imported from `material_ui` and never from
`package:flutter/material.dart` outside `test/`, one icon set (no Cupertino
library imported), every `textTheme` slot defined, every
declared asset present (the app's and `mulo_shared`'s), the licence texts
listed file for file by the licence page, their copies equal to the
originals and copied by the DMG script and the Windows release job — each
command a whole line of the script, read in the named steps of the
`windows` job, so a commented-out or `echo`ed one does not count, the DMG
and the zip made from the staged folder, the folder's `README.md` removed
after the licences are copied in and before the archive is made, `zlib.dll`
removed before the zip
(the job also builds the installer from the committed `mulo.iss` on the
zip's folder; the script, `;` comments aside and its keys read without
case, keeps its `AppId`, `PrivilegesRequired=lowest`, `DefaultDirName` and
`DisableDirPage=yes`, has no `PrivilegesRequiredOverridesAllowed`, no
`[UninstallDelete]` in any case, no `DelTree`, `DeleteFile`, `DelayDeleteFile` or `RemoveDir`
in its `[Code]`, nor an `Exec(` whose command or parameters name `rmdir`,
`rd`, `del`, `erase` or `Remove-Item`, and refuses a `/DIR=` over a folder with files) — the theme's fonts matching the pubspec's
(`fontFamilyFallback` and either quote style included), no timer in
the UI or the providers, one question about the platform (`Platform.is…`,
`Platform.operatingSystem`, `defaultTargetPlatform`, a theme's `.platform`: in the plugin's
`AmuleEngine.start`, plus the desktop service's own and the MCP server's
composition root), no fixed engine password
in Kotlin or Dart (the old word, or any literal returned by or assigned to
`apiPassword`), a logger filtered to debug with no build-mode switch, and no
`print`/`debugPrint`, global `stdout`/`stderr` or `dart:developer`,
every DI stub (whatever it throws) throwing the agreed error and overridden in `bootstrap()`, every `.arb` key read
as `l10n.<key>` somewhere outside comments, no message only in a translation,
native `strings.xml` overriding every plugin key in every
language, no enum
with a `label` (in its body or in an extension), no `AppLocalizations.localizationsDelegates` in `lib/` or
`test/` (it lists `flutter_localizations`' delegates, which `material_ui`
does not read: `appLocalizationsDelegates` is the one), no `pumpAndSettle` in
the app's and the packages' tests, the product name never mid-sentence in an
`.arb`, `strings.xml` or menu text, the engine package pure Dart (`dart:ui`
and `flutter_riverpod` included, and nothing imported beyond Dart and its own
pubspec's dependencies),
blind to the app and to the two packages above it and free of the app's
identity, the UI and the app's models importing only its
`models.dart` (which exports only models and exceptions), its `testing.dart` kept out of production code and out of the
public barrels, the engine's
ports written only in `AmuleEndpoints` (digit separators, `localhost` and the
servers' UDP port included) (and in the plugin's Kotlin read only from
the config), the LAN port written only in `LanProtocol`, the engine plugin blind to the app (no `package:mule/`, Riverpod
or router), drawing nothing, and free of the app's identity (`Mulo`, `mule4dummies`,
`fedeveloper`, in what it carries but its docs), the same layer and barrel rules for the plugin as for
`amule_api`, the preview player blind to the app and the engine and free of
the app's identity, `package:media_kit` imported only by the player's
gateway file and pinned to exact versions by the app (the per-platform
carriers of every platform with a runner folder included), the MCP server pure
Dart (an allow-list of its pubspec's dependencies, no `amule_engine` nor
`flutter_secure_storage`) and free of the app's identity, its keychain read
in one file and never written (and the Windows secrets file the same, in one
file of its own, every PowerShell script read-only), processes started only
there, its server layer seeing only the engine's `models.dart`, its `bin/`
writing nothing to stdout and building no `Logger` without an `output:`, the
keychain JSON read by the key the plugin writes (on Windows too), `Runner.rc`'s
`CompanyName` pinned (it names the Windows secrets folder), home sharing's
client held to `amule_api`'s rules (pure Dart with an allow-list, each layer
`transport/` included non-empty, `models.dart` and `testing.dart` as the
others', free of the app's identity in its code, tests, fixtures and tool)
and not a dependency of the plugin, its `transport/` importing no service,
every Dart server bind outside the pairing listener's file on the loopback
and none of them a tear-off, both keychain repositories on the login
keychain (`usesDataProtectionKeychain: false`), the only listening socket in Kotlin `AmuleLanServer.kt`
(TLS 1.3 alone, no wildcard) and in Swift `AmuleLanFront.swift` (TLS 1.3 as
minimum and maximum, the Wi-Fi interface and address, no wildcard),
`amule_lan`'s `server/` a non-empty layer nothing below imports,
`bootstrap()` handing the plugin `lanServer: … buildLanShareHost(`, the pairing deep link (the only `<data>` in
the main, debug and profile manifests' filters, equal to `Env.pairingScheme`, `lan` and `Routes.pairLink`; nothing
navigating there; its query read only in `router.dart`; `createRouter`
called with `onPairingLink` and `phoneClient: pairedPhones != null`, and the client built under `engine.gateway.lanClientAvailable` alone), the macOS `NSBonjourServices` equal to
`LanProtocol.serviceType` and the local-network text in every runner
language, the iOS runner (iOS 26 written once in `AppInfo.xcconfig` and
equal in the Podfile, the x86_64 Simulator excluded, the bundle id there
and not in the project file, the UIScene lifecycle, no `DEVELOPMENT_TEAM`
committed and `Signing.local.xcconfig` ignored, no entitlement a free team
cannot sign, the pairing scheme as the one URL scheme, `NSBonjourServices`
present and only `LanProtocol.serviceType`, the local-network text in Italian and English
with `developmentRegion` `it`, `UIBackgroundModes` the keep-alive's `audio`
alone), the Windows tray menu's Italian and English texts equal to the
macOS menu bar item's, no test-only parameter (`testGateway`, `testPhoneHost`,
`testSeekClock`, `testBridge`) passed
by production code, the TV app without an engine (no `amule_engine`,
`amule_api`, `dio` in its pubspec or imports) and `mulo_shared` knowing
neither app nor engine, no package importing either, every package under `packages/` and its
example `publish_to: none`, the TV's Media3 player
held to the preview player's rules (no app, engine, router or `media_kit`,
no app identity, its bridge called by its gateway alone, its `testing.dart`
out of production code) and the TV's alone (neither the phone app nor
`mulo_shared` depends on it or imports it, `Media3PreviewGateway` built in
the TV's `bootstrap.dart` only, `androidx.media3` in its Kotlin only), opening
one progressive file over HTTP (no `DefaultDataSource`,
`DefaultMediaSourceFactory`, HLS, DASH, SmoothStreaming or RTSP source, no
cross-protocol redirect, `media3-exoplayer` the only module it declares) and
pinned by the TV with `strictly` on every module at the package's version,
the TV's cleartext allowed to `127.0.0.1` alone (the network security config
named by the manifest, no `usesCleartextTraffic`), and the layers still
empty (`lib/utils`, `lib/repositories`) declared as such. The app-level rules
— the DI stubs and their overrides, one router and one `ThemeData` per app,
every `textTheme` slot, the fonts, the logger, the `.arb` keys, their
readers and accents, `appLocales`, the media_kit pins — run once per app,
this one and the TV. It also reads what sits around `lib/`: while `dio` is a dependency
the main `AndroidManifest.xml` asks for `INTERNET` — `flutter create` puts it
only in the debug and profile manifests, so a release build had no network, and
the log, off in release, did not say so; a commented-out permission does not
count — the Windows runner's CMake copies the engine with the plugin README's
block, the macOS runner has exactly one App Sandbox key, false,
and still copies the engine into its bundle, the aMule version and hashes live
only in `amule_release.properties` (Gradle, `engine_binaries.sh`,
`engine_ios.sh` and `engine-ios.yml` read it, none carries a hash of its own;
the Kotlin has no version literal, and the
desktop daemon's `amuleVersion` equals the file's), the iOS engine pinned
there too (every source archive and both XCFramework zips with a SHA-256,
the URL on this repository's `amule-ios-{version}-{revision}` release, the
workflow publishing on that tag only after `engine_ios.sh check`, and
`tool/ios_patches/` holding patches only), the plugin's iOS package
(`Package.swift`'s checksums and URL equal to the properties', no binary
in what git would take from `ios/`, `LocalEngine/` ignored, `ios/` in the
identity guard, the engine bridge's three pigeon outputs named in *Stack*,
amuled's and amuleapi's addresses written only as the loopback constant and
put back at every start, the engine's folder excluded from backups and the
keychain item this-device-only), the TV's manifest and
Gradle file (`INTERNET`, the multicast permission, touchscreen, Leanback and
Wi-Fi not required, `LEANBACK_LAUNCHER`, a banner, no `<data>`, exactly the
two ABIs with `disable-abi-filtering`) and its `MainActivity` taking the lock
in `onStart` and leaving it in `onStop`, the phone's Gradle file (`minSdk 29`,
`minSdkVersion` counted with it, written once; `abiFilters` `arm64-v8a`
alone, every `abiFilters` statement read — `+=`, `=`, `.add(`, `.addAll(`,
the TV's two ABIs the same way; `useLegacyPackaging = true`) and both apps'
release builds going through `checkReleaseSigning` with no debug-key
fallback (the one `signingConfig` is `signingConfigs.findByName("release")`,
no `"debug"` string anywhere in the file, the task throws a
`GradleException` and nothing returns early with `return@`), both apps'
manifests with `allowBackup="false"` and `dataExtractionRules` whose
`cloud-backup` and `device-transfer` exclude every domain (the `device_*`
ones included) and include nothing, and their other source sets' manifests
touching none of it, every job of `.github/workflows/*.yml` with a
`timeout-minutes` (a reusable-workflow job aside) and every action — read
from the parsed YAML, so flow mappings, job-level `uses:` and the composite
actions of `.github/actions/**/action.yml` count — pinned to a 40-hex commit
with a `# v…` comment on each use, every image (`docker://` steps, job
`container:` and `services:`) pinned to a `sha256` digest, and `.fvmrc` and
the editor pin the same Flutter.

The TV's rules run in this suite, not in the TV's: one guard file over every
tree is less drift than a copy per app (the TV cannot import `package:mule/`,
so its own suite could not reuse this one), at the price of a TV rule going
red in `apps/mulo`. A root pure-Dart guard member, reading every app and
package, would remove that coupling; it is an open item.

One rule is held by review, not by a guard yet: every user-visible string
living in the `.arb` files. (Every stub provider having its override in
`bootstrap()` was the other; it is guarded now, from the stubs found in
`lib/providers/`.)

Guards that count occurrences read the source without comments — whole-line,
block and trailing ones, with strings respected (`'https://…'` is not a
comment): a trailing `// retry: noAutomaticRetry` used to count as the policy
passed.

A guard that scans a list asserts that the list is not empty. A scan that
reads zero files passes every time, and it is the quietest way to lose a rule —
the one that moved the Kotlin files, or deleted two providers, would never know.

Architecture that is only written down drifts; architecture with a test around
it changes as a decision. When one goes red, either move the code or change the
rule **in both places** — the test and this document — in the same commit. A
guard silently deleted to make a build green is the same as never having written
the rule.

It comes with the skeleton already populated, and it grows with the project: a
rule this document states and the guard test does not check is a rule that will
be broken. Each new guard carries a comment saying what it caught, or what it is
there to prevent — that comment is what stops the next person from deleting it.

#### Coverage

Read it with two corrections, or it flatters you:

- Exclude generated code. Tests pass through it without ever aiming at it, and
  it outnumbers the hand-written lines.
- `lcov.info` only contains files some test imported. A file nobody imports is
  absent from the denominator entirely — the easiest way to raise coverage is to
  delete a test. Count those files as zero and list them by name.

`tool/coverage.sh` does both, over the nine suites together (the two
apps', `apps/shared`'s and the six packages'): each suite measures its own code (`flutter test` writes only the root
package's files to its lcov), so a package file reached only by the app's tests
counts as unreached. The number worth improving is the second one.

#### MUST

- Assert the observable outcome, not the interaction, unless the interaction *is*
  the contract (a native call issued, a token refreshed once and not twice).
- Give a bug that was expensive to find a regression test that describes it. That
  is what turns a comment explaining a guard into something that stays true.
- Check a new test can fail: break the code it covers on purpose, watch it go
  red, put it back. A test that has never failed has never been verified.

  **Do it where it buys something, not on every test.** One deliberate break per
  *rule* under test is enough: when several tests cover the same decision,
  breaking that decision once reddens all of them and the rest of the batch is
  already verified. Spend the break on a test whose passing is suspicious — one
  that would stay green with the feature removed, one that asserts an absence,
  one whose fixture might already satisfy it — and skip it where a compile error
  would be the only failure, or where the assertion is a literal the code has no
  way to produce by accident. The point is evidence that the test discriminates,
  not a ritual per test.

#### NEVER

- Use `pumpAndSettle` — on a screen with a spinner it never settles, and a test
  that passes today because the spinner is not there yet breaks the day it
  arrives. Pump a fixed number of frames instead, through the helper in
  `test/support/pump.dart`. Guarded.
- Commit a golden without looking at the image. One approved unopened records
  a defect as the expected result, and from then on the test defends it.

---

### Layer Decision Rules

- Displays content or receives input → Screen / Widget
- Controls rendered state → Provider / Notifier
- Implements business behavior → Service
- Handles an external event → Service, started in `bootstrap.dart`
- Talks to the engine (`amuleapi`) or keeps its state → `packages/amule_api`
- Starts or governs the engine (gateway, desktop daemon, native side) →
  `packages/amule_engine`
- Lets an AI agent use the engine (MCP tools) → `packages/amule_mcp`
- Talks to a paired phone, or holds a rule both sides of home sharing
  share → `packages/amule_lan`; the phone's server → the engine plugin's
  Kotlin (`AmuleLan*.kt`)
- Plays a file on the TV with the platform's player →
  `packages/amule_player_media3`
- Shown on the TV → `apps/tv`; run by both apps (the home sharing client,
  the tokens, the font) → `apps/shared`, nothing more
- Reads or writes data → Repository
- Represents application data → Domain Model
- Converts external data → Mapper
- Creates or exposes dependencies → `bootstrap.dart` + Provider
