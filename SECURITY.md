# Security policy

## Reporting a vulnerability

Please **do not open a public issue** for a security problem. Report it
privately through GitHub's
[private vulnerability reporting](https://docs.github.com/en/code-security/security-advisories/guidance-on-reporting-and-writing-information-about-vulnerabilities/privately-reporting-a-security-vulnerability):
the *Security* tab of this repository, then *Report a vulnerability*
(<https://github.com/fedehsq/mulo/security/advisories/new>).

Include what you found, how to reproduce it, the platform (Android version and
device, Fire TV or Android TV model, or macOS or Windows version), and the impact you expect. You will get an
acknowledgement, and a fix or an explanation, as soon as the maintainers can
manage — this is a volunteer project, with no guaranteed response time.

There is **no bug bounty**.

## Supported versions

Only the latest code on `main` is supported. There are no maintained release
branches.

## Scope

Mulo. runs a P2P engine on the user's device and talks to it over the loopback
interface; with home sharing on, the phone also serves its finished files to
the person's paired devices on the home Wi-Fi. The areas where a report is
most valuable:

- **The loopback API password.** `amuleapi` listens on `127.0.0.1:4713` and
  `amuled`'s External Connections port on `127.0.0.1:4712`, which any app on
  an Android phone, or any program of the user on a desktop, can reach. Access
  is protected by secrets generated per install: on Android by the plugin's
  Kotlin side (`AmuleSecretStore.kt`, kept in `noBackupFilesDir`), on the
  desktop by `EngineSecretRepository` (on macOS the login keychain; on
  Windows `flutter_secure_storage`'s file under `%APPDATA%`, encrypted with
  DPAPI for the user). The MCP server (`packages/amule_mcp`) reads the same
  secret, read-only: from `AMULE_API_PASSWORD`, with `/usr/bin/security` on
  macOS (a keychain prompt each time it starts), or by decrypting that file
  with PowerShell's DPAPI on Windows. A way to read, predict, reuse or bypass
  those secrets — or to reach the API without them — is in scope.
- **The preview stream server.** While a preview is open, the app serves the
  file being downloaded on a loopback HTTP server: `127.0.0.1`, a port chosen
  by the system, a 128-bit random token in the path compared in constant time,
  one file only, `GET`/`HEAD` with a single byte range, and no filesystem path
  taken from the request. Reading another file, guessing the token, or using
  the server after its session has closed is in scope.
- **Home sharing.** The phone's server (Kotlin, in the engine plugin) speaks
  TLS 1.3 only, with a self-signed key kept in Android's keystore, bound to
  the Wi-Fi address — never all interfaces — on port 4714, and runs only
  while sharing is on and the Wi-Fi is a network where a pairing completed.
  It lists only finished audio and video files, under opaque ids, and every
  route but the pairing claim wants a 256-bit bearer token, of which it keeps
  only the SHA-256. Pairing is by QR code only: the desktop or the TV shows a
  link with a 128-bit secret that never crosses the network, and opens a
  plain-HTTP listener on its private addresses, for at most 120 s, that
  accepts only an announce authenticated with that secret; the client then
  pins the phone's certificate fingerprint, trusts no certificate authority,
  and claims its token over TLS with a proof derived from the secret. A
  pairing link opened from anywhere else only shows a confirmation screen.
  Reading a file or the list without a token, reaching a file outside the
  list, getting a certificate pinned or a token issued without the QR's
  secret, the server listening beyond the Wi-Fi address, or a token leaving
  the device it was issued to is in scope.
- **The engine binaries' supply chain.** The build fetches `amuled` and
  `amuleapi` from the aMule release and checks them against the SHA-256 values
  in `packages/amule_engine/amule_release.properties`. A way to make the build
  accept a different binary is in scope.

### Accepted risk: decoding untrusted media

The preview player decodes media that came from strangers with FFmpeg (inside
libmpv, through media_kit) **in the app's process**, so a decoder bug is a bug
in the app's process. This is accepted: a separate process or a platform
player would give up the control over HTTP holds and reloads the preview
depends on, and the input is a file the person chose to download and would
open anyway. What keeps it bounded: media_kit pinned to exact versions, one
player behind one gateway, a player that exists only while the preview screen
is open, and mpv/FFmpeg options that restrict the protocols to `http`/`tcp` and
disable following references, so a hostile file cannot make the player open
anything else (details in [CLAUDE.md](CLAUDE.md), *The preview*).

A memory-safety bug in FFmpeg or libmpv themselves should be reported
upstream. A way to escape the restrictions above — to make the player open a
local file or another host — is in scope here.

### Accepted risks: home sharing

- Whoever sees the pairing QR during its 120 s and is active on the same
  network can race the pairing (by spoofing the announce): the phone then
  holds a token under the client's name, the real client fails visibly, and
  the entry can be revoked from the phone's list. The QR is a credential, and
  is shown only on the person's own screen.
- A pairing link from a web page or another app reaches only the
  confirmation screen; the person's tap is the guard.
- The phone recognises a known network by a hash of its addressing, and two
  networks with the same router defaults collide: sharing can turn on, as an
  mDNS record and a TLS port answering `401`, on a network that is not the
  person's. The token, not the network, is the boundary.
- The certificate on port 4714 is a stable identifier, as any TLS server's
  is.
- The client decodes the phone's files in its own process, as the preview
  does (above).
- An unlocked phone in someone else's hands, and a compromised paired
  client, are out of scope.

### Out of scope

- The behaviour of the eD2k and Kad networks and of aMule itself: other peers
  see your IP address, and shared files are visible to the network, by design.
  Vulnerabilities in `amuled` or `amuleapi` belong to the
  [aMule project](https://github.com/amule-org/amule).
- Attacks that require root on the device, or an already-compromised user
  account on the desktop.
- Content found on the networks.
