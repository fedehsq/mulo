# Home streaming — design plan

Status: **items 1 and 2 of *Phases* done** — the phone serves its finished files to the
desktop and, since 2026-11-17, to the TV app ([tv_app.md](tv_app.md)); tried
on devices on 2026-11-16 (`docs/vendor/android_lan_server.md`). What was built
is described in CLAUDE.md, *Home sharing*, which wins where it differs from
this page. *Files still downloading* (app open) is not started, and the
web page (item 3) is for later.
Agreed with the owner on 2026-11-15, after one independent review. The protocol, written for item 1 and revised 2026-11-16 with the
owner's answers, is [home_streaming_protocol.md](home_streaming_protocol.md);
where the two differ, the protocol wins.

## The feature

The person downloads music and video on the phone with Mulo. and wants to
play them later on another device on the home network: the Mac, a Fire TV,
any screen at hand.

## Decisions

- **Our own clients, with pairing — not DLNA first.** DLNA has no
  authentication: anyone on the Wi-Fi would see the list. The rest of the
  project is loopback-only, and a client of ours can pair. DLNA may come later
  as an opt-in compatibility mode for smart TVs and VLC, off by default.
- **First client: Mulo. desktop**, a «Sul telefono» section reusing
  `packages/amule_player`. Fire TV / Android TV after that, as a Flutter app
  with a remote-control UI.
- **In background the phone serves finished files only** — the originals in
  `Incoming`, not the copies. Files still downloading are served only while
  the phone app is open (*Files still downloading*, under *Phases*).
- **«Ferma» stops everything**, sharing included. Sharing turned on again
  in Settings with the engine stopped keeps the service up with `amuled`
  stopped, only to serve, and the notification says so.
- **Only on networks where a QR pairing completed** (privacy): elsewhere
  sharing pauses, and the app says why. A network is recognised by a hash of
  its addressing, with no location permission — a convenience filter, not a
  security boundary (the token is), and one that common ISP router defaults
  can confuse.
- **Pairing by QR only**: the client shows it, the phone scans it with the
  system camera.
- **Multiplatform where it is not a kludge.** The client side is shared Dart;
  the phone's server is Kotlin, because on Android only Kotlin can reach the
  files (see *Rejected*).
- **The Mac does not serve.** Only the phone does.
- **TV clients are an APK, not a web page** (2026-11-16). A browser plays
  little of what eD2k carries (MKV/AVI, AC3/DTS audio; HEVC depends on the
  device) and cannot pin a self-signed certificate, so pairing would not hold.
  mpv plays everything. A read-only web page for devices where nothing can be
  installed (Tizen, webOS, a friend's PC) is left for later, within the
  browser's formats.

## Phases

1. **Phone → Mulo. desktop** — *done* (2026-11-16). Both halves together,
   since neither can be tried alone: the phone's Kotlin server, pairing, the
   «Condividi» toggle and paired-devices list; the new pure-Dart client
   package; the desktop's «Sul telefono» section. This is where the protocol
   and the security are born.
2. **A separate APK for Fire TV / Android TV** — *done* (2026-11-17,
   [tv_app.md](tv_app.md)). In the same repository (a second Flutter app in
   the workspace) reusing the client package and `amule_player`: no engine,
   `armeabi-v7a` as well as `arm64-v8a`, its own package id and name, a
   remote-control UI. Distribution: Amazon Appstore or sideload.
3. **The read-only web page** — *later*, for devices where nothing can be
   installed.

**Files still downloading** — *not started*: a file in progress served
while the phone app is open (see *Phone — Kotlin*).

A side effect, not a goal: since the client lives in the app, a second
Android phone running Mulo. could browse the first one's files with the same
section.

## Bandwidth

The phone's Wi-Fi is the bottleneck. Measured on the test phone (Galaxy A15,
Helio G99) on 2026-11-16: 2.4 GHz, 802.11n, link 86/65 Mbit/s — roughly 30–40
Mbit/s of real throughput, 15–25 when the TV shares the same air.

| File | Typical bitrate | 2.4 GHz | 5 GHz |
|---|---|---|---|
| 1080p x264/x265 (the common eD2k case) | 4–15 Mbit/s | smooth | smooth |
| 1080p Blu-ray remux | 25–40, higher peaks | stutters | ok |
| 4K x265 web-dl | 15–25 | borderline | smooth |
| 4K remux | 50–100+ | no | borderline |

`amuled`'s own uploads compete for the same Wi-Fi: lowering them while a
stream runs (the existing speed profile) is worth considering. TLS costs
nothing measurable (AES in hardware). On the playing side media_kit decodes in
hardware by default (`auto-safe` on Android, `auto` on the desktop).

## Architecture

```text
 Phone (Android, Kotlin)                      Client (desktop, TV)
 ───────────────────────                      ────────────────────
 NsdManager announce        ── mDNS ──▶       discovery
 pairing endpoint           ◀── code ──       pairing UI
 HTTPS listener (pinned)    ◀── HTTPS ──      pinned HttpClient
                                                 ▲
                                               loopback proxy (127.0.0.1, token)
                                                 ▲
                                               mpv (amule_player), unchanged
```

### Phone — Kotlin, in `packages/amule_engine`

- An HTTPS listener inside `AmuleForegroundService`: a minimal HTTP/1.1 over
  `SSLServerSocket` (`GET`/`HEAD`, one byte range, a bearer token), with a
  self-signed key generated in `AndroidKeyStore` (not exportable). No
  NanoHTTPD: barely maintained, and the surface needed is small.
- Request parsing, the range decision, the auth decision and the pairing
  limiter are top-level pure functions, tested with plain JUnit — the split
  CLAUDE.md asks of native code.
- Files are addressed by an **opaque id** (a hash of the original's
  signature), resolved on the phone to the finished file in `Incoming` only.
  Never a name or a path from the request.
- `NsdManager` announces the service, only so a paired client finds the phone
  after an IP change: a random instance name, and a TXT record with the
  protocol version only.
- Listens only while sharing is on, the service runs, and the Wi-Fi is a
  known network; stops on cellular. «Ferma» turns it off. Holds the
  `WifiLock`/`WakeLock` while a stream runs, and lowers `amuled`'s upload
  meanwhile.
- *Files still downloading* (app open): Kotlin reverse-proxies to the Dart
  `PreviewStreamServer` on loopback, reusing the preview's readiness and held
  reads. Contention with the phone's own preview (one `PreviewSession` at a
  time, the priority raise) to be decided then.

### Client — a new pure-Dart package

- Protocol models and the client.
- The **pinned `HttpClient`**: pinned by the certificate's SHA-256 in
  `badCertificateCallback`, never by host, so a changed IP does not matter;
  one client per paired device; `findProxy` forced to a direct connection.
  Built through a factory injected from `bootstrap()` (see *CLAUDE.md
  changes*). A certificate that does not match the pin gets no token and no
  silent re-pairing: the phone counts as not found, with a hint to scan a new
  QR if it was reset.
- The **loopback proxy** for mpv, on the preview server's model: one session,
  `127.0.0.1`, a port chosen by the system, a 128-bit token in the path,
  compared in constant time. It passes `Range` through and relays `206`, `416`
  and `Content-Range` verbatim; closes the upstream response when mpv's socket
  closes; no idle timeout on bodies (held reads, for *Files still downloading*). mpv keeps
  `protocol_whitelist=[http,tcp]` and the whole `mpvOptionsFor` arrangement
  untouched — mpv's own `tls-ca-file` could not pin a fingerprint anyway.
- QR pairing (a short-lived pairing listener on the LAN) and discovery
  (`multicast_dns`).
- Pure Dart, with the allow-list import guard and the identity guards of the
  other packages.

**Keeping Kotlin and Dart in step:** shared JSON fixtures of every request and
response, read by both `dart test` and the JUnit suite.

### App

- Phone: the «Condividi» toggle, the list of paired devices (revoke), and
  the confirmation screen a pairing link opens.
- Desktop: the «Sul telefono» tab, the pairing QR, the paired devices in the
  keychain through a repository in `lib/repositories/`, and
  `PreviewPlayerView` with `available` covering the whole file for a finished
  one.

## Pairing and security

Details and the security bound are in the protocol, §6–§7.

- **Pairing by QR**: the client opens a pairing listener on the LAN for two
  minutes and shows a QR with a deep link (the app's scheme, host `lan`,
  path `/pair`; the secret is moved out of the router at once): its address,
  port, name and a one-time 128-bit secret. The phone scans it with the
  system camera — no camera library, no permission. The link never pairs by
  itself: it opens a confirmation screen, which proceeds only if sharing is
  on, the client is on the phone's Wi-Fi subnet, and the person confirms. The
  phone then announces its address and certificate fingerprint to the client,
  authenticated by an HMAC with the secret; the client claims its token over
  TLS pinned to that fingerprint, proving the secret with a second HMAC. The
  secret never crosses the network. Whoever sees the QR in those two minutes
  and can take over the client's address on the LAN could win the claim; the
  real client then fails visibly. This replaces the earlier 6-digit code
  and fingerprint comparison, which were open to code guessing and to
  grinding a short fingerprint.
- **Tokens**: one per client, 256 bits; the phone keeps only its hash and a
  name, in `noBackupFilesDir`, outside backups. Revocable from the phone's
  list and by «forget» on the client; a revoked token gets `401` and is never
  re-paired silently. A wiped phone has a new certificate: the client sees a
  pin mismatch, not a `401`.
- **What a stranger on the Wi-Fi sees**: on a network where a pairing
  happened (or one whose router defaults collide with it), an mDNS record
  and a TLS port that answers `401` to everything; elsewhere, nothing.

## Multiplatform, component by component

| Component | Language | Runs on |
|---|---|---|
| HTTPS server, range, pairing, tokens, certificate | Kotlin | Android only |
| mDNS announce | Kotlin | Android only |
| Protocol models, client, pairing client | pure Dart | everywhere |
| Pinned client, loopback proxy | Dart (`dart:io`) | every native platform |
| Discovery | Dart **plus native patches** | Linux/Windows likely fine; macOS flaky → `NSNetServiceBrowser` over the desktop shell bridge; Android/Fire TV need a `MulticastLock` |
| Paired devices storage | `flutter_secure_storage` | Android, macOS, Windows, Linux (libsecret) |
| Player | `amule_player` (media_kit) | Android, macOS, Windows, Linux — each platform's carrier pinned |
| UI | Flutter | shared phone/desktop; Fire TV needs its own D-pad screens |

Roughly 70% of the new code is shared Dart, 25% Android-only Kotlin, the rest
native discovery patches. The weak spot is mDNS, not the server.

Per device: the Mac is ready apart from discovery and the local network
permissions; Windows and Linux wait for the app's runners; a Fire TV client
carries no engine, so it can and must ship `armeabi-v7a` too (many Fire TVs
run a 32-bit userspace), unlike today's arm64-only app.

## Open points

Settled in the protocol: sharing after «Ferma» and during the Wi-Fi-only
suspension (§5.2), the locks (§5.3), stream limits (two per client, four in
all, §10), IP changes (last address, then mDNS, then a new QR, §11), and
Android's local-network permission (not needed at target 36; required at
37, §4.3). Still open:

- macOS Local Network privacy: `NSLocalNetworkUsageDescription` and
  `NSBonjourServices` in `Info.plist`.
- The device checks listed in the protocol's §15 (deep-link delivery,
  TLS 1.3 with a keystore key, `NsdServiceInfo.setNetwork`, macOS mDNS, the
  100 KiB/s upload cap).

## CLAUDE.md changes it will need

Each with its guard, in the same commit as the code:

- An exception to the loopback-only stance for the LAN listener.
- A second keychain user (the desktop's paired devices): the import is pinned
  to `EngineSecretRepository` today; `lib/repositories/` stops being empty and
  gets its non-empty check; *Persistence* gains the store.
- The pinned `HttpClient`: a factory built in `bootstrap()`, named in the
  "one HTTP client" rule.
- The new package in the tree, the stack and the guards (pure Dart,
  allow-list, no app identity).
- Any new pigeon surface (the share toggle and pairing state) named under
  *Native bridges*.
- The sharing port and service type in `AmuleEngineConfig`, passed by the
  app from `amule_lan`'s constants (the plugin knows no default and does not
  depend on `amule_lan`), kept explicitly out of the `AmuleEndpoints` guard.
- Two LAN exceptions to loopback-only: the phone's server and the client's
  short-lived pairing listener. The app's deep-link scheme for pairing, held
  equal in the manifest and `Env`.
- A `docs/vendor/` page for whatever the clients and `NsdManager` actually do
  when tried.

## Rejected

- **A pure-Dart server on the phone, hosted by a headless FlutterEngine in
  the foreground service.** Finished copies are MediaStore rows or SAF
  documents, with no path Dart can open (minSdk 29, no storage permission);
  every read and the export ledger would go through a native bridge, leaving a
  Dart HTTP shell over Kotlin file I/O. The second engine also auto-registers
  every plugin (a second `EngineBridge` on the global listeners), needs a Dart
  boot on sticky restarts that today need none, and makes a second
  composition root in the same process. (The phone now serves only the
  originals in `Incoming`, which are real files; the rejection stands on the
  second engine, the sticky restarts, and the service serving after «Ferma»
  with no Dart.)
- **mpv talking HTTPS directly**: it cannot pin a fingerprint, and would need
  `https,tls` in its protocol whitelist.
- **Chromecast**: the Cast SDK is proprietary, and Fire TV does not speak it.
- **The Mac as a server**: no need for it yet, and it would bring back the
  Dart server.
