<p align="center">
  <img src="apps/mulo/assets/images/mulo_logo.png" alt="Mulo. logo" width="128" height="128">
</p>

<h1 align="center">Mulo.</h1>

<p align="center"><strong>Simple sharing, zero setup.</strong></p>

<p align="center">
  <a href="https://github.com/fedehsq/mulo/actions/workflows/ci.yml"><img src="https://github.com/fedehsq/mulo/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0-blue" alt="License: GPL-3.0"></a>
  <br>
  <img src="https://img.shields.io/badge/Android-10%2B%2C%20arm64-3DDC84" alt="Android 10+, arm64">
  <img src="https://img.shields.io/badge/iOS-26%2B%2C%20in%20progress-lightgrey" alt="iOS 26+, in progress">
  <img src="https://img.shields.io/badge/macOS-12%2B-555555" alt="macOS 12+">
  <img src="https://img.shields.io/badge/Windows-x64-0078D4" alt="Windows x64">
  <img src="https://img.shields.io/badge/Android%20TV%20%2F%20Fire%20TV-home%20sharing-FF9900" alt="Android TV / Fire TV">
</p>

An eD2k/Kad file-sharing client for people who do not want to learn what eD2k
and Kad are. Type what you are looking for, tap *Download*, find the file in
your `Download` folder. No servers to configure, no ports to open by hand, no
options you did not ask for.

One engine and apps that work together: the **Android phone** and the
**Mac** or **Windows PC** download, and at home the phone shares its finished
videos and music with the desktop and with a **Fire TV or Android TV**, which
play them. The apps are in English and Italian, and follow the device's
language. Use it for content you have the right to download and share.

Under the hood it is a Flutter front end for the engine of
[aMule](https://github.com/amule-org/amule): `amuled` (the eD2k and Kad daemon)
and `amuleapi` (a REST + SSE API in front of the daemon). The app starts both,
talks only to `amuleapi` on the device's loopback (`127.0.0.1:4713`), and keeps
the engine's own configuration out of sight.

<p align="center">
  <a href="https://github.com/fedehsq/mulo/releases"><strong>Download from the Releases page</strong></a>
  &nbsp;·&nbsp; <a href="#install">How to install</a>
</p>

## Screenshots

On the phone:

<p align="center">
  <img src="docs/images/search.png" alt="Search results" width="200">
  <img src="docs/images/downloads.png" alt="Active downloads" width="200">
  <img src="docs/images/settings.png" alt="Settings" width="200">
  <img src="docs/images/technical_details.png" alt="Technical details" width="200">
</p>

On the desktop, the same app in a window — downloads, and the files of a
paired phone:

<p align="center">
  <img src="docs/images/desktop_downloads.png" alt="Downloads in a desktop window" width="49%">
  <img src="docs/images/desktop_phone_files.png" alt="A paired phone's files, on the desktop" width="49%">
</p>

On the TV — the paired phones, and one phone's files:

<p align="center">
  <img src="docs/images/tv_phones.png" alt="The paired phones, on the TV" width="49%">
  <img src="docs/images/tv_phone_files.png" alt="A phone's files, on the TV" width="49%">
</p>

The images are rendered from test fixtures, not captured on a device (see
[docs/development.md](docs/development.md#testing)).

## Features

| | Android phone | iPhone (in progress) | macOS | Windows | Fire TV / Android TV |
| --- | :---: | :---: | :---: | :---: | :---: |
| Search eD2k and Kad, download | ✓ | ✓ (search tried on the Simulator) | ✓ | ✓ | — |
| Preview audio and video while downloading | ✓ | ✓ (Simulator) | ✓ | ✓ | — |
| Finished files copied to the Downloads folder, or one you choose | ✓ | to Files › On My iPhone, no choice | ✓ | ✓ (picker not yet tried) | — |
| Open a finished file / show it in its folder | open only | ✓ (share sheet, Files) | ✓ | ✓ | — |
| Notification when a file finishes | ✓ | not yet | ✓ | not yet | — |
| Engine keeps running in the background | foreground service | opt-in, while downloading (silent audio) | menu bar item | notification-area icon | — |
| Technical details: servers, Kad, actions | ✓ | ✓ | ✓ | ✓ | — |
| **Home sharing**: serve finished files on the home Wi-Fi | ✓ | ✓, while the app is open or kept running | — | — | — |
| **Home sharing**: play a paired phone's files | — | — | ✓ | ✓ | ✓ |
| Pair by QR code | scans it | scans it (open Camera yourself) | shows it | shows it | shows it |
| Stop a playback on another device | ✓ | ✓ | — | — | — |
| AI agent access ([MCP server](#use-from-an-ai-agent)) | — | — | ✓ | ✓ | — |

Linux is planned (the same desktop sidecar) but not built yet. **iOS is in
progress**: the app runs on an iPhone with iOS 26 or later, with the engine
inside the app. It is not on the App Store: you install it yourself, see
[Install](#install). Left alone, iOS pauses it about 30 seconds after you
leave it. A switch in Settings, «Continua a scaricare a schermo spento» (off
by default), keeps it downloading in the background with a silent audio
track, only while something is downloading: it uses much more battery, and
iOS can still stop it, for example during a phone call.

### In detail

- **Search** the eD2k and Kad networks at once, with category filters (video,
  music, documents, …) and results sorted by availability. Each result says in
  words how easy it is to get («Lots of people have it», «Few people have it»), and files
  whose name looks dangerous are hidden.
- **Downloads** with pause, resume and cancel, speed, time left, and a list of
  completed files grouped by type. A finished file is copied to
  `Download > Mulo` on Android, ready to open, and to `~/Downloads/Mulo` on
  macOS and `Downloads\Mulo` on Windows — on macOS an APFS clone, which
  takes no extra space; on the iPhone, a clone too, in Files › On My
  iPhone › Mulo. The engine shares its
  own copy, never what you put in that folder (if the app is denied the
  Downloads folder, the files stay in its own data folder, and the settings
  say so and show the path).
- **Preview while downloading**: play an audio or video file (MKV, WebM, MP4,
  AVI, MP3) before it has finished, to check it is the right one. The player
  seeks only inside the parts already on disk.
- **Save folder**: pick a different folder for the finished files' copies,
  on Android and macOS. On Windows the folder picker is built but not yet
  tried on a PC.
- **Sensible defaults**: Wi-Fi only by default (with a notice on metered
  Wi-Fi), speed profiles instead of KB/s fields, a stop when free space runs
  low, port mapping (NAT-PMP, PCP, UPnP) tried automatically.
- **Technical details** («nerd mode»), one tap on the connection status: the
  eD2k servers with users, files and ping, the Kad network, and the actions an
  experienced user expects (connect, add or remove a server, update the server
  list or the Kad nodes from a URL).
- **Automatic server priority**: the app ranks the eD2k servers by size and
  response time and writes their priorities, at most every 30 minutes; aMule's
  own autoconnect does the rest.
- **Home sharing** («Condividi in casa»): the phone serves its finished audio
  and video files to your desktop and TV on the home Wi-Fi, paired once with
  a QR code; «Sul telefono» on the desktop plays them.
- **A TV app** for Fire TV and Android TV («Mulo. TV»), driven by the remote:
  pair it with the phone, browse its finished files, play them.
- **Use from an AI agent**: an MCP server lets an agent such as Claude Code
  search and manage downloads on the desktop engine (see
  [below](#use-from-an-ai-agent)).

## Home sharing

The phone runs the engine and serves its finished audio and video files; the
other devices only play. Pairing is done once, with a QR code the desktop or
the TV shows and the phone's camera reads. On the iPhone open the Camera app
(or the Control Center's code scanner) yourself: iOS lets no app open it. The
iPhone serves while the app is open; with «Continua a scaricare a schermo
spento» on, also while a device is playing with the screen locked.

```mermaid
flowchart LR
  net(("eD2k / Kad")) <--> phone["Android phone or iPhone<br>engine + home sharing server"]
  phone -- "home Wi-Fi<br>HTTPS, certificate pinned at pairing" --> mac["Mac"]
  phone -- "home Wi-Fi" --> pc["Windows PC"]
  phone -- "home Wi-Fi" --> tv["Fire TV / Android TV"]
```

The phone shares only on Wi-Fi networks where a pairing was completed, only
while sharing is on in its settings, and only with devices it paired with;
its upload to the P2P networks is lowered while something plays. The design
and the protocol are in
[docs/plans/home_streaming.md](docs/plans/home_streaming.md) and
[docs/plans/home_streaming_protocol.md](docs/plans/home_streaming_protocol.md).

## Install

Download the file for your device from the
[Releases](https://github.com/fedehsq/mulo/releases) page.

- **Android** (`Mulo-<version>-android-arm64.apk`): Android 10 or later, on
  an arm64 phone (almost every phone of the last years; the app does not
  exist for others). Open the APK and, when asked, allow your browser or file
  manager to install unknown apps.
- **macOS** (`Mulo-<version>.dmg`): macOS 12 or later. Drag the app into
  Applications. The app is not signed with an Apple Developer ID, so the
  first time macOS refuses to open it: open System Settings → Privacy &
  Security, scroll to the message about the app and choose **Open Anyway**.
  This is needed once. The first time you pair a phone for home sharing,
  macOS asks whether the app may find devices on the local network: allow
  it. Start it from Applications, not from the DMG: run from a read-only
  place (the DMG, or a copy macOS runs from a temporary read-only location
  because it was not moved with the Finder) the app cannot unblock its own
  engine. If it still says the engine could not start, run
  `xattr -dr com.apple.quarantine /Applications/Mulo.app` in Terminal (with
  the app's actual path, if it is not in Applications) and reopen it.
- **Windows**: the installer, `Mulo-<version>-windows-setup.exe`, is the
  recommended way. It installs for your user only, into
  `%LOCALAPPDATA%\Programs\Mulo`, without asking for an administrator, and
  adds the app to the Start menu (a desktop shortcut is optional); a new
  version installs over the old one. Uninstalling it (Settings → Apps)
  removes the program and keeps your data: the engine's folder, the paired
  phones and the copies in `Downloads\Mulo` stay. The zip,
  `Mulo-<version>-windows-x64.zip`, is the portable version: extract the
  folder anywhere and run `Mulo.exe` (keep it next to its files). Neither is
  signed, so SmartScreen warns about an unknown publisher: choose **More info
  → Run anyway**. Windows Defender Firewall then asks whether «aMule eDonkey/Kademlia client» may
  accept connections — allow it, or other peers cannot connect to you. The
  first time you pair a phone for home sharing, Windows asks again, to let
  the app through the firewall: allow it. On a network marked **Public** the
  pairing fails until you make the network private. If
  Windows says `VCRUNTIME140.dll` is missing, install Microsoft's Visual C++
  Redistributable (x64).
- **iPhone** (`Mulo-<version>-ios-unsigned.ipa`): iOS 26 or later. The app
  is not on the App Store, and the IPA is **unsigned**: it cannot be
  installed as it is. An app that signs it with *your own* Apple ID (a free
  one is enough) installs it:
  [SideStore](https://docs.sidestore.io/docs/installation/prerequisites),
  set up once with a computer, or AltStore Classic with AltServer on a
  computer; in either, add the IPA. A free Apple ID allows three such apps
  at a time, the installer itself included. In SideStore you can instead add this source,
  which offers each new release as an update:
  `https://github.com/fedehsq/mulo/releases/latest/download/sidestore-source.json`.
  Or build it yourself with Xcode (see
  [docs/development.md](docs/development.md#ios)). With a free Apple ID the
  install lasts **7 days**: SideStore and AltStore refresh it for you before
  then (keep that working), Xcode means building it again. A refresh keeps
  your downloads and settings. Never use **Delete App** («Elimina app») under
  Settings › General › VPN & Device Management: it deletes the app *and* its data,
  downloads in progress included. The first time, iOS asks whether the app
  may find devices on the local network: allow it — the engine asks your
  router to open its ports, and home sharing needs it. iOS pauses the app
  about 30 seconds after you leave it; to keep downloading with the screen
  off, turn on «Keep downloading with the screen off» («Continua a
  scaricare a schermo spento») in Settings — off by default, because it
  costs much more battery, and iOS can still stop it. Finished files are copied to
  Files › On My iPhone › Mulo. Not on the iPhone yet: a notification when a
  file finishes.
- **Fire TV and Android TV** (`Mulo-TV-<version>.apk`): the TV app plays
  the finished files of a phone on the same Wi-Fi that runs the phone app. Sideload the
  APK (for example with an app such as Downloader, after allowing it to
  install unknown apps, or with `adb install`). To pair it, scan the QR code
  the TV shows with the phone's camera.

## Use from an AI agent

`packages/amule_mcp` is an [MCP](https://modelcontextprotocol.io) server over
stdio: an agent such as Claude Code can search, download and manage
downloads on the engine the app runs. Desktop only for now.

```sh
fvm dart compile exe packages/amule_mcp/bin/amule_mcp.dart -o ~/bin/amule_mcp
claude mcp add amule -- ~/bin/amule_mcp \
  --keychain-account mule.desktop_engine_secrets \
  --launch-app /Applications/Mulo.app
```

On Windows, in one line, with the paths written out:

```sh
claude mcp add amule -- C:\path\to\amule_mcp.exe --keychain-account mule.desktop_engine_secrets --secure-storage-file C:\Users\<you>\AppData\Roaming\com.fedeveloper\Mulo\flutter_secure_storage.dat --launch-app C:\path\to\Mulo.exe
```

It reads the engine's password from the app's secrets. On macOS that is the
keychain item, and macOS asks at every start of the server — choose **Allow**, not «Always Allow», which would
let any program read it through `security`; on Windows it decrypts the
app's secrets file, with no prompt. If the engine is not running it
opens the app behind your windows and waits for it. The tools, the options and
what is left out on purpose are in
[its README](packages/amule_mcp/README.md).

## How it is built

The repository is a pub workspace: two apps and the code they share under
`apps/`, and five packages under `packages/` that they are assembled from.

```text
  apps/mulo  phone and desktop             apps/tv  Fire TV, Android TV
  UI, Riverpod, routing, theme, l10n       pair, list, play: no engine
     │                                        │
     ├──────────────► apps/shared ◄───────────┤  home sharing client, tokens, font
     ├──────────────► amule_lan ◄─────────────┤  pinned HTTPS to a paired phone
     ├──────────────► amule_player ◄──────────┘  the player (media_kit)
     │
     ├──► amule_engine   Flutter plugin: starts the engine; on Android
     │         │         also the home sharing server (Kotlin, TLS),
     │         │         on iOS its TLS front (Swift) before amule_lan's server
     ▼         ▼
     amule_api   pure Dart ◄──── amule_mcp   MCP server, its own process
         │ HTTP + SSE, 127.0.0.1:4713
         ▼
     amuleapi ──── EC, 127.0.0.1:4712 ────► amuled ──► eD2k / Kad
```

`apps/shared` uses `amule_lan` and `amule_player` itself; `amule_engine` and
`amule_lan` do not see each other (the app maps one onto the other).

| Package | What it is | License |
| --- | --- | --- |
| [`packages/amule_api`](packages/amule_api) | Pure Dart client for `amuleapi`: hand-written retrofit interface and DTOs, domain models, repository, and the services that keep the engine's state (SSE sync, search, server priority). | MIT |
| [`packages/amule_engine`](packages/amule_engine) | Flutter plugin that starts and governs the engine: an Android foreground service (Kotlin, pigeon bridge, port mapping, file export, the home sharing server) or a desktop sidecar process, the per-install secrets, and the preview's loopback stream server. | GPL-3.0 |
| [`packages/amule_player`](packages/amule_player) | The preview player: a gateway over media_kit (libmpv + FFmpeg) and a widget whose seek bar stays inside the ranges already downloaded. | MIT |
| [`packages/amule_lan`](packages/amule_lan) | Pure Dart client for home sharing: QR pairing, a certificate-pinned HTTPS client, mDNS discovery, and the loopback proxy the player reads a phone's file through; and the iPhone's sharing server, behind the plugin's TLS front. | MIT |
| [`packages/amule_mcp`](packages/amule_mcp) | An MCP server over stdio, so an AI agent can search and download on the engine the desktop app runs (see below). | MIT |
| app ([`apps/mulo`](apps/mulo)) | UI, state, routing, theme, translations, branding. It calls `AmuleEngine.start` once, from `lib/bootstrap.dart`. | GPL-3.0 |
| TV app ([`apps/tv`](apps/tv)) | «Mulo. TV»: pairs with a phone, lists its finished files and plays them, driven by the remote. No engine. | GPL-3.0 |
| [`apps/shared`](apps/shared) | What the two apps run in common: the home sharing client's services, the paired phones in the keychain, the colour tokens and the font. It carries the apps' identity, so it lives in `apps/`, not `packages/`. | GPL-3.0 |

The engine binaries are **not** in the repository. Their version and the
SHA-256 of every artifact live in one file,
[`packages/amule_engine/amule_release.properties`](packages/amule_engine/amule_release.properties),
and the build fetches and verifies them from the aMule release. What `amuled`
and `amuleapi` actually do, as opposed to what their documentation says, is in
[docs/vendor/amule.md](docs/vendor/amule.md). What each library is for, and why
that one, is in [TECH-STACK.md](TECH-STACK.md).

Building, running, testing and releasing from source are in
[docs/development.md](docs/development.md); how to contribute, in
[CONTRIBUTING.md](CONTRIBUTING.md).

## License

- The app is licensed under the **GNU General Public License v3.0** — see
  [LICENSE](LICENSE).
- `packages/amule_engine`: GPL-3.0 ([its LICENSE](packages/amule_engine/LICENSE)).
  `apps/tv` and `apps/shared`: GPL-3.0, the root [LICENSE](LICENSE).
  `packages/amule_api`, `packages/amule_player`, `packages/amule_lan` and
  `packages/amule_mcp`: MIT
  ([amule_api's LICENSE](packages/amule_api/LICENSE),
  [amule_player's LICENSE](packages/amule_player/LICENSE),
  [amule_lan's LICENSE](packages/amule_lan/LICENSE),
  [amule_mcp's LICENSE](packages/amule_mcp/LICENSE)).
- Third-party software shipped in the app builds — the aMule engine
  (GPL-2.0-or-later), and the preview player's native libraries: media_kit
  (MIT), libmpv and FFmpeg (LGPL, dynamically linked) and others — is listed in
  [NOTICE](NOTICE) and, per platform, in
  [packages/amule_player/NOTICE](packages/amule_player/NOTICE).
- The Plus Jakarta Sans font is under the SIL Open Font License
  ([apps/shared/assets/fonts/OFL.txt](apps/shared/assets/fonts/OFL.txt)).

This app is not affiliated with the aMule project.

## Legal note

This app is a tool for sharing files over public peer-to-peer networks. Like any
such tool, it shares the files you download with other people while it runs,
and the people you exchange files with can see your IP address. **You are
responsible for what you search for, download and share**: respect copyright
and the laws of your country, and download only content you have the right to
obtain. The authors do not host, index or control any content on the eD2k or
Kad networks.
