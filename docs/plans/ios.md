# iOS — feasibility study and plan

Status: **phases 0–6 done** (`docs/vendor/ios.md`; sections 14–19), phase
4's hour with the screen locked and phase 6's pairing and playback pending
for the owner (sections 17 and 19). Written
on 2026-12-06, after a time-boxed spike on the iOS Simulator (section 10),
then reviewed the same day with the owner's decisions folded in (section 13, and the review notes at
the end). The question: can the whole app — searching and downloading on the
iPhone itself, not just acting as a remote — run on iOS, and with which
compromises? The owner has a free personal team and an Apple Development
certificate, an iPhone 17, the Simulator and a Mac with Xcode (27.2 at the
time of writing, iOS SDK 27.2). The app will **never be published** on any
store, and there will be **no paid developer account**: it is installed by
the owner with Xcode, and by anyone else who wants it through SideStore or
AltStore. App Review therefore does not apply. What still applies is what iOS
enforces at run time, and what a free team can sign. The minimum is
**iOS 26**.

## 1. Verdict

**Feasible with compromises, on the free account** — the only account there
will be. Nothing in this plan depends on a paid one.

Three facts decide it:

1. **The engine runs inside an iOS app.** iOS lets no third-party app start a
   child process (`fork`, `posix_spawn`, `system`, `popen` all fail,
   [DevForums 706855](https://developer.apple.com/forums/thread/706855),
   [cocoa-dev 2013](https://lists.apple.com/archives/cocoa-dev/2013/Oct/msg00546.html)),
   so `amuled` and `amuleapi` must run as code inside the app's own process.
   The spike did exactly that. It built aMule (master `b2cb64f`) with wxBase
   3.3.4, Crypto++ and Boost for the arm64 Simulator, with 15 changed lines.
   It then ran `amuled` and `amuleapi` **as two dylibs inside one sandboxed
   UIKit app**, each on its own thread. The engine connected to eD2k and Kad,
   `GET /api/v1/health` answered `ec_connected: true` on the app's loopback,
   and a REST search returned 752 results. That is the same REST surface
   `amule_api` already talks to. The real build pins **3.2.0**, like the
   other platforms (section 10, *Which aMule*).
2. **Downloads progress while the app is open. Away from it, they progress
   only through a keep-alive that iOS tolerates but does not promise.** iOS
   suspends a backgrounded app within seconds. A free team *can* sign every
   background mode (Apple's
   [supported-capabilities table](https://developer.apple.com/help/account/reference/supported-capabilities-ios):
   "Background modes" is ticked for the free "Apple Developer" tier; the
   `audio` mode is an `Info.plist` key, not an entitlement). A silent audio
   session keeps the process and its sockets alive, because the system does
   not suspend an app with an active audio session. But a CPU monitor kills
   background apps that exceed roughly 80% CPU over 60 s, memory limits are
   tighter, a phone call interrupts the audio, and the radio stays awake,
   which drains the battery. Network Extension and VoIP push, the two "real"
   long-running mechanisms, are **not available to a free team** (same table:
   "Network extensions" and "Push notifications" are not ticked for it). The
   owner chose the opt-in audio keep-alive (section 13, decision 1).
3. **Distribution is self-install only, and that is enough.** With Xcode and
   the free team a build lasts 7 days, and at most 3 sideloaded apps can be
   active per device. Other people install an unsigned IPA from the GitHub
   release with SideStore, which re-signs it with their own free Apple ID
   every 7 days (section 7).

What is **not possible** on iOS, said plainly:

- Running the engine as a separate process, or keeping it running
  indefinitely by any documented mechanism. The closest workable thing is the
  opt-in audio keep-alive (section 3).
- UPnP port mapping. It needs SSDP multicast, which on iOS requires the
  managed `com.apple.developer.networking.multicast` entitlement
  ([TN3179](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)),
  which only a paid team can even request. NAT-PMP and PCP are plain unicast
  to the router and remain possible.
- High ID on cellular. Carrier-grade NAT puts the iPhone at Low ID there, as
  it does Android phones today.
- Restarting a crashed or hung engine without restarting the app. A crash in
  `amuled` is a crash of the app, and a hung engine thread cannot be killed.
  The desktop's watchdog has no equivalent on iOS.
- A clean engine shutdown in the common case. iOS ends a suspended app with
  `SIGKILL` (memory pressure, the person swiping it away, an update), so
  `amuled` exits the way it does on Windows' `taskkill /F`: no exit save
  (section 2, C10).
- Opening the Camera app from the app. The phone side of pairing reads the
  QR with the **system camera** (CLAUDE.md, *Home sharing*), and iOS offers
  no public way to launch it: the person opens Camera or the Control Center
  code scanner, and the camera hands the link to the app (section 6).

## 2. Compromises, listed

| # | Compromise | Why |
|---|---|---|
| C1 | Downloads run while the app is in the foreground. Leaving the app pauses them within ~30 s, unless the person turns on the opt-in "keep downloading in the background" switch | iOS suspends apps (section 3) |
| C2 | The background mode costs battery and can still be stopped: by a phone call, by the CPU monitor while a large file is being hashed, or by jetsam. The switch says so | Run-time limits of the audio keep-alive |
| C3 | «Ferma» disconnects the networks and pauses everything. It does not end the engine, which ends only with the app. **Decided** (section 13). Its listening socket stays bound; amuled is set to accept no connection and to upload at most 1 KiB/s while stopped, and that is restored on «Avvia» (section 15) | Re-entering `amuled`'s `main` a second time in one process is unverified (global state, wx init), and wx's `ExitMainLoop` did not end the loop in the spike |
| C4 | A crash or hang of the engine takes the app down. Nothing restarts it in place | In-process, no child to kill |
| C5 | Low ID on cellular, always. High ID on Wi-Fi only where the router speaks NAT-PMP or PCP and the person accepts the Local Network prompt. No UPnP | CGNAT; multicast entitlement unavailable |
| C6 | Finished files appear in the Files app as **copies** in the app's Documents folder ("On My iPhone › Mulo."). They are not in the folder the engine shares | Same reasoning as the desktop: `IncomingDir` is always shared |
| C7 | The engine is built from aMule's source, with our patch set, by our script. There is no upstream iOS release to fetch and pin, as the other platforms do | aMule publishes no iOS artefact |
| C8 | With the free team the app must be reinstalled from Xcode every 7 days; others refresh it in SideStore weekly. Reinstalling over an installed build keeps its data (section 7, *The 7-day expiry*) | Free provisioning |
| C9 | The iPhone **serves** its finished files to the desktop and the TV, like the Android phone (section 6), but only while the app is open or the keep-alive holds it. With the screen locked and the keep-alive off, a stream stops within ~30 s | No foreground service on iOS |
| C10 | Every exit of the engine is a hard kill. Progress since `amuled`'s last periodic save of a `.part.met` is lost and re-downloaded; credits and `known.met` may lag | iOS terminates suspended apps with `SIGKILL` |

## 3. Background execution on iOS, mechanism by mechanism

There is no App Review, so the question becomes what iOS enforces at run time,
and what the free team can sign.

| Mechanism | Free team? | What a P2P download gets | Run-time limits |
|---|---|---|---|
| `beginBackgroundTask` | yes (no entitlement) | ~30 s after leaving the app (DTS: for work under ~30 s, [DevForums 796944](https://developer.apple.com/forums/thread/796944)) | Expiry handler; then suspended |
| `BGProcessingTask` | yes (`processing` background mode, which is Info.plist only) | Minutes, **only while the device is idle** (in practice at night, on charge). "The system terminates any background processing tasks running when the user starts using the device" ([doc](https://developer.apple.com/documentation/backgroundtasks/bgprocessingtask)) | CPU monitor still applies (a task killed at 87% CPU over 55 s, [DevForums 690666](https://developer.apple.com/forums/thread/690666)). Opportunistic: when and whether it runs is the system's choice |
| `BGContinuedProcessingTask` (iOS 26+) | yes (only its GPU option has an entitlement) | Starts in the foreground "only in response to someone's action, such as tapping a button". It may then "use the network and perform intensive CPU-based operations" in the background, shown in a system Live Activity the person can cancel ([guide](https://developer.apple.com/documentation/backgroundtasks/performing-long-running-tasks-on-ios-and-ipados)) | No documented duration. "The system prioritizes the termination of tasks that reflect minimal or no progress", and a P2P download often stalls with no sources. Reports of cancellation when progress did not advance within ~20 s, and of the handler not being called on the iOS 26.0 release ([DevForums 796944](https://developer.apple.com/forums/thread/796944), [801126](https://developer.apple.com/forums/thread/801126)). Plausible for "finish this one file", not for an engine that runs all day |
| Background `URLSession` | yes | Nothing: HTTP(S) only, run by `nsurlsessiond`. It cannot carry eD2k/Kad sockets. Useful only for `server.met`/`nodes.dat` | — |
| Audio (`audio` mode, silent loop, `.mixWithOthers`) | yes (an `Info.plist` key, no entitlement) | **The whole process keeps running**, sockets included, for as long as an audio session is active (an empirical behaviour, not a documented promise: reported in [DevForums 691099](https://developer.apple.com/forums/thread/691099); used by open-source keep-alives such as [mob_background](https://github.com/GenericJam/mob_background)) | Interrupted by phone calls and Siri; it must be restarted on the interruption's end. A mixable session is not stopped by other apps' music. The CPU monitor kills a background app over its CPU limit (`EXC_RESOURCE CPU_FATAL`, "(Limit 80%) Observed 89% over 60 seconds", [Energy Guide](https://developer.apple.com/library/archive/documentation/Performance/Conceptual/EnergyGuide-iOS/WorkLessInTheBackground.html); other logs show 60%/15 s, [DevForums 109380](https://developer.apple.com/forums/thread/109380)). The percentage is of one core, so a single thread hashing flat out is already over it. Hashing a finished multi-GB file (the whole-file AICH pass at completion) is the likely trigger, so it should be throttled or deferred in the background. `WAKEUPS` reports are usually non-fatal ([EXC_RESOURCE](https://developer.apple.com/documentation/xcode/exc_resource)). Jetsam: background memory limits are lower than foreground ones (to measure). Battery: the radio never sleeps |
| Location (continuous updates, `CLBackgroundActivitySession`) | yes | Same effect as audio | A permanent location indicator, an "Always" permission, GPS power drain. Worse than audio in every respect: not recommended |
| VoIP push (PushKit) | **no**: needs Push Notifications, not on the free tier | — | Even with it: since iOS 13 every VoIP push must report a CallKit call, so it cannot serve as a keep-alive |
| NetworkExtension packet tunnel | **no**: "Network extensions" not on the free tier | — | The engine would live in a separate extension process with a tight memory limit, and would take over the device's VPN slot. Not a fit |
| Live Activities | yes, but needs a widget extension: one more App ID | No execution time at all: a display | Not planned: on SideStore every extension costs the person one of their 10 App IDs a week and complicates the re-sign. `BGContinuedProcessingTask` brings its own if it is ever used |

**What this means in numbers** (estimates to confirm in phase 0):

- App open, screen on: full speed, as on Android.
- Screen locked or app left, keep-alive off: about 30 s more, then frozen.
  On return, the engine reconnects (servers, Kad) within seconds; a downloads
  queue loses its place in remote upload queues.
- Keep-alive on: hours, as long as the phone is not in a call and the battery
  holds. The cost is roughly that of keeping Wi-Fi or LTE continuously busy
  plus `amuled`'s own CPU. This is a measurement for phase 0, not a guess to
  put on screen.
- Overnight on charge with keep-alive off: possibly a few `BGProcessingTask`
  windows of minutes each, if the system grants them.

When the app is suspended without keep-alive, the kernel may reclaim its
sockets. A listening socket then stops accepting even after resume, and a data
socket fails with `EBADF`
([TN2277](https://developer.apple.com/library/archive/technotes/tn2277/_index.html)).
So without keep-alive the gateway should tell `amuled` to disconnect the
networks when the app is hidden, and reconnect when it is shown — and close
and reopen the home sharing listener the same way (section 6). That is the
same shape as Android's suspension for the network, and it avoids depending
on `amuled` noticing dead sockets.

**Decided** (section 13, decision 1): foreground-first, plus an **opt-in**
keep-alive. A switch in Settings turns on a silent, mixable audio session
**only while something is downloading** — mirroring the desktop's
`keepSystemAwake` — and off again when nothing is. Its wording is honest
about the cost; a proposal, to go into the `.arb` files:

- it: «Continua a scaricare a schermo spento» — «Tengo il motore acceso con
  un audio silenzioso. Consuma molta più batteria, e iOS può fermarlo lo
  stesso, per esempio durante una chiamata.»
- en: "Keep downloading with the screen off" — "I keep the engine running
  with a silent audio track. It uses much more battery, and iOS can still
  stop it, for example during a call."

**Decided** (section 13, decision 1): the same switch also holds the app
while a paired device is **streaming** from the iPhone (section 6). Without
it, the TV's film stops about 30 s after the iPhone locks itself, which is
not "behaving like the Android app". It is the same mechanism and the same
battery wording.

`BGContinuedProcessingTask` per download and `BGProcessingTask` overnight are
not planned. They may be tried in phase 4 as experiments, and kept only if
they add something the keep-alive does not; the `processing` background mode
goes into `Info.plist` only if one of them is kept.

## 4. Networking

- **Listening in the foreground**: allowed. Accepting incoming TCP and
  receiving UDP unicast need **no** Local Network permission (TN3179's table:
  "Listening for and accepting incoming TCP connections — no", "Receiving an
  incoming UDP unicast — no").
- **Loopback**: Dart → `amuleapi` on `127.0.0.1` stays inside the device and
  is not local-network traffic (TN3179 defines a local network by
  broadcast-capable interfaces). The spike's in-app engine listened on
  `127.0.0.1:14712/14713`, and `amuleapi` reached `amuled` over it. ATS does
  not apply: Dio uses `dart:io` sockets, not `URLSession`. As on Android, the
  loopback is shared by every app on the device: the `amuleapi` password and
  the preview's token stay the defence there.
- **Local Network prompt**: needed as soon as the app *sends* to a LAN
  address: NAT-PMP/PCP to the router, a peer on the same Wi-Fi, the home
  sharing announce to a desktop, or advertising the Bonjour service (section
  6). `NSLocalNetworkUsageDescription` goes in `Info.plist` and its
  translations in `InfoPlist.strings`, as on macOS. Declined, port mapping
  fails and the engine stays at Low ID, which is still usable; pairing fails,
  and the screen says why.
- **Port mapping**: NAT-PMP and PCP are UDP unicast to the gateway, so they
  are allowed after the prompt. 3.2.0's `amuled` has no client of its own for
  them (master's `PCPManager.cpp` arrived after the tag), so the Swift side
  ports the decisions of the Kotlin `AmulePortMapper` (NAT-PMP and PCP only,
  no UPnP). When all platforms move to 3.3, check whether `amuled`'s own PCP
  client makes that port unnecessary. Either way the gateway's address comes
  from a `PF_ROUTE` sysctl (`net/route.h`, missing from the iOS SDK: the
  spike copied macOS's), and whether the device sandbox allows that sysctl is
  a phase-0 check.
- **Cellular**: CGNAT, hence Low ID. The open question is IPv6-only carriers
  with NAT64. eD2k hands out IPv4 literals (server and peer IPs as
  `uint32`), and a BSD socket connecting to an IPv4 literal on an IPv6-only
  network fails. Apple's answer is to pass the literal through `getaddrinfo`,
  which synthesizes the NAT64 address (since iOS 9.2,
  [DevForums 5643](https://developer.apple.com/forums/thread/5643),
  [Apple IPv6 support](https://developer.apple.com/support/ipv6)). Whether
  iOS runs a CLAT (464XLAT) for apps is undocumented
  ([v6ops, 2015](https://mailarchive.ietf.org/arch/msg/v6ops/bWgOFn3Dkpt1P0ZrbfCxQufT73E/)).
  So: one patch in aMule's outgoing-connect path on Apple platforms, plus a
  test on an IPv6-only network (the Mac's NAT64 Internet Sharing mode).
  Italian carriers are mostly dual-stack today, so this is not a blocker for
  the owner.
- **Wi-Fi only**: `NWPathMonitor` (`usesInterfaceType(.wifi)`,
  `isExpensive`), with no entitlement. "Access WiFi information" (the SSID) is
  *not* on the free tier, and is not needed.
- **Low ID, what it means**: searches work fully (the spike searched at Low ID
  on both networks). Downloads come from High ID sources, and from Low ID ones
  only through the server's callback (3.2.0) or, from 3.3, master's uTP NAT
  traversal. Kad runs "firewalled" with a buddy. Expect fewer sources and
  slower queues than a desktop at High ID, the same as Android on mobile data
  today.

## 5. Storage and files

- **Where**: the configuration, `Temp` and `Incoming` go in
  `Library/Application Support/amule/`, invisible in Files, as Android keeps
  them in internal storage. The **copies** go to `Documents/`, which
  `UIFileSharingEnabled` + `LSSupportsOpeningDocumentsInPlace` expose in Files
  as "On My iPhone › Mulo.". `Incoming` must **not** be `Documents/`: aMule
  always shares `IncomingDir`, and whatever the person drops there through
  Files would be published on eD2k and Kad (the desktop's reason, CLAUDE.md
  *Platforms*). A copy on APFS is a clone (`clonefile`/`copyfile` with
  `COPYFILE_CLONE`) and costs no space, like macOS's `cp -c`. The desktop
  exporter's rules (ledger, pending entries, free names) carry over.
- **Backups — decided** (section 13, decision 6), the simplest rule that
  keeps CLAUDE.md's *Persistence* promise: **one attribute on one folder.**
  `NSURLIsExcludedFromBackupKey` is set on `Application Support/amule/` at
  every start (it is an attribute of the folder, not inherited by a restored
  copy, so it is set again rather than assumed), which keeps the eD2k
  identity, the `amuleapi` password file and the gigabytes of `Temp` out of
  iCloud and Mac backups and out of a new phone — the iOS twin of Android's
  `allowBackup="false"` + `dataExtractionRules`. The keychain item uses
  `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`, so it does not migrate
  either. **`Documents/` is left alone**: the copies are the person's files,
  like the copies in Android's public `Download` folder, which the app's
  backup rules do not cover either; whoever does not want gigabytes in
  iCloud turns the app off in iCloud Backup, a choice iOS already offers.
  Excluding them too would be a second rule, a second attribute to keep set,
  and a surprise for the person who expects a document in Files to be
  backed up like any other.
- **Disk space**: the engine's `MinFreeDiskSpace` and `EngineSyncService`'s
  free-space check apply unchanged; `/status` reports `temp_free_bytes`.
  iOS reports space through the same `statfs`. With copies as clones, each
  download still counts twice (`diskCopiesPerDownload`), the prudent default
  the desktop uses.
- **The preview**: media_kit supports iOS through `media_kit_libs_ios_video`,
  which `media_kit_libs_video` 1.0.7 already depends on (it is in the
  workspace's `pubspec.lock` today, as a transitive dependency). Its latest
  version is 1.1.4 from **2023-09-27** (pub.dev), CocoaPods only, untried with
  Xcode 27 / iOS 26–27 — but `media_kit_libs_macos_video` 1.1.4, of the same
  vintage and build, already builds with the current Xcode on macOS, which
  lowers the risk. It is pinned like the other carriers: the media_kit guard
  derives the carriers from `pubspec.lock` and the runner folders present, so
  it goes red by itself the day `apps/mulo/ios/` exists. The loopback preview
  server is allowed as is.

## 6. Home sharing: the iPhone serves

**Decided** (section 13, decision 7): the iPhone behaves like the Android
app. It **serves** its finished audio/video files to the desktop and the TV —
the phone side of `docs/plans/home_streaming_protocol.md`, today Kotlin in
the plugin (`AmuleLan*.kt`, about 2,700 lines with `AmuleApiSession.kt` and
`AmuleTransferStats.kt`). By CLAUDE.md's capability rule the iPhone is then
**not** a client: `bootstrap()` builds `PairedPhonesService` only where
`lanSharing.available` is false, so «Sul telefono» does not appear on it.
Until the server lands (phase 6), `lanShare` is `null`, `available` is false,
and the iPhone would show «Sul telefono» as a client by that same rule;
harmless, but the IPA should not be offered to others before phase 6 unless
that is wanted.

### What is different from Android, and what is simpler

- **There is no Dart-less phase.** On Android the server is Kotlin because
  the foreground service serves after a sticky restart with no Dart at all
  (protocol §5.2). On iOS the engine, the server and the Flutter engine live
  and die in one process: whenever the server can run, Dart runs. That is
  what makes a Dart server possible, and the third `amuleapi` client
  (`AmuleApiSession.kt`) unnecessary: the upload policy (protocol §5.5) can
  go through the app's own `amule_api` repository.
- **When it listens** (protocol §5.1, iOS twin): sharing on, a known Wi-Fi
  network (§4.2), and the app active **or** held by the keep-alive. On hide
  without keep-alive the listener and the Bonjour record are closed, and
  reopened on show (TN2277, section 3).
- **No notification.** Who is playing, and «Interrompi», are shown in the
  app (`LanPlaybackBanner`, as on Android's home). The notification's
  «Smetti di condividere» has no twin; Settings has it.
- **Pairing link**: the iPhone receives the QR link from the Camera app,
  which opens custom-scheme URLs. `Info.plist` registers
  `CFBundleURLTypes` with `Env.pairingScheme` and nothing else, and Flutter's
  deep linking hands `lan/pair?…` to the router's `/pair` redirect. Whether
  it arrives as `/pair?…` (as on Android) is a phase-0 check. `openCamera`
  answers `noApp` on iOS, and the screen tells the person to open Camera.
- **Network id** (protocol §4.2) is a decision the phone makes about itself:
  no client ever compares it. iOS has no `LinkProperties`: the prefix comes
  from `getifaddrs`, the gateway from the same `PF_ROUTE` sysctl as port
  mapping, the DNS servers from `res_9_getservers`; there is no DHCP server
  address. So the iOS id is its own recipe (`amule-lan-net-ios-v1`, same
  canonical shape, `dhcp` always `""`), with its own fixture rows.

### Which language, and the key

| Option | TLS with a non-exportable key | Shared fixtures | Cost |
|---|---|---|---|
| **A. Swift, all of it** (a port of the Kotlin) | Network.framework `NWListener` with `NWProtocolTLS`, `sec_protocol_options_set_min/max_tls_protocol_version(.TLSv13)`, and a `SecIdentity` from a keychain key | A new reader in an XCTest target; the Swift decisions repeat the Kotlin ones | Largest: ~2,500 lines of Swift, a third implementation of every server decision |
| **B. Swift TLS front, Dart server** (recommended) | Swift terminates TLS 1.3 on the Wi-Fi address with the keychain key and relays each connection, byte for byte, to a Dart HTTP/1.1 server on `InternetAddress.loopbackIPv4` | `dart test` reads them as `amule_lan` already does: no new reader | ~250 lines of Swift (key, certificate, listener, relay, Bonjour), ~1,500 of Dart, reusing `amule_lan`'s `LanProtocol`, `pairing_crypto.dart` and models |
| C. Dart, all of it (`SecureServerSocket`) | **No**: `dart:io` wants the private key as PEM bytes in memory, so the key would have to be exportable — contrary to protocol §2 | As B | Smallest, but breaks the protocol's key rule |

**Recommendation: B.** It keeps the key rule, binds nothing but loopback in
Dart (so the Dart bind guard holds unchanged), puts every server decision
where the fixtures are already read, and leaves Swift with the part only
Swift can do. Where the Dart server lives follows the layer rules:
`amule_lan` gains `src/server/` (pure Dart, MIT, no app identity), knowing
neither `amule_api` nor the plugin — the files it serves, the stream counts
and the upload cap come in through small interfaces, which the app wires in
`bootstrap()` to `amule_api` and the gateway. Option A stays the fallback if
the relay costs too much on a 4K stream (measured in phase 6).

- **The key**: P-256, created in the keychain, `kSecAttrIsExtractable: false`,
  `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`: not exportable, not in
  backups, like `AndroidKeyStore`'s. The **Secure Enclave** (P-256 only, no
  entitlement) is tried first; whether a Secure Enclave key can back a
  *server* `SecIdentity` for Network.framework is not documented, so phase 0
  checks it in half a day, and the plain keychain key is the fallback with
  the same property.
- **The certificate**: iOS has no API to create one, so the Swift side
  writes the self-signed DER by hand (`CN=amule-lan`, 2000-01-01 to
  2100-01-01, as protocol §2) — about 150 lines of ASN.1 — signs it with
  `SecKeyCreateSignature(.ecdsaSignatureMessageX962SHA256)`, and stores it
  beside the key so the keychain pairs them into a `SecIdentity`. The
  fingerprint is `SHA-256(DER)`, handed to Dart over the bridge for the
  announce. A lost key means a new identity, and both lists are deleted, as
  on Android.
- **Bonjour**: the `NWListener`'s `service` advertises
  `LanProtocol.serviceType` (`_amule-lan._tcp`); `Info.plist` lists it in
  `NSBonjourServices`, as on macOS. System Bonjour goes through
  `mDNSResponder` and needs no multicast entitlement, only the Local Network
  permission.
- **Bind**: the Wi-Fi IPv4 address only (`requiredInterfaceType = .wifi` and
  a `requiredLocalEndpoint` on that address), never the wildcard — the iOS
  twin of the Kotlin guard.
- **Persistence**: the clients and networks files go under `Application
  Support/amule-lan/`, excluded from backup like the engine's folder.

### The fixtures

With option B the server's decisions are Dart, and `dart test` in
`amule_lan` reads `test/fixtures/protocol/` as it does today: the files whose
README says "Kotlin:" become "Kotlin and the Dart server:" (routing order,
ranges, file ids, the allow-list, auth header parsing, the upload policy,
the error envelopes). `network/id_vectors.json` gains iOS rows, computed by
`tool/gen_protocol_fixtures.py` like every other value. Swift is left with
no protocol decision to test against them: its XCTest checks the certificate
it writes (parsed back, the fingerprint recomputed) and the listener's
options. With option A, the Swift suite would read the same folder as a test
resource, as the JUnit suite does.

## 7. Distribution

- **App Store, TestFlight, EU marketplaces**: out, by the owner's decision.
  For the record: no torrent or eD2k client is on the App Store. Apple
  revoked iTorrent's notarization for AltStore PAL in August 2025, citing
  sanctions rules
  ([MacRumors](https://www.macrumors.com/2025/08/27/apple-blocks-itorrent-app-eu/),
  [TorrentFreak](https://torrentfreak.com/?p=271377)). So the EU route is not
  reliable either.
- **The owner, free team**: Xcode → device, Developer Mode on. Each install is
  valid for 7 days. At most 3 sideloaded apps are active per device, and about
  10 App IDs can be registered per 7 days (the limit developers report,
  [DevForums 705834](https://developer.apple.com/forums/thread/705834); one
  source says the window is 4 days). The app uses **one** App ID: no
  extensions, and an entitlements file that asks for nothing a free team
  cannot sign.
- **Other people: what it means, concretely.**
  1. Each release carries `Mulo-<version>-ios.ipa`: `release.yml` gains an
     `ios` job (macOS runner) that runs `flutter build ios --release
     --no-codesign`, copies `Mulo.app` into a `Payload/` folder, checks that
     the engine's frameworks are inside it, and zips it. It is **unsigned**:
     nobody can install it as it is.
  2. The person installs [SideStore](https://docs.sidestore.io/docs/installation/prerequisites)
     once, with a computer, and their own free Apple ID. SideStore then
     signs our IPA with *their* Apple ID and installs it; every 7 days it
     refreshes it on the phone, over Wi-Fi, through its LocalDevVPN app.
     AltStore classic works too, with AltServer on a computer. Their 3-app
     limit counts SideStore itself, so they have two slots left.
  3. Optional: a **SideStore source**, a small JSON (AltStore's source
     format: the app's name, bundle id, icon, and per version its number,
     date, size, minimum iOS and the IPA's download URL) attached to each
     release as `sidestore-source.json`. Added once in SideStore as
     `https://github.com/fedehsq/mulo/releases/latest/download/sidestore-source.json`,
     it always points at the latest *published* release, so SideStore
     offers updates with no commit and no server of ours.
  SideStore may rewrite the bundle id it signs with (it appends the signer's
  team), so nothing at run time may depend on the literal bundle id; the
  keychain's default access group follows the signer, which is what we want.
- **Realistic channel**: Xcode for the owner, and the IPA plus SideStore (with
  or without the source) for anyone else. Nothing else is needed.

### The 7-day expiry, checked without waiting

What matters is whether a reinstall over an expired build keeps the app's
container (downloads in progress, settings) and its keychain items (the
engine secrets, the LAN key). Reinstalling from Xcode over an installed app
with the same bundle id and team **keeps the container**: that is ordinary
Xcode behaviour, the profile belongs to the bundle and the container to the
bundle id. It need not gate phase 0:

1. **At once**, in phase 0: install build N, start a download, install build
   N+1 over it from Xcode. The part files, the settings and the engine's
   login without regenerating its password show that data survives the very
   operation of the weekly reinstall.
2. **Optional, the same day**: with automatic time off, move the iPhone's
   clock 8 days ahead; the app should refuse to launch, as an expired one
   does. Put the clock back and reinstall from Xcode; the data should still
   be there. Not guaranteed to reproduce the real expiry exactly, and Xcode
   needs the clock right to talk to Apple. Never use «Delete App» under
   Settings › General › VPN & Device Management: it deletes the app *and*
   its container.
3. **Naturally**, on day 7–8, while phases 1–2 proceed.

**The risk of checking it naturally** is small: phase 0's data is test data,
and the worst outcome — the container lost at each expiry — would not make
the plan infeasible. It would make the free team worse to live with (a week's
partial downloads lost unless reinstalled in time), and the fix would be
procedural (reinstall before day 7; SideStore refreshes early by itself).
The one way to lose data for real is deleting the app, which the README must
say.

## 8. Licence

aMule is GPL-2.0-or-later, and the app is GPL-3.0. "Or later" makes them
compatible: the combined work is GPL-3.0. wxWidgets' licence (LGPL with an
exception) allows static linking. Crypto++ (Boost licence / public domain),
Boost (BSL) and libutp (MIT) are permissive. The known GPL conflict is with
the **App Store's** terms: VLC was pulled in 2011 at a VideoLAN developer's
request
([9to5Mac](https://9to5mac.com/2011/01/07/vlc-for-ios-removed-from-the-app-store/),
[The Next Web](https://thenextweb.com/news/apple-officially-pulls-vlc-from-the-app-store)).
Without the App Store that conflict does not arise. Sideloading imposes Apple's
terms on the person who signs, not restrictions we add.

GPL compliance for a binary we build ourselves is ours, not upstream's: the
other platforms point at aMule's own archives, but the XCFramework is our
build. The simplest complete answer: the release that publishes the
XCFramework (section 9) also carries a **source archive** — aMule's tag,
wxWidgets, Crypto++ and the Boost headers at the exact versions used, our
patch set and the build script — so the corresponding source sits next to the
binary. `apps/shared/assets/licenses/SOURCE.txt` points at it. The licence
folder gains wxWidgets', Crypto++'s and Boost's texts (and aMule's own
`COPYING`, taken from the tag, since there is no iOS archive to take it from),
which the licence-table guard then requires in
`lib/config/third_party_licenses.dart`; the iOS app bundle carries the folder
like both APKs do.

## 9. Fit with this codebase

Assume the engine runs in-process, as two frameworks (`AmuleDaemon`,
`AmuleApi`), each exporting one entry point.

### What stays the same

- `packages/amule_api` entirely: REST + SSE on `127.0.0.1:4713`, the auth
  interceptor, `EngineSyncService`, `SearchService`, `ServerPriorityService`,
  the anti-fake filter. The spike's `amuleapi` answered the same endpoints.
- The UI, the providers, the router, the texts, the theme. The goldens: they
  run on the host, not on a device, and gain nothing per platform.
- `AmuleEngineConfig`: ports, bootstrap URLs, export folder name, `lanShare`.
- The preview's engine side (`PreviewService`, `PreviewFileRepository`): the
  path comes from the engine's detail, as everywhere.

### What changes

- **The platform question** in `AmuleEngine.start`: `Platform.isAndroid ||
  Platform.isIOS` picks `NativeEngineGateway`. The gateway is native on both
  phones and neutral on the desktops. That is still one question, in the same
  place.
- **The plugin becomes Android + iOS**: `platforms: ios: pluginClass:
  AmuleEnginePlugin` in its pubspec, and a Swift implementation of the same
  pigeon `EngineHostApi`/`EngineEvents` under `packages/amule_engine/ios/`.
  It is a **Swift package** (Flutter's SwiftPM plugin layout,
  `ios/amule_engine/Package.swift`), not a pod, for two reasons:
  - the engine comes in as a SwiftPM `.binaryTarget(url:checksum:)`: SwiftPM
    downloads the zip at build time, checks its SHA-256 and caches it per
    user, which is exactly the rule the other platforms follow, and the zip
    is never in the plugin. (The CocoaPods `prepare_command` the first draft
    proposed is not run for a pod taken by `:path`, which is how the
    workspace takes it.) The checksum in `Package.swift` must equal
    `ios.sha256` in `amule_release.properties`: a guard compares them, as
    one compares the desktop daemon's `amuleVersion` with the file;
  - the decisions sit in a pure-Swift target that also builds for macOS, so
    their tests run with `swift test` on the Mac and in CI, with no
    Simulator — CLAUDE.md's "native code is tested on the host" rule.
  The pigeon output gains a third file,
  `ios/amule_engine/Sources/amule_engine/EngineBridge.g.swift`, which
  CLAUDE.md's *Stack* must name like the others. The Swift side does on iOS
  what Kotlin does on Android, as plain decisions plus thin shells:
  - write `amule.conf` (ports, `TempDir`, `IncomingDir`, `ECAddress` and
    `BindAddress` on the loopback at every start, `[AmuleApi] Enabled=0`,
    because nobody spawns it, `PreviewPrio=1` in the first file). `TempDir`
    and `IncomingDir` at every start because the data container's absolute
    path changes at every install, and an old path made `amuled` fail at
    start (`docs/vendor/ios.md`); no absolute container path is stored
    anywhere else either. This is the Swift side's job, not a patch: aMule
    reads the paths it is given, as on the desktop;
  - generate and keep the secrets in the keychain (`AmuleSecretStore`'s twin,
    `ThisDeviceOnly`), and write `amuleapi`'s password file before starting
    it;
  - start the two engine threads;
  - watch the path (`NWPathMonitor`) for Wi-Fi only;
  - run NAT-PMP/PCP, the keep-alive, the exports to `Documents/`, and the
    backup exclusion;
  - from phase 6, the TLS front and Bonjour of section 6.

  Methods with no iOS meaning answer like the desktop's: `showInFolder` →
  `notAllowed`, `openCamera` → `noApp` (`chooseSaveFolder` could be a later
  `UIDocumentPicker`). Until phase 6, `lanSharing.available = false` and
  `beginPairing` → `unavailable`.
- **The engine artefact**: there is none upstream. `amule_release.properties`
  gains the iOS entries: `AmuleDaemon.xcframework.zip` and
  `AmuleApi.xcframework.zip` (device arm64 + Simulator arm64, built for
  iOS 26), each with its SHA-256 (`ios-daemon.*`, `ios-api.*`: one zip per
  SwiftPM binary target, which expects one XCFramework named after it), at
  the **same** `version` as the other platforms (section 14). It is built by a script in
  `packages/amule_engine/tool/` from aMule's tag plus the patch set, and
  published, with its source archive (section 8), by a workflow of this
  repository as the asset of a release tagged apart from the app's (for
  example `amule-ios-3.2.0-1`). The script refuses to package an
  XCFramework whose two frameworks export more than their entry point, or
  define the same Objective-C class (the runtime would pick one silently;
  today only `amuled` defines one, `wxWebSessionDelegate`). Upstream is
  offered the patch set; if they take it, the iOS patch count shrinks at the
  next bump.
- **Lifecycle**: the app's `AppLifecycleListener` already calls
  `onAppPaused`/`onAppResumed`. On iOS, with keep-alive off, the gateway
  disconnects and reconnects the networks there. `startEngine`/`stopEngine`
  become connect and disconnect (C3). A stale `muleLock` is deleted at every
  start: the container is private and only one instance can run, so on iOS the
  lock proves nothing.
- **The app**: `apps/mulo/ios/` (`flutter create --platforms=ios`), with the
  **UIScene lifecycle**. The spike's host app trapped at launch on iOS 27.2
  without it (`_UIApplicationEvaluateRuntimeIssueForNoSceneLifecycleAdoption`).
  `IPHONEOS_DEPLOYMENT_TARGET` 26.0 (and the Podfile's `platform :ios`).
  `PRODUCT_NAME` `Mulo` (the bundle `Mulo.app`), `CFBundleDisplayName` and
  `CFBundleName` «Mulo.». `Info.plist` gets `NSLocalNetworkUsageDescription`,
  `NSBonjourServices` (`_amule-lan._tcp`), `CFBundleURLTypes`
  (`Env.pairingScheme` only), `UIBackgroundModes` (`audio`),
  `UIFileSharingEnabled`, `LSSupportsOpeningDocumentsInPlace`, and the bundle
  id `com.fedeveloper.mule4dummies`. Icons come from `tool/brand_icons.sh`.
  `media_kit_libs_ios_video` is pinned exactly. CocoaPods stays for media_kit,
  next to SwiftPM, as on macOS.

### CLAUDE.md rules that change (each needs its guard, same commit)

- *Stack*: the engine line (iOS built from source with a patch set at the
  pinned version, published by this repository with its source, fetched by
  SwiftPM and verified by SHA-256; not fetched from an upstream release); the
  pigeon line (third output, Swift); the media line
  (`media_kit_libs_ios_video` pinned — the guard needs no change, it reads
  the runner folders); the plugin is no longer "a Flutter plugin for Android
  only"; `swift test` for the Swift decisions.
- *The engine plugin*: "Flutter + Kotlin" becomes "+ Swift"; the
  "native side persists config for sticky restarts" paragraph does not apply
  to iOS (there is none); the app overrides the iOS texts the plugin shows (if
  any) in `InfoPlist.strings`/`Localizable.strings`. **Identity**: the
  identity guard's folders gain `ios/`, and the patch set and build script
  under `tool/` stay free of the app's name (the repository's URL is the
  allowed exception, and the XCFramework's URL is one). **No binaries in the
  plugin**: a guard that `ios/` holds no `.xcframework`, `.framework`,
  `.dylib` or `.a`. **Version and hashes in one file**: `ios-daemon.sha256`
  and `ios-api.sha256` there, `Package.swift`'s two checksums equal to them.
- *Platforms*: a new **iOS** section (iOS 26, the in-process engine, the
  keep-alive, Files, backup exclusion, no UPnP, every exit a hard kill, the
  free team and SideStore), and the "twin of every `AndroidManifest.xml`
  sentence" list gains `Info.plist`: launcher label → `CFBundleDisplayName`;
  `INTERNET` → nothing; deep links → `CFBundleURLTypes` with the pairing
  scheme alone (guarded like the Android `<data>`); minimum SDK →
  `IPHONEOS_DEPLOYMENT_TARGET` 26.0 written once (guarded like `minSdk 29`);
  entitlements → none a free team cannot sign (guarded: no App Groups, push,
  keychain groups or network extensions).
- *Home sharing*: the loopback rule gains a third exception's twin: in Swift
  the only listener is the TLS front's file, with TLS 1.3 as both minimum
  and maximum, a `requiredLocalEndpoint` on the Wi-Fi address and no wildcard
  (the Kotlin guard's twin); the Dart server binds loopback, so the Dart
  guard is unchanged. `amule_lan` gains `src/server/`, held to its existing
  allow-list and identity rules; the guard that the plugin does not depend on
  `amule_lan` stays true. The pairing announce needs a plain-HTTP client in
  Dart: either the pinned factory grows an unpinned announce method or the
  `HttpClient(` guard names one more file — a decision for phase 6. The
  macOS guard "`NSBonjourServices` equals `LanProtocol.serviceType`" gets an
  iOS twin. `openCamera` → `noApp` and the iOS camera's link shape are
  recorded.
- *External Event Sources*: unchanged in shape; the keep-alive's audio session
  and the path monitor are native events, reported through `EngineEvents`.
- *Persistence*: "Both Android apps declare `allowBackup="false"`…" gains the
  iOS rule (`NSURLIsExcludedFromBackupKey` on the engine's folder and the LAN
  folder, `ThisDeviceOnly` keychain items, `Documents/` deliberately not
  excluded), with a guard over the Swift source. The keychain store rule
  ("`flutter_secure_storage` only in two repositories") is unaffected: the
  iOS secrets are written by Swift, as Android's by Kotlin.
- *The product name has one spelling*: the iOS `Info.plist`,
  `InfoPlist.strings` and `project.pbxproj`'s `PRODUCT_NAME` join the places
  the guard reads.
- *Localization*: permission and background texts in `InfoPlist.strings`, in
  Italian and English, guarded like macOS's; `developmentRegion` `it`.
- *Testing*: "The native side has its own suite" gains the Swift package's
  `swift test` (conf writing, path → wanted state, keep-alive policy, export
  names, NAT-PMP/PCP, the certificate), plain types as in Kotlin. The shared
  protocol fixtures extend as section 6 says. **CI**: the macOS job adds
  `swift test`, an iOS Simulator build of the app (`flutter build ios
  --simulator --debug`), and the engine smoke test on a Simulator —
  `/api/v1/health` reporting `ec_connected`, the spike's check, automated;
  a separate workflow builds the XCFramework only when the engine version or
  the patch set changes (it is the slow part: wxBase, Crypto++, aMule).
  Widget tests and goldens need no Simulator.
- *CI / release*: `release.yml` gains the `ios` job of section 7 and the IPA
  among the draft release's files; the guards on `release.yml` (timeouts,
  pinned actions, named steps) cover it.
- *Accepted risk* (the preview): grows a sibling. The **engine** itself now
  parses network input in the app's process. A memory-safety bug in `amuled`
  is a bug in the app, which on Android and the desktop is contained in a
  separate process.

## 10. The spike (2026-12-06, about an hour)

Everything ran in
`/private/tmp/claude-501/s/420979448220/scratchpad/ios-spike/`, a temporary
folder that will not survive. Untrusted sources were kept in their own
folders, and no upstream script was run.

| Step | Result |
|---|---|
| Clone `amule-org/amule` master (`b2cb64f`, 2026-12-05; tag `3.2.0` fetched too) | `amuleapi` lives in the same repo (`src/webapi/`, Boost.Beast HTTP), C++ with CMake. Dependencies for `amuled` + `amuleapi`: wxBase + wxNet ≥ 3.2, Boost ≥ 1.74 (Asio/Beast, header-only), Crypto++ ≥ 8.2, zlib. Optional and switched off for iOS: libupnp, GnuTLS + ngtcp2 (QUIC), libmaxminddb, gettext, libbfd. libutp is vendored |
| wxWidgets 3.3.4, `configure --with-iphonesimulator --disable-gui` | Configures, but `--disable-gui` drops the iPhone toolkit and builds the macOS base, which includes `Carbon/Carbon.h`. With `CPPFLAGS=-D__WXOSX_IPHONE__=1` (and `-target arm64-apple-ios17.0-simulator`), **libwx_baseu, _net, _xml build** (only the `wxrc` tool fails, linking AppKit). wx's docs call wxiOS "far from a full supported port": a base-only iOS build is an unofficial configuration |
| wxBase test app on the Simulator (`simctl spawn`) | Socket server on loopback, client connect, `wxTimer`: OK. **Run from a secondary pthread while the real main thread runs its own CFRunLoop** (the shape of an app where UIKit owns the main thread): `wxThread::IsMain()` true on the engine thread, timers and sockets work. `ExitMainLoop()` did **not** end the loop in either case (to fix before relying on a clean in-process stop) |
| Crypto++ (master, 8.9.0) | `make static` with the Simulator target: built, first try |
| Boost 1.92 | Headers only, plus a stub `BoostConfig.cmake` |
| aMule CMake, `CMAKE_SYSTEM_NAME=iOS`, daemon + amuleapi only, UPnP/QUIC/GeoIP/NLS/BFD/version check off | Configures. 235 of 242 compile units built at the first try. The 7 failures had 5 causes: two macOS-only `.mm` files (LaunchServices, `MacBackgroundOnly`), `LSCopyApplicationURLsForBundleIdentifier` in `Api.cpp`, a false `HAVE_FALLOCATE` (try-compile as static library), and `net/route.h` / `netinet6/in6_var.h` missing from the iOS SDK |
| Fixes (15 changed lines in 5 files, plus 5 headers copied from the macOS SDK, plus `HAVE_FALLOCATE` undefined) | **`amuled` and `amuleapi` link for the iOS Simulator** (`LC_BUILD_VERSION` platform 7, SDK 27.2). wx's leftover `-framework AppKit/…` were dropped; IOKit is still linked (by wxBase) |
| Both run as processes on the Simulator runtime (`simctl spawn`, ports 14662/14672/14712/14713) | `amuled` reads `server.met`/`nodes.dat`, connects to eD2k (Low ID, the Mac's ports were not mapped) and to Kad (firewalled). It starts `amuleapi` itself (allowed for `simctl spawn`, **not** for an app). `/health` → `ec_connected: true`; login; `/status`; a `type: all` search → 592 results |
| **In an app**: a minimal UIKit app (UIScene), `amuled`'s `main` renamed `amuled_main` and run on an 8 MB-stack pthread, config written into the app's container | The engine runs inside the sandboxed app, connects to eD2k and Kad, EC listening on `127.0.0.1:14712` owned by the app's process. A `simctl`-spawned `amuleapi` reached it over loopback |
| **Both in one app**: `amuled` and `amuleapi` each linked into its own dylib (each with a private copy of wxBase, Crypto++, mulecommon; exporting only `amuled_main` / `amuleapi_main`), started on two threads | **Both run in one process.** `amuleapi` connected to `amuled` over loopback EC, served `/health` → `ec_connected: true`, logged in, and a search returned 752 results. A failed `amuleapi` start (config not mode 0600) returned an error code without bringing `amuled` down |

What it proves: the build is a patch set, not a fork; wxBase runs on iOS off
the main thread; the "two programs, one process" problem is solved by two
dylibs. A single image would clash on about 290 strong symbols: two `wxApp`s,
two loggers, `OtherFunctions` compiled twice with different defines. And the
REST surface the app already uses is reachable on the loopback of the app's
own process.

Checked again by the review, on the spike's own artefacts: each dylib exports
exactly one symbol (`nm -gU`); the host links both at load time
(`@rpath/…`, `LC_RPATH @executable_path/Frameworks`), with no `dlopen`; only
`libamuled` defines an Objective-C class, so the two do not collide in the
Objective-C runtime, which an exported-symbols list does not protect; the
config lives in the container's `Application Support/amule/`, not in the
bundle. The dylibs were built with `minos 17.0` and ad-hoc signed.

What it does **not** prove:

- a physical device (code signing by the free team, the real sandbox, the
  `PF_ROUTE` sysctl, the Local Network prompt, the IOKit link on the device);
- a download writing part files and hashing a finished file;
- behaviour in the background;
- memory under jetsam (the Simulator showed ~160 MB RSS for both engines);
- a clean in-process stop or restart, or what a `SIGKILL` mid-download costs;
- tag `3.2.0`, which the other platforms pin (the spike used master, the
  future 3.3).

The spike's patch, for the record:

```diff
src/CMakeLists.txt, src/webapi/CMakeLists.txt:  if (APPLE)  →  if (APPLE AND NOT IOS)
    (no ApplicationServices link, no MacBackgroundOnly_mac.mm)
src/amuled.cpp:        #ifdef __APPLE__  →  #if defined(__APPLE__) && !defined(__WXOSX_IPHONE__)
    (no MacDeclareBackgroundOnly)
src/webapi/Api.cpp:    #ifdef __WXMAC__  →  #if defined(__WXMAC__) && !defined(__WXOSX_IPHONE__)   (×2, LaunchServices)
src/ProtocolHandlerManager_mac.mm: on TARGET_OS_IPHONE, stubs for MacOwnBundleId,
    MacReadHandler, MacWrite, MacRemove, amule_url_log
build: -D__WXOSX_IPHONE__=1 for wx and aMule; HAVE_FALLOCATE/HAVE_POSIX_FALLOCATE undefined;
    net/route.h, netinet6/in6_var.h, sys/kern_event.h, sys/sys_domain.h, sys/protosw.h
    copied from the macOS SDK; CMAKE_MACOSX_BUNDLE=OFF; entry points via -Dmain=amuled_main
    (amuled.cpp) and -Dmain=amuleapi_main (webapi/App.cpp)
```

### Which aMule: 3.2.0 — decided

aMule's latest release is **3.2.0** (2026-10-28); master is 572 commits
ahead, and releases come roughly monthly (3.0.0 in June, 3.1.0 in September,
3.2.0 in October). **Recommendation, taken: build 3.2.0**, and move every
platform to 3.3 together when it ships.

- **One version for all platforms.** `amule_release.properties` has one
  `version`, read by Gradle, the desktop script, `BuildConfig.AMULE_VERSION`
  and the desktop daemon's `amuleVersion` (guarded). An iOS on master would
  split that, and the known engine bugs (`docs/vendor/amule.md`) would differ
  per platform.
- **The port to 3.2.0 is smaller, not larger.** Read in the tag: there is no
  `MacBackgroundOnly_mac.mm` and no `MacDeclareBackgroundOnly`, so the
  `amuled.cpp` hunk and the `webapi` CMake hunk do not apply; there is no
  `PCPGateway.cpp`, so `net/route.h` is not needed by aMule at all (only by
  our own gateway lookup); `NetworkInterfaces.cpp` still includes
  `netinet6/in6_var.h`. `Api.cpp`'s LaunchServices and
  `ProtocolHandlerManager_mac.mm` are there and take the same fix. Expect
  hours, at most a day, and it is done in phase 0.
- **`amule_api` matches 3.2.0 by construction**: it was written and tested
  against it. Master's `amuleapi` is a large change (`src/webapi/`, 59 files,
  +4,124/−1,477 since the tag) but declares `/api/v1` frozen, and what its
  reference adds is additive — IPv6 status, proxy sign-in fields, search
  filters, `/metrics` — so the spike's searches on master are not a sign of
  trouble for the bump either.
- **What 3.3 would bring**: `amuled`'s own PCP client (perhaps no Swift port
  mapper), uTP NAT traversal for Low ID, IPv6 work. Real gains, but for every
  platform, at the next bump. The cancel-while-writing abort of 3.2.0
  (`PartFileWriteThread.cpp` unchanged on master as far as the spike's
  shallow clone shows) is not a reason either way.
- **The patch set is proposed upstream against master**, so 3.3 or 3.4 may
  carry most of it. The iOS work will take longer than one release cycle, so
  the 3.3 bump will likely happen in the middle of it: rebasing the patch set
  is part of that bump's cost, with the XCFramework rebuilt and re-hashed in
  the same commit as the other hashes.

### The patch set a real build needs (estimate)

The spike's lines, made proper (on 3.2.0, minus the hunks above), plus:

1. A library entry point for each program, instead of `-Dmain=`.
2. No `fork` (`-f`), no `wxExecute` of `amuleapi` (iOS: `[AmuleApi]
   Enabled=0`), no external media-probe helper (`MediaProbe.cpp` runs
   `amule-media-probe`): compile it out on iOS.
3. No process-wide signal handlers in library mode. `amule.cpp`
   (`SIGINT`/`SIGTERM`), `MuleDebug.cpp` (fatal-signal and `SIGABRT`
   handlers) and `amuleapi`'s `sigaction`s would take over the app's own
   crash reporting. Instead, a shutdown function the host calls.
4. `exit()`/`_exit()` on fatal paths (12 calls in `amule.cpp`, `amuled.cpp`,
   `amuleAppCommon.cpp`) turned into returns: in-process, `exit` ends the app.
5. The `ExitMainLoop` issue on wxBase-iOS.
6. A "save now" entry point the host calls when the app is hidden: the
   `.part.met` files, `known.met`, credits — the only mitigation of C10,
   since the kill that follows gives no warning.
7. Gateway discovery: our own, in Swift (section 4); aMule's vendored
   headers reduced to `netinet6/in6_var.h` and what it pulls in.
8. NAT64: IPv4 literals through `getaddrinfo` in the outgoing connect.
9. `mmap` I/O off (its `SIGBUS` handler), `HAVE_FALLOCATE` detected
   correctly.
10. A CMake iOS preset (deployment target 26.0) and an XCFramework packaging
    script, each program wrapped as a `.framework` so Xcode's "Embed & Sign"
    (and SideStore's re-sign) signs it with the rest of the app.

**Order of magnitude: 15–25 small patches, 500–1,500 lines**, most of them
`#if` guards. That is upstreamable in principle, since aMule already carries
macOS and AppImage specifics. Kept as a fork, it must be rebased on every
aMule update.

## 11. Phases

| # | Work | Proves | Effort |
|---|---|---|---|
| 0 | **Device spike, go/no-go**, on **3.2.0** built for `arm64-apple-ios26.0`, signed by the free team, on the iPhone 17. See the criteria below. Also: the install-over check (section 7), half a day on the TLS identity (Secure Enclave or keychain key behind an `NWListener` with TLS 1.3, fingerprint read back by `openssl s_client` from the Mac), the pairing link from the Camera app. Write `docs/vendor/ios.md` | Everything section 10 leaves open; the background numbers; that 3.2.0 ports as expected | 4–6 days |
| 1 | **Engine artefact**: the script in `packages/amule_engine/tool/` building wxBase, Crypto++ and aMule 3.2.0 with the patch set into `AmuleEngine.xcframework` (device + Simulator), with its source archive; the workflow that publishes both; the hash in `amule_release.properties`; the patch set proposed upstream | A pinned, verifiable engine, like the other platforms | 2–3 weeks |
| 2 | **Plugin iOS side**: the Swift package (binary target, pure decisions target), `EngineHostApi`, conf + secrets + threads, connect/disconnect lifecycle, path monitor, NAT-PMP/PCP (port of `AmulePortMapper`'s decisions), the "save now" call on hide, `swift test`; `AmuleEngine.start`'s question | The app starts the engine and talks to it through `amule_api` unchanged | 2–3 weeks |
| 3 | **App runner and CI**: `apps/mulo/ios/`, UIScene, iOS 26, `Info.plist`, icons, l10n of native texts, media_kit iOS pin, the guards of section 9, CLAUDE.md/README/TECH-STACK; the macOS CI job's `swift test`, Simulator build and engine smoke test | Search, download, preview on the iPhone in the foreground, held by CI | 1–1.5 weeks |
| 4 | **Background**: the opt-in keep-alive (audio, only while downloading or streaming), its Settings switch and texts, hashing throttled or deferred in the background; measured on the device over a day of real use | That the chosen mechanism holds, and its battery cost, written in `docs/vendor/ios.md` | 1 week |
| 5 | **Files and polish**: exports to `Documents/` (the desktop exporter's rules), backup exclusion with its guard, «Apri» via the share sheet | Feature parity minus home sharing | 1 week |
| 6 | **Home sharing server** (section 6): the Swift TLS front, key and certificate, Bonjour, bind and Local Network handling; the Dart server in `amule_lan`'s `src/server/`, wired in `bootstrap()`; the upload policy through `amule_api`; `LanPlaybackBanner` and «Interrompi»; the fixtures extended (README, iOS network-id rows); the guards; tried with the Mac and the TV as clients, a 4K file and rapid seeks through the relay | The iPhone serves like the Android phone, within C9 | 3–4 weeks |
| 7 | **Distribution**: the unsigned IPA in `release.yml`, the optional SideStore source, licence texts, `SOURCE.txt`, the README's install section (SideStore, "never delete the app") | Someone else installs it | 2–3 days |

**Total: about 11–15 weeks** of focused work (the first draft's 6–9 weeks had
no server, no CI and a lighter native side). Phases 1 and 2 can overlap once
the patch list is known; phase 6 needs 2 and 4, not 5.

**Phase 0's go/no-go** — a negative answer to any of the first four changes
the plan before any code lands in the repository:

1. **Go only if** the engine, signed by the free team, runs on the device and
   reaches `ec_connected` — nothing in the real sandbox blocks a socket, a
   thread, the file layout or the frameworks' signature.
2. **Go only if** one real download of a legal file (a Linux ISO) completes
   in the foreground: part files written, the finished file hashed and
   moved to `Incoming`.
3. **Go only if** the keep-alive holds for an hour with the screen locked and
   the download's byte counter still rising, with no `EXC_RESOURCE` or jetsam
   kill in the device's logs. A kill at completion (hashing) is acceptable if
   deferring the hash avoids it.
4. **Go only if** the app killed mid-download (`SIGKILL` from Xcode) resumes
   the file on relaunch, losing no more than the progress since the last
   save.
5. Measured, not gating: memory, CPU, the battery drop per hour with the
   keep-alive, the Local Network prompt's timing, NAT-PMP/PCP's result (High
   ID?) and the `PF_ROUTE` sysctl, Low ID on cellular, socket state after a
   suspension without keep-alive, the TLS identity, the Camera's link shape.

## 12. Risks, ranked

1. **Background execution** (certain, product-level). iOS can stop the
   keep-alive at any time, and its battery cost may make people turn it off.
   Mitigation: the app is foreground-first, the switch is opt-in and says
   what it costs, phase 0 and phase 4 measure it. **Could make the plan
   pointless** only if the keep-alive dies within minutes on iOS 26–27; then
   the app is a foreground downloader, still usable but a different product.
2. **In-process engine stability** (likely to bite at least once). The known
   3.2.0 abort on cancelling a downloading file (`mutex lock failed`,
   `docs/vendor/amule.md`) would crash the whole app; a hang cannot be killed.
   Mitigation: the same pause-before-delete the app already does; the app
   restarts cleanly at next launch (stale lock deleted); crash reports
   collected by iOS.
3. **Every exit is a hard kill** (certain). Lost progress and stale
   bookkeeping after each `SIGKILL`. Mitigation: the "save now" call on hide
   (patch 6), measured in phase 0 (criterion 4).
4. **Maintaining an unofficial iOS build** of aMule on an unofficial
   wxBase-iOS configuration. Upstream moves fast and releases monthly, and
   every bump rebuilds and re-hashes the XCFramework. Mitigation: upstream
   the patch set; pin a tag; CI builds the artefact on every bump.
5. **Device-only unknowns** (medium): the sandbox on the `PF_ROUTE` sysctl,
   real memory limits, the Local Network prompt timing, the IOKit link.
   Phase 0. **Could make it infeasible** only if the device sandbox refuses
   something the engine cannot do without (a listening socket, its threads):
   nothing in TN3179 or the spike suggests it.
6. **The TLS identity for the server** (medium). A Secure Enclave key may not
   back a server `SecIdentity`; the non-extractable keychain key is the
   fallback with the same protocol property. If neither works with
   Network.framework, the only way left is option C (an exportable key),
   which needs the protocol's key rule changed by decision. Phase 0.
7. **media_kit iOS carrier** last published in 2023 (low to medium): the
   macOS carrier of the same vintage builds today; the preview can ship later
   than downloads if the iOS one does not.
8. **Free-team and SideStore limits** (low but annoying): weekly reinstall,
   3 active apps, 10 App IDs a week, SideStore's own reliability (its VPN
   trick, Apple changes). Nothing to mitigate beyond one App ID and no
   extensions; the owner's own installs do not depend on SideStore.
9. **CI's Xcode** (low): the GitHub macOS images must carry an Xcode for the
   iOS 26 SDK; they do today, but the Simulator smoke test is slow and may
   need its own job and timeout.
10. **IPv6-only cellular** (low in Italy): one patch and one test.

## 13. Decisions (2026-12-06)

The first draft's open questions, answered by the owner:

1. **Background policy**: yes to an opt-in silent-audio keep-alive while
   downloading, with honest wording about the battery (section 3). And yes
   to the same switch also holding the app while a paired device is
   streaming from the iPhone (section 6).
2. **Minimum iOS**: 26.
3. **Engine source**: 3.2.0, like every other platform; all platforms move to
   3.3 together (section 10). The XCFramework is published by a release of
   this repository, with its source; the patch set is proposed upstream.
4. **Paid account**: no, ever. Nothing in the plan depends on one.
5. **«Ferma»**: disconnect and pause all; the engine ends only with the app.
6. **Backups**: the engine's folder (and the LAN folder) excluded with one
   attribute; `Documents/` left to iOS's normal backup (section 5).
7. **Home sharing**: the iPhone serves, like the Android app; it is not a
   client (section 6, phase 6).
8. **Others**: an unsigned IPA on each GitHub release, plus an optional
   SideStore source attached to it (section 7).
9. **Weekly reinstall**: checked at once by an install over an installed
   build, confirmed naturally during the week; it does not gate phase 0
   (section 7).

## 14. Phase 1: the engine artefact (2026-12-06)

Done, without the upstream proposal (below). What it is, and the decisions
taken on the way, with the owner away:

- **The script**: `packages/amule_engine/tool/engine_ios.sh` (`build`,
  `check`, `install-local`), in the style of `engine_binaries.sh`. It
  downloads and verifies the four source archives, applies the patches,
  builds wxBase, Crypto++ and aMule for `arm64-apple-ios26.0` and the arm64
  Simulator, links `AmuleDaemon` and `AmuleApi` from CMake's own link lines,
  refuses frameworks that export more than their entry points, are not built
  for iOS 26 on the right platform, or share an Objective-C class, and writes
  the two XCFramework zips, the source archive and `SHA256SUMS`. The
  frameworks' bundle ids are `amule.engine.ios.AmuleDaemon` and
  `…AmuleApi`, after the plugin's Kotlin package: phase 0's
  `org.amule.ios.*` used upstream's domain for a build upstream does not
  publish. Paths with spaces are not supported. Measured on
  the owner's Mac in `docs/vendor/ios.md`.
- **The patches**: `packages/amule_engine/tool/ios_patches/`, applied in
  order. `0001` is phase 0's patch, unchanged. `0002` is the assert fix: in
  library mode both entry points install a wx assert handler that writes the
  assertion to stderr and returns, so an assertion no longer ends the app
  (aMule's `OnAssertFailure` raised `SIGABRT`, and wx traps on an assertion
  inside another). Why `strftime` failed in wx's log timestamp on the device
  is not understood; with the handler it costs an empty timestamp, not the
  app. The `TempDir`/`IncomingDir` fix is not a patch: it is phase 2's Swift
  side (section 9).
- **Pins**: all in `amule_release.properties` — aMule's source release
  `aMule-3.2.0-src.tar.gz` (the release's own asset, equal to the tag plus
  generated man pages), wxWidgets 3.3.4, Boost 1.92.0 (both hashes equal to
  the ones their projects publish), and **Crypto++ 8.9.0's release zip**
  rather than phase 0's clone of master (`5873a73`, 8.9.0 plus later
  commits): a release archive has a stable hash, a commit's generated archive
  does not promise one. The four headers the iOS SDK lacks
  (`netinet6/in6_var.h` and three `sys/`) are copied from the same Xcode's
  macOS SDK at build time, never committed.
- **Two zips, not one** `AmuleEngine.xcframework.zip`: SwiftPM wants one
  XCFramework per binary target, named after it, and each target its own
  checksum. Keys `ios-daemon.*` and `ios-api.*`; `ios.revision` counts
  rebuilds at the same aMule version; the URL is
  `https://github.com/fedehsq/mulo/releases/download/amule-ios-{version}-{revision}/{file}`.
- **Publishing**: `.github/workflows/engine-ios.yml` builds on a macOS
  runner on a pull request that changes the properties, the script or the
  patches, and on the
  tag `amule-ios-3.2.0-1` makes a **draft** release — but only of zips equal
  to the pinned hashes (`engine_ios.sh check`). So the hashes are committed
  first, then the tag publishes those bytes; a person publishes the draft.
  This needs the build to be reproducible from one machine to the next with
  the same Xcode (build paths mapped away, `SOURCE_DATE_EPOCH`,
  `ZERO_AR_DATE`, deterministic zips); if the runner's Xcode differs from the
  one that made the pinned hashes, the pinned hashes are replaced with the
  runner's, from the build's uploaded artifact, before tagging. **Xcode is
  pinned to 27.2** (Xcode 27.2, build 27B52, iOS SDK 27.2, the owner's): the
  workflow selects `/Applications/Xcode_27.2.app` and fails, saying so, when
  the runner does not have it. Both the `macos-26` label and the Xcode it
  carries are **unverified until the first run** of the workflow; the
  repository does not exist yet. **2026-12-18**: the first tag run failed
  there — `macos-26` carries Xcode 26.0 to 26.6 only, no 27.x — so the
  workflow pins **Xcode 26.6** (`/Applications/Xcode_26.6.app`), and the
  hashes are re-pinned from that workflow's own build.
- **The pinned hashes today** are those of the owner's Mac build (Xcode 27.2),
  the one verified on the Simulator and the iPhone (`docs/vendor/ios.md`,
  *Phase 1*). The repository `github.com/fedehsq/mulo` does not
  exist yet, so the URL does not resolve: until the first release, phases 2
  and 3 use the **local override**: `engine_ios.sh install-local <dist>`
  unzips the two XCFrameworks into the Swift package's `LocalEngine/` (not
  committed), and `Package.swift` (phase 2) will declare them by path when
  `AMULE_ENGINE_IOS_LOCAL=1` is in the environment, by URL and checksum
  otherwise. An environment variable, not the folder's presence: tried with
  a scratch package, SwiftPM cached a manifest that looked at the disk and
  kept answering "local" after the folder was gone, while a manifest reading
  the environment is re-evaluated when it changes. The scratch manifest,
  for phase 2 to copy:

  ```swift
  func engine(_ name: String, checksum: String) -> Target {
      if ProcessInfo.processInfo.environment["AMULE_ENGINE_IOS_LOCAL"] != nil {
          return .binaryTarget(name: name, path: "LocalEngine/\(name).xcframework")
      }
      return .binaryTarget(
          name: name,
          url: "https://github.com/fedehsq/mulo/releases/download/amule-ios-3.2.0-1/\(name).xcframework.zip",
          checksum: checksum)
  }
  ```

  Built with `AMULE_ENGINE_IOS_LOCAL=1` for the Simulator, it linked; Xcode
  opened from the Dock does not see a shell's environment
  (`launchctl setenv` does), which phase 2 must say in the plugin's README.
  The no-binaries guard of section 9 must read committed files only
  (`LocalEngine/` holds two frameworks on a developer's disk).
- **Licences**: `apps/shared/assets/licenses/amule/ios/` holds wxWidgets',
  Crypto++'s and Boost's texts from the pinned archives (the first two equal
  to the Android build's), and PCRE2's, which wxBase builds as its regex
  library and both frameworks link (62 `_pcre2_*` symbols); aMule's own are the existing `amule/LICENSE.md`
  and `THIRDPARTY.md`, equal to the source release's. The licence page lists
  «aMule (iOS build)»; `SOURCE.txt` points at the source archive.
- **Not done, and why**: the patch set is **not proposed upstream** — that
  is the owner's to send, from the owner's account. The rest of section 10's
  patch list (signal handlers, `exit()` on fatal paths, `ExitMainLoop`,
  NAT64, `MediaProbe.cpp`'s spawn) is not in the patch set yet: phase 1 was
  asked for phase 0's patch and its two fixes, and those items need the
  plugin's lifecycle (phase 2) to be tried against.

## 15. Phase 2: the plugin's iOS side (2026-12-06)

Done: the engine starts, runs and is governed from the plugin, and the
plugin's example app reaches `ec_connected` on the Simulator and on the
iPhone 17 through `amule_api` unchanged. What it is, and the decisions taken
with the owner away:

- **The Swift package** `packages/amule_engine/ios/amule_engine/`: the plugin
  target (`amule_engine`, on `FlutterFramework` and the two binary targets),
  `AmuleEngineCore` (the decisions, Foundation only) with its Swift Testing
  suite, and `AmuleEngineEntryPoints`, a C target that only declares
  `amuled_main`, `amuled_save_now` and `amuleapi_main` — the frameworks ship
  no header, and a declaration beats `@_silgen_name`. No podspec: the plugin
  is SwiftPM only.
- **`swift test` needs `AMULE_ENGINE_HOST_TESTS=1`.** The first manifest
  chose the test-only shape by looking for `../FlutterFramework` on disk.
  After a `swift test` in the plugin's folder, the example's Xcode build got
  the same, cached answer ("product 'amule-engine' not found") — the cache
  phase 1 met with `LocalEngine/`, which keys on content and environment, not
  on the package's path. So the test shape is chosen by an environment
  variable, like the local engine.
- **The Simulator is arm64 only**: the frameworks have no x86_64 Simulator
  slice, and `flutter build ios --simulator` builds both, so the link failed
  on x86_64. The host app excludes it
  (`EXCLUDED_ARCHS[sdk=iphonesimulator*]=x86_64`, in the example's
  `Debug.xcconfig`/`Release.xcconfig`; the README says so). Phase 3 does the
  same in `apps/mulo/ios/`. Not a rebuild of the artefact: an x86_64 slice
  would only serve Intel Macs.
- **Lifecycle, as decided (C3)**: the threads start once, when the engine is
  wanted and the network allowed; a launch after «Ferma», or on mobile data
  with «Wi-Fi only», starts none. «Ferma» and a metered network (Android's
  `decideNetworkAction`, its 15 s grace, `NWPathMonitor` facts: Wi-Fi or
  cable and not expensive) take the running engine off the networks
  (`POST /networks/disconnect`) and pause the downloads that were
  `downloading` or `waiting`, recorded in `.engine_state` in the engine's
  folder before the pauses; «Avvia» or the Wi-Fi connect and resume only
  those.
- **Uploads while stopped** (review of phase 2): disconnected and paused,
  amuled still listens, and peers already queued for our shared files kept
  their slots — on mobile data, data the person said not to spend. Android
  stops amuled; here it cannot be stopped, and its listener cannot be closed
  in process either (a new `tcp_port` is only stored, not bound, in 3.2.0's
  `CPreferences::SetPort`). So a suspension also sets, through
  `PATCH /preferences`, `max_connection_count` 0 — `CListenSocket::OnAccept`
  then accepts at most one connection (it refuses once the open sockets
  exceed the limit), and `CUploadQueue` opens no new slot
  (`TooManySockets`) — and `max_upload_kibibytes_per_second` 1, the lowest
  real cap (0 is unlimited), for the slots already open, which
  `TooManySockets` does not kick. The cap stays, rather than the connection
  limit alone, for those open slots; but amuled's `CheckUlDlRatio` then
  lowers the download limit to 3 KiB/s (an upload cap under 4 forces
  download ≤ 3 × upload), so the download limit is recorded and restored
  too (second review: without it a stop left downloads at 3 KiB/s for
  good). The previous three values are written to `.engine_state`
  synchronously, before the change, and put back in one `PATCH` (amuled
  applies the upload limit before the download one) only if amuled still
  holds what the suspension left (the LAN upload policy's rule): a profile
  the person picked meanwhile stays. Values that look quiet are never
  recorded as the person's. Measured on the Simulator, «Ferma»→«Avvia»:
  50/200/500 (up/down/connections) → 1/3/0 → 50/200/500, and 0/0/500 →
  1/3/0 → 0/0/500. Measured on the Simulator, with an ed2k
  download running: before «Ferma» 0/500 (the defaults), up 22 B/s;
  stopped for 60 s, 1/0 and up 0 B/s at every 10 s sample; after «Avvia»
  0/500 again and up 301 B/s. **Residual risk**: the socket stays bound, so
  the kernel still completes TCP handshakes into its backlog, and a peer
  can spend a SYN and an ACK on us; open upload slots may trickle under
  1 KiB/s until they time out (none was seen).
- **The phase follows what amuleapi confirmed** (review): a step that times
  out, or whose call fails, is tried again 15 s later; a refused login is a
  `failed` (`gaveUp`) engine, since every further attempt would count
  against amuleapi's limiter, shared with Dart. `stopped` is claimed once the
  downloads are paused and the limits quiet, right before the
  disconnection (Dart, told after it, would see the networks drop first and
  heal them), and taken back if the disconnection fails. `running` waits for
  the first healthy `/health`. A file the start cannot prepare is a
  `failed` engine, not threads on stale paths. Ports are mapped only for an
  engine on the networks, and forgotten (no renewal) at «Ferma».
- **«Riavvia»** after a failure does nothing on iOS: `NativeEngineState`
  carries `restartable` (false on iOS, true on Android), and the app shows
  the «close and reopen» advice through `EngineLifecycle.canRestart`, with
  no platform question in the UI. The gateway reports `stopped`/`waitingForWifi`, which holds Dart's
  reads — without that, `EngineSyncService`'s automatic reconnection would
  undo the stop within 15 s. A returned entry point is `failed`/`gaveUp`
  until the next launch. `autoStartOnResume` has no meaning on iOS and is
  ignored: the engine never ends while the app runs.
- **The Swift side's own amuleapi session** (`AmuleApiSession.swift`), as
  Android's third client: its own token over `URLSession` on the loopback,
  no ATS exception needed (Simulator and device), and no login after a
  refused one until the next launch.
- **Files**: `amule.conf` and `amuleapi.conf` written whole the first time
  and section by section at every start (`TempDir`/`IncomingDir`, ports,
  `ECAddress`/`ECPassword`, `[AmuleApi] Enabled=0`; `[Server] BindAddress`
  and `[EC] Host` on the loopback). No `AppVersion` in the template: amuled
  writes its own, and the version stays in the properties file alone.
  `amuleapi-passwords` is a bare MD5 record, rewritten when the keychain's
  secrets are new or the file is gone (the keychain survives the app's
  removal, the container does not). `server.met`/`nodes.dat` downloaded from
  the config's URLs when missing, as on the desktop: no copy in the plugin.
- **Not done here, on purpose**: disconnecting on every hide with the
  keep-alive off (section 3). Phase 0 measured ten minutes of suspension
  without losing the server, and a disconnection on every app switch costs
  the queues; it belongs with the keep-alive, in phase 4, measured. The save
  on hide (`amuled_save_now`, in a background task) is done. The rest of
  section 10's patch list (signal handlers, `exit()`, NAT64, the media
  probe) is still open.
- **NAT-PMP/PCP** ported from the Kotlin protocol, without UPnP; the gateway
  from the `PF_ROUTE` dump parsed in pure Swift (the iOS SDK has no
  `net/route.h`), checked against the Mac's own table. Mapped when the path
  is unmetered, renewed at half the lease. On this router (no NAT-PMP/PCP)
  it logs Low ID, as phase 0 measured; High ID is still to be seen
  elsewhere.
- **Exports and home sharing** answer as on the desktop until phases 5 and
  6: no exports, `confirmExported` → `unverifiable` (so the engine's file is
  never deleted), sharing unavailable, `openCamera` → `noApp`;
  notifications `granted`, as the plugin posts none.

Verified:

- `AMULE_ENGINE_HOST_TESTS=1 swift test`: 28 tests (conf, secrets,
  lifecycle, Wi-Fi only, state file, bootstrap files, NAT-PMP/PCP, route
  dump); a deliberate break of the `TempDir` rewrite reddens them.
- The guards (`apps/mulo/test/architecture_test.dart`), each broken once on
  purpose: checksums and URL, the bridge outputs, the loopback bind, the
  backup exclusion.
- **Simulator** (iPhone 17e, iOS 27.0), the example with the local engine:
  `running`, `EC connected: true`, Kad connected; on a run driving the
  gateway, an ed2k link's download went `downloading` → «Ferma»: `stopped`,
  eD2k disconnected, Kad off, the download `paused` → «Avvia»: `running`,
  both connected, `downloading`. Relaunched with `stopped=true`: `stopped`,
  no port open. The engine's folder carries the backup exclusion, and
  amuleapi rewrote the MD5 record as PBKDF2.
- **iPhone 17** (iOS 27.0, the owner's free team): the example's release
  build, signed by the free team (both frameworks too), installed under the
  phase-0 harness's bundle id `com.fedeveloper.mule4dummies.phase0` (so no
  new App ID; it replaced the harness): `running`, `EC connected: true`,
  eD2k connected (Low ID), Kad connected (firewalled). The harness's
  `amule.conf` was migrated in place to the new container's paths.

What phase 3 inherits: `apps/mulo/ios/` with iOS 26, the x86_64 Simulator
exclusion, `NSLocalNetworkUsageDescription`, SwiftPM on; building with
`AMULE_ENGINE_IOS_LOCAL=1` until the `amule-ios-3.2.0-1` release exists (its
URL is pinned in `Package.swift`); the CI `swift test` step with the
environment variable; and the Info.plist guards of section 9.

## 16. Phase 3: the app's runner and CI (2026-12-06)

Done, apart from a search on the device (below). What it is, and the
decisions taken with the owner away:

- **The runner**, `apps/mulo/ios/`, from `flutter create --platforms=ios`
  (Flutter 3.50 writes the UIScene template: `SceneDelegate`,
  `UIApplicationSceneManifest`), then fitted by hand. Its settings sit in
  **`ios/Flutter/AppInfo.xcconfig`**, included by `Debug.xcconfig` and
  `Release.xcconfig`, not in the project file: `PRODUCT_NAME` `Mulo`, the
  bundle id `com.fedeveloper.mule4dummies`, `IPHONEOS_DEPLOYMENT_TARGET`
  26.0 and the x86_64 Simulator exclusion. Section 9 asked for the target
  "written once": the project file had it three times (15.0) and has none
  now; the Podfile's `platform :ios, '26.0'` is the one repetition
  CocoaPods needs, held equal by the guard. The bundle id lives there so
  that a local file can replace it (next point): a value in the project
  file would win over every xcconfig.
- **Signing**: nothing committed. `flutter create` had written the first
  team in the keychain (not the owner's free one) into the project file; it
  is gone, and AppInfo ends with `#include? "Signing.local.xcconfig"`,
  git-ignored.
- **`Info.plist` holds only what this phase needs**: «Mulo.» as
  `CFBundleDisplayName`/`CFBundleName`, and `NSLocalNetworkUsageDescription`,
  because the engine's NAT-PMP/PCP request raises the Local Network prompt
  (phase 0). Not yet, each with its phase: `NSBonjourServices` and
  `CFBundleURLTypes` (6), `UIBackgroundModes` `audio` (4),
  `UIFileSharingEnabled` and `LSSupportsOpeningDocumentsInPlace` (5). The
  guards already hold their shape (a URL scheme other than the pairing one,
  a Bonjour type other than `LanProtocol.serviceType`, red).
- **Texts**: `developmentRegion` `it`, `it.lproj`/`en.lproj/InfoPlist.strings`
  (the local network's sentence), as on macOS.
- **The icon**: one 1024 px universal image, from `mulo_tv_icon.svg` (the
  full-bleed one), by `tool/brand_icons.sh`. Not the tile: iOS masks the
  icon itself, and the tile's transparent corners would be black. The PNG is
  RGB, with no alpha channel, as Apple asks of an app icon.
- **media_kit**: `media_kit_libs_ios_video` 1.1.4 pinned (risk 7 did not
  bite: the 2023 carrier builds with Xcode 27.2 and plays). CocoaPods next to
  SwiftPM, `Podfile.lock` committed.
- **The app's wiring**: the home sharing client was built wherever the
  gateway does not serve, and the iPhone does not serve yet: it would have
  shown «Sul telefono», and a client there needs the multicast entitlement a
  free team cannot have (section 13, decision 7: the iPhone is a server,
  never a client). So the gateway gained a capability of its own,
  `EngineGateway.lanClientAvailable` — true on `NeutralEngineGateway`, false
  on `NativeEngineGateway` (both phones), settable on `FakeEngineGateway` —
  and `bootstrap()` builds the client where it is true: no platform question
  outside `AmuleEngine.start`. Tested on both gateways in the plugin, and
  `bootstrap()`'s condition by a guard (it starts the real plugins and runs in
  no test). The rest needed nothing: the gateway already answers on iOS.
- **Guards** (`apps/mulo/test/architecture_test.dart`, each broken once on
  purpose): the deployment target, the x86_64 exclusion, the bundle id's
  place, the scenes, no team committed; no entitlement a free team cannot
  sign; URL schemes; the local network in both languages with
  `developmentRegion` `it`; the product-name guard reads the iOS
  `Info.plist`, `InfoPlist.strings` and `PRODUCT_NAME`. The media_kit carrier
  guard took `ios` from the runner folder unchanged.
- **CI**: a job of its own, `ios-build` (`macos-26`, 60 minutes), not a step
  of `macos-build`: the release `Package.swift` points at does not exist, so
  the job builds the frameworks with `engine_ios.sh build` when its cache
  misses (keyed on the properties, the script and the patches) — chosen over
  the `engine-ios` workflow's artifact, which lives in another workflow's
  run, expires, and is made only when the engine changes. Then
  `install-local`, `flutter build ios --simulator --debug` with
  `AMULE_ENGINE_IOS_LOCAL=1`, and the app launched on a Simulator until its
  own engine answers `ec_connected` on 4713 (the Simulator shares the Mac's
  loopback); the Simulator is an iPhone on an iOS 26 or later runtime. The
  job uses the runner's **default Xcode**, unlike `engine-ios.yml`, which
  pins 26.6 (27.2 until 2026-12-18) for the published hashes: here the frameworks are only linked,
  so the version is printed and made part of the engine cache's key instead.
  **Not run yet**: the repository has no remote; the runner's Xcode and the
  build's duration there are to be seen on the first run.

Verified:

- `fvm dart analyze`; `fvm flutter test --exclude-tags golden` in
  `apps/mulo`; `AMULE_ENGINE_HOST_TESTS=1 swift test` in the plugin's
  package.
- **Simulator** (iPhone 17e, iOS 27.0, debug, local engine): «Connesso»;
  a search for «debian netinst» (136 results, then more) and Debian 13.6.0
  netinst downloading; Big Buck Bunny (2008, AVI, 125 MB, CC BY) downloaded
  at about 2.7 MB/s and its preview opened at about 72%, playing; the
  Settings tab; Italian and, relaunched with `-AppleLanguages (en)`, English.
  Driven with no tap tool: through the debug app's VM service, evaluating
  pointer events in the gestures library (a scratch script, not committed).
  Seen: the settings' save folder row still says «Memoria interna > Download
  > Mulo» with «Cambia», which does nothing on iOS — the gateway's
  phase-2 answer (`kind: downloads`); phase 5 owns it.
- **iPhone 17** (iOS 27.0): Xcode has no Apple account signed in on this
  Mac, so the free team could not make a profile for the new App ID
  `com.fedeveloper.mule4dummies` («No Accounts»). The release build was made
  unsigned (`--no-codesign`, with the phase-0 id
  `com.fedeveloper.mule4dummies.phase0` in the local xcconfig) and signed by
  hand with the owner's Apple Development identity and its profile for that
  id, replacing phase 2's example. The
  engine started; amuled's log: «Connected to Kad (firewalled)», «Connected
  to eMule Sunrise with LowID»; the app showed «Connesso». **A search on the
  device was not made**: a release build has no VM service, and a debug one
  launched by `flutter run --use-application-binary` stayed blank waiting
  for LLDB, which did not attach. It needs a person's tap.

What phase 4 inherits: the runner as above, with no `UIBackgroundModes` yet
(its keep-alive adds `audio` and its texts to `InfoPlist.strings`); the real
App ID, once Xcode is signed in to the free team's account; the device search
to try by hand; the CI job's first run.

## 17. Phase 4: the background keep-alive (2026-12-06)

Done in code, measured on the Simulator and on the iPhone 17 with the app in
the background; **the hour with the screen locked is PENDING** (it needs the
owner, checklist below). What it is, and the decisions taken with the owner
away:

- **The switch**, «Continua a scaricare a schermo spento» / "Keep downloading
  with the screen off", in Settings › Motore, with section 3's wording as its
  subtitle (the cost said next to the switch, not after). **Off by
  default.** Shown by capability: `NativeEngineState` carries
  `backgroundKeepAliveAvailable` (true on iOS, false on Android, whose
  foreground service always keeps the engine) and `backgroundKeepAlive`;
  `EngineLifecycle` mirrors both, `NeutralEngineGateway` offers nothing, and
  the screen asks no platform question. `EngineHostApi.setBackgroundKeepAlive`
  (pigeon, the three outputs regenerated; a no-op in Kotlin) sets it; a
  refusal shows the «resta com'era» snackbar of «Wi-Fi only». The native
  side keeps it in `.engine_state` (`keep_alive=true`), like «Wi-Fi only».
- **When** (`keepAliveWanted`, pure, in `AmuleEngineCore`): the switch on, the
  engine `running` — so not after «Ferma», not waiting for Wi-Fi on mobile
  data, not failed, not still starting — and the last downloads read worth
  it (`downloadsWorthKeepingAlive`, `amule_api`'s `downloadsInProgress` in
  Swift: a download with someone to download from, or hashing, allocating or
  completing; a file nobody has does not drain the battery all night). The
  two are held together by one fixture both suites read,
  `packages/amule_api/test/fixtures/downloads_in_progress.json`. The
  runner reads `GET /api/v1/downloads` itself every 10 s
  (`keepAlivePollSeconds`) while the switch is on and the engine is on the
  networks: Dart's reads are silenced when the app is hidden
  (`onAppPaused`), and the decision stays on the side that applies it. The
  ~30 s iOS leaves a hidden app cover a download added just before the lock.
- **How** (`AmuleKeepAlive.swift`): `AVAudioSession` `.playback` with
  `.mixWithOthers` (never stops the person's music, no Now Playing entry),
  one second of 16-bit silence built in memory (`silentWav`, so the plugin
  ships no audio file) looped by an `AVAudioPlayer`, as phase 0's harness
  did; stopped when no longer wanted, the session left active (review):
  the session is the app's one, and deactivating it would stop every
  player in it — the preview's sound, if the last download finished while
  the person watched — while a mixable session interrupted nobody, and an
  app with nothing playing is suspended all the same. mpv (the preview)
  sets the session too, so every start re-asserts the category with
  exactly `.mixWithOthers`.
- **Interruptions** (`keepAliveAudioStep`, pure): a call or Siri stops the
  audio; nothing is tried during it (activation would fail, or take the
  call's audio); at its end the loop restarts **whatever `shouldResume`
  says** — the hint is about audio a person listens to, and without the
  silence the app is suspended mid-download. An app suspended during the
  call may never hear the interruption end, so coming back to the
  foreground clears it too. A route change (headphones out) restarts a
  player it stopped; a media services reset drops the dead player, and
  builds a new one at once if the audio is wanted, at the next start
  otherwise. Each poll
  looks again, so a failed start is retried within 10 s.
- **Hashing is not throttled**, a decision on phase 0's numbers: a finished
  755 MB file hashed in about a second, the process stayed at 1.3–2.7 % of
  a core in the background, and the CPU monitor's limit is 80 % over 60 s.
  Even a file ten times larger stays far under it, and on the iPhone this
  phase two files finished in the background, hashed in a second each, with
  no kill (below). If a kill at completion
  is ever seen (`EXC_RESOURCE CPU_FATAL` in the device's logs), deferring the
  completion is the remedy, in the patch set.
- **`BGContinuedProcessingTask` and `BGProcessingTask`: not tried**, so no
  `processing` background mode (section 3 kept them only as experiments that
  add something). The keep-alive holds, and for whoever turned it on neither
  adds anything; for whoever did not, a per-download task starts only from
  a tap, shows a system Live Activity, and is the first ended when it makes
  no progress, which a P2P download with no source does all the time; and
  an overnight `BGProcessingTask` runs only when the system chooses, while
  the keep-alive already runs then. Left open, not planned.
- **Not done, still open**: disconnecting the networks on every hide with
  the keep-alive off (section 15). Phase 0 saw ten minutes of suspension
  cost nothing, and this phase's ten minutes off found the same (below); a
  longer suspension is still to be tried. Phase 6 adds a paired device's stream
  as the second input of `keepAliveWanted`.
- **Guard**: `UIBackgroundModes` is `audio` alone (`architecture_test.dart`,
  broken once on purpose with `fetch`).

Verified:

- `AMULE_ENGINE_HOST_TESTS=1 swift test`: 42 tests, 10 of them the
  keep-alive's (when, the downloads' body, the audio events, the WAV); a
  deliberate break of the foreground's clearing and of «hashing» reddened
  their tests. `fvm dart analyze`; the app's suite (the settings' switch by
  capability, its refusal; the guard), the plugin's (the bridge both ways,
  the desktop offering nothing); the Kotlin suite compiles and passes.
- **Simulator** (iPhone 17e, iOS 27.0, debug): the switch shows in
  Settings › Motore, off; on, it is written to `.engine_state`; the audio
  starts within 7 s of a download finding sources (not while the only
  downloads have none), stops 2 s after every download is paused, at once
  with the switch off, and with «Ferma» (`docs/vendor/ios.md`, *Phase 4*).
- **iPhone 17** (iOS 27.0, release, the owner's free-team identity, the
  phase-0 id; the switch and the downloads set by writing `.engine_state`
  and amuled's `ED2KLinks` from the Mac; Settings brought to the front,
  the lock not controlled; `docs/vendor/ios.md`, *Phase 4*). **Keep-alive
  on**: 14 minutes in the background, +670 MB at about 0.8 MB/s, no missed
  heartbeat, and **two files finished and hashed in the background** (one
  second each); once nothing was left worth it, the audio stopped and the
  app was suspended within 35 s. **Keep-alive off**: suspended within 25 s
  of leaving the app; after 10 minutes, back at once, with no disconnection
  in amuled's log.

**PENDING, for the owner — the hour locked** (section 11, criterion 3, and
the battery). With the app installed from this branch:

1. Charge the iPhone above 80 %, unplug it, and note the battery percentage
   and the time.
2. Open the app, Settings › Motore: turn on «Continua a scaricare a schermo
   spento».
3. Start a large legal download with sources (a Linux ISO not downloaded
   yet: Debian's DVD image, or an Ubuntu release), and wait until the
   Download tab shows it receiving (KB/s above zero).
4. Lock the phone with the side button, and leave it locked, untouched and
   unplugged, for **60 minutes**. No call during it (or note the time of
   one: after the call, the download should go on by itself).
5. Unlock, open the app, and note: the download's progress against step 3
   (it must have grown by more than the ~30 s of a suspended app), the
   battery percentage, and the time.
6. Settings › Privacy & Security › Analytics & Improvements › Analytics
   Data: look for an entry named `Mulo` or `Mulo.phase0` from the hour
   (`…cpu_resource…`, `JetsamEvent…` naming it): there should be none.
7. Turn the switch off, start the download again, lock for 5 minutes,
   unlock: the download must not have moved after the first ~30 s (the
   switch off really lets iOS suspend the app).

Pass: steps 5 and 6 as described. Write the numbers (growth, battery drop
per hour) into `docs/vendor/ios.md`, *Phase 4*.

## 18. Phase 5: the copies in Files (2026-12-06)

Done. The finished files are copied into the app's `Documents/`, which Files
shows as «On My iPhone › Mulo.» («Su iPhone» in Italian, as iOS 27 labels
it). What it is, and the decisions taken with the owner away:

- **Where the exporter lives: Swift**, as Android's lives in Kotlin, not the
  desktop's Dart `DesktopExporter` driven by the downloads reads. The native
  side owns the folders, needs no new bridge for a clone or for paths, and
  copies what finishes while Dart's reads are silenced (hidden app,
  keep-alive on). The desktop's rules are ported, not shared: the pure
  half in `AmuleEngineCore/ExportDecisions.swift` (ledger JSON in the
  desktop's format, the free name, settling a pending entry, our leftovers,
  which files to copy, which copy is this original's), with Swift tests;
  the file work in `AmuleEngineCore/FileExporter.swift`, tested on a
  temporary folder with its file calls injectable (a name taken at the
  reservation, a rename that fails, our leftovers only, a pending entry
  settled, an unreadable ledger); `AmuleExporter.swift` only schedules it.
- **No question waits for a copy** (review): the copies run on their own
  queue; pigeon's questions on another, over a snapshot of the ledger behind
  a lock, replaced only after each save. A full copy of gigabytes (no clone)
  would otherwise have held `getSaveFolder` past Dart's 3 s and left
  Android's «Memoria interna» and «Cambia» on screen. Each copy logs once
  whether it was a clone or a full copy, with no file name.
- **What differs from the desktop**: one folder, so the ledger keeps the
  copy's name and no folder (the container's absolute path changes at every
  install); the files to copy are the ones in `Incoming` (Android's way),
  with a `DispatchSource` on the folder, a pass at start and one on the
  return to the foreground — independent of the engine's threads, so a launch
  after «Ferma» still copies what finished before; no write probe and no
  timeouts (a local folder); empty files are not copied (Android's rule).
  Once per file, as on the desktop: a copy deleted in Files is not made
  again. A `clonefile` (no extra space), `FileManager.copyItem` where it
  fails; under `.amule-copy-<hex>` first, so an exit mid-copy leaves no
  truncated film in Files.
- **`Documents/` root, not a subfolder**: Files already shows it under the
  app's name, and `Mulo/` inside «Mulo.» would be a second, empty-looking
  step. `exportFolderName` still switches the copies off when null.
- **In place, the desktop's model**, decided with the folder: the native
  side answers `NativeSaveFolderKind.appDocuments` (`SaveFolderKind
  .appDocuments` in Dart, `canChoose` false: no «Cambia», no document
  picker in this phase), and the gateway then exposes
  `FileExports.inPlace(canOpen: desktopCanOpenFile)`: no phases, the X on
  every finished file with the copy checked at the tap. One fact, so no
  separate capability flag. `NativeSaveFolder.copiesHalted` (nullable, so
  Kotlin is untouched) carries an unreadable ledger to the row, and
  `onIpad` the device family, so an iPad reads «File > Su iPad > Mulo.» /
  "Files > On My iPad > Mulo." (the app targets both families; the UI asks
  no platform question).
- **Data protection, set rather than assumed** (review): the engine's
  folder and `Documents/` get `completeUntilFirstUserAuthentication` at
  every start. It is iOS's default today; a Data Protection capability
  added later would make new files `complete`, and the engine would fail on
  its first write behind the lock (guarded). Set with
  `FileManager.setAttributes`: `URLResourceValues.fileProtection` is
  read-only. The engine started on the iPhone with it.
- **The ledger trusts no name**: an entry whose name or copy name is not a
  plain name is dropped when read (review).
- **«Apri»** is the share sheet (`UIActivityViewController`) on the copy, or
  the engine's file without one: iOS has no default app, and the sheet
  offers the apps that take the file, «Salva su File» included. It is
  system UI, like Android's chooser, so it stays in the plugin (CLAUDE.md:
  the plugin draws nothing of its own); the desktop injects its picker only
  because the desktop plugin has no native code. The ban list is checked by
  the Dart gateway before the call, as on the desktop.
- **«Mostra nella cartella»** opens Files through `shareddocuments://` and
  the `Documents/` path (a new host method, `showExportInFolder`; Kotlin
  answers `notAllowed`). Files then shows «Su iPhone» with the «Mulo.»
  folder in it — the folder revealed in its parent, one tap from the file;
  the file's own path opens its preview instead, which is «Apri»'s job. An
  undocumented scheme Files answers to: if it stops, the answer is `noApp`
  and the snackbar says so. `missing` when the copy is not there: the
  engine's own file is not in Files.
- **`confirmExported`**: `confirmed` only with this original's copy (by
  signature, its modification time included) there with its size; `noCopy`
  otherwise (a new `NativeExportCheckStatus`), and the app asks the
  desktop's question («lo cancello anche dal disco»). The folder returned is
  `Incoming`'s path, the one written into `amule.conf`, which the engine's
  description of the file matched on the Simulator. On the iPhone that path
  is `/var/mobile/…` (a symlink to `/private/var/…`), and `sameDirectory`
  compares strings: amuled keeps the path as configured, unresolved — its
  log names `/var/mobile/…/Incoming/…` and `/var/mobile/…/Temp/…` — and the
  path returned is the same expression the conf is written from, so the two
  strings agree. **PENDING**: the X tapped on the device (no way to tap
  from the Mac); the analysis above says it passes.
- **Backups**: unchanged, as section 13 decided. Only the runner sets
  `isExcludedFromBackup`, only the exporter names `.documentDirectory`
  (guarded, with the two `Info.plist` keys): `Incoming` never in
  `Documents/`, the copies never out of the backup.
- **Not done**: a document picker for another folder; a notification when a
  file finishes; Files' own «Recenti» at the very first launch of Files (the
  first `shareddocuments://` on a fresh Simulator opened «Recenti»; later
  ones the folder). A file that appears in `Incoming` empty and grows there
  is not seen until the next pass (a write inside a file does not change the
  folder): amuled moves a finished file in with a rename, full size, so it
  does not happen with the engine; a file pushed by `devicectl` was copied at
  the next launch. One that grew there would be copied at its size then.

Verified:

- `AMULE_ENGINE_HOST_TESTS=1 swift test`: 59 tests, 16 of them the
  exports' (9 decisions, 7 on a temporary folder); deliberate breaks (a
  failed copy no longer remembered, the reserved name left behind after a
  failed rename) redden them. The
  gateway's tests (the folder, in place, the ban, the folder shown, `noCopy`),
  the settings row by kind, and the guard (broken once with
  `UIFileSharingEnabled` false).
- **Simulator** (iPhone 17e, iOS 27.0, debug): at launch Big Buck Bunny and
  Debian 13.6.0 netinst, already in `Incoming`, appeared in `Documents/` and
  in Files › Su iPhone › Mulo. (2 items); «Apri» opened the share sheet;
  «Mostra nella cartella» opened Files; the X on Big Buck Bunny asked the
  usual question and removed it (the engine's file gone, the copy kept);
  with Debian's copy deleted by hand, the X asked «Cancellare il file?»; at
  the next launch Debian was not copied again. Settings › Cartella di
  salvataggio: «File > Su iPhone > Mulo.», English «Files > On My iPhone >
  Mulo.», no «Cambia».
- **iPhone 17** (iOS 27.0, release, signed by hand with the owner's
  identity, the phase-0 id): at the first launch of this build the eight
  files in `Incoming` (Big Buck Bunny, Debian 12.10/13.5/13.6/13.8/testing,
  Linux Mint 22.3, Ubuntu 26.04 server; about 11 GB) were all in
  `Documents/` within 25 s, the ledger with eight settled entries (read with
  `devicectl device copy from`). That build did not log the copy's kind;
  after the review a 20 MB file pushed into `Incoming` was copied at the
  next launch and logged «Finished file copied as a clone» (console
  captured with `OS_ACTIVITY_DT_MODE`), so `clonefile` works from
  `Library/Application Support/` into `Documents/` on the device. The
  phase-0 harness's files in that container's `Documents/` (`out/`,
  `events.log`, `metrics.jsonl`, `cmd.json`, `lan-*.der`) were ours, and
  were removed once with `pymobiledevice3 apps rm` (`devicectl` has no
  delete); Files now shows only the copies.

What phase 6 inherits: the exports in place, so a served file is the
`Incoming` original (home sharing lists `Incoming`, not the copies, as on
Android); `appDocuments` as the folder's kind; the `showExportInFolder` host
method, which Android answers `notAllowed`.

## 19. Phase 6: home sharing, the iPhone serves (2026-12-06)

Done in code, with the protocol checked end to end from the Mac on the
iPhone 17; **the pairing and a playback are PENDING** (they need a person:
the Camera and a tap; checklist below). Option B of section 6, as
recommended. What it is, and the decisions taken with the owner away:

- **Swift: the TLS front only.** `AmuleLanIdentity.swift`: the Secure
  Enclave P-256 key of phase 0 (tag `amule.engine.lan.tls`,
  `AfterFirstUnlockThisDeviceOnly`, private-key usage), the certificate
  written by hand (`LanFrontDecisions.swift`, `CN=amule-lan`, 2000–2100,
  tested on the host by parsing it back and checking its signature), the
  `SecIdentity` found in the keychain; a key without its certificate makes a
  new identity. On the Simulator, which has no Secure Enclave, a software
  key (phase 0 saw one exported on the device despite
  `kSecAttrIsExtractable: false`, so the device never uses it).
  `AmuleLanFront.swift`: an `NWListener` with TLS 1.3 as both minimum and
  maximum, `requiredInterfaceType = .wifi`, `requiredLocalEndpoint` on the
  Wi-Fi address, never the wildcard (guarded, the Kotlin guard's twin).
- **The relay.** Each connection, once its handshake is done (10 s at most,
  8 at a time), is relayed to the Dart server on `127.0.0.1` after one
  line, `AMULE-LAN-RELAY <secret> <peer IPv4>\r\n`. The secret is 128 bits,
  new at every bind of the loopback server, compared in constant time: the
  loopback is shared by every app on the phone, and without it any of them
  could talk to the server around TLS. The peer's address feeds the
  per-address limits of §10. Bytes go both ways with backpressure (a read
  only after the last write was taken), so a stalled client stalls the
  Dart server's writes, which is how its 60 s stall rule sees it. The front
  writes the line at once, so the server waits 2 s for it, no more.
  **Residual risk**: another app on the phone can connect to the loopback
  server and hold the eight slots kept for the line, 2 s at a time; it
  cannot pass the secret, so it only delays the paired devices.
- **After the security review** (same day): an identity lookup that fails
  for any reason but «not there» (`errSecItemNotFound`) leaves sharing
  unavailable and the key in place (`lanIdentityAction`, tested): a
  keychain still locked would have unpaired every device; the certificate
  item is `AfterFirstUnlockThisDeviceOnly` like the key. The front lets
  eight handshakes run at once and two per address (the Kotlin server's
  §10 limits), keeps the handshaking connections and cancels them with the
  listener (none is relayed after a close), closes the listener itself
  when the app is no longer held, and opens only on the Wi-Fi's own
  address. The claim writes the clients' file before the list changes.
- **The loopback server in an isolate of its own** (`LanRelayIsolate`), as
  `main` did for the TV's proxy (`8cce3d6`): on iOS the UI isolate is the
  main thread's, and a busy screen there would slow every file served. The
  isolate mirrors what the server reads at every request (the clients, the
  stopped playbacks) and reads `Incoming` itself; a claim, a revocation,
  the streams and a list lifting a block go to `LanShareService` by
  message, the claim's answer carrying the new clients so the token is
  known before the response goes out. The relay secret crosses once, in
  the spawn message. Tested by serving 32 MiB and more while the test's own
  isolate spins for 4 s. On the iPhone a busy screen could not be produced
  from the Mac (no tap), so the before/after comparison the review asked for
  is not measured; the isolate was chosen anyway, as the owner prefers.
- **A stream lost its tail** (found measuring): through the front, three
  100 MB ranges in four arrived 8–58 KB short (curl's exit 18). The relay
  cancelled both connections as soon as the Dart server's side ended, and
  the send still on its way to the client went with them. Now the end of a
  side half-closes the other after the bytes already read, the relay ends
  when both sides have ended (a client that never closes is let go 10 s
  after the response), and a failure of the loopback connection once
  relaying is left to the pumps. After it, five ranges in five arrived
  whole.
- **Re-review**: a claim that throws on the service's side is answered
  `500 internal_error` (and one the service does not answer within 10 s,
  too), instead of holding its connection; the isolate's mirrors are
  refreshed right after each spawn, so an «Interrompi» or a revocation made
  while it started is not lost; `open()` refuses while the app is not held,
  read on main before the front's queue; and the certificate item of an
  existing identity is brought to `AfterFirstUnlockThisDeviceOnly`.
- **Bonjour through `DNSServiceRegister`** on `en0`, not `NWListener.service`:
  the record comes and goes (a known network, a pairing on a new one) without
  reopening the listener. A random 8-hex name per registration, TXT `v=1`.
- **The Wi-Fi's facts**: `getifaddrs` (`en0`, the numerically lowest IPv4,
  not link-local), the `PF_ROUTE` default gateway filtered to the Wi-Fi
  interface (the default route may be cellular's or a VPN's), and the resolver's IPv4
  servers through a small C target, `AmuleLanResolver` (`res_9_getservers`;
  Swift cannot reach libresolv's state). Sent to Dart on every path change,
  background/foreground and keep-alive change.
- **Dart: the server** in `amule_lan`'s `src/server/` (a new layer, guarded:
  nothing below imports it) — the Kotlin decisions ported one by one and
  tested against the shared fixtures, a loopback server written by hand
  like `AmuleLanServer.kt`, and `LanShareService`, which holds the state
  `AmuleLanSharing.kt` and `AmuleLanUpload.kt` hold. Its files are in
  `Application Support/amule-lan/` (`sharing.json`, `clients.json`,
  `networks.json`, `upload.json`, `identity.json`), created and excluded
  from backups by the runner. A new identity is noticed by the fingerprint
  stored beside them, not by a flag from Swift: a crash between the two
  could not then leave clients paired with a key that is gone.
- **The plugin does not know `amule_lan`.** The gateway asks the native side
  `hasLanFront`; where it says yes, `AmuleEngine.start(lanServer:)` builds
  the app's `LanServeHost` from a `LanServeContext` (the front, the
  configuration, the repository, the lifecycle) and the gateway shows its
  state and forwards the LAN methods to it, so the UI is the Android one,
  by capability. The app's `lib/services/lan_share_host.dart` maps the two
  packages' types. `bootstrap()` passing `lanServer` is guarded: it is
  optional, and without it the iPhone would show no sharing at all.
- **When it listens**: §5.1 with `foreground` = `held`, the app in the
  foreground or the keep-alive's audio playing. On hide with the keep-alive
  off the front and the loopback server close (TN2277: a suspended app's
  sockets may be reclaimed), and reopen on show.
- **The keep-alive covers streams** (decision 1): `keepAliveWanted` is now
  `enabled && ((running && downloading) || streaming)`, streaming in any
  engine phase, «Ferma» included; the Dart server says it streams while a
  stream is open and for 60 s after the last one (`lanStreamingHeld`), so a
  seek's reconnection does not let the app be suspended.
- **«Ferma» turns sharing off**, as on Android (`stopEngine` through the
  host): the person turns it on again in Settings, and it serves with the
  engine off the networks.
- **The upload is lowered through the app's own `amule_api`**
  (`EngineBandwidth`: the limits read, the upload written with the
  download as it was read), not a third amuleapi client: on iOS Dart always
  runs when the server does. One retry of a failed restore after 60 s, as
  on Android; the login limiter is the interceptor's business.
- **The announce** is a raw `Socket` with HTTP/1.1 written by hand, 10 s,
  accepted only on `204`: no `HttpClient`, so the guard that allows it in
  two files stays as it is (section 9 left the choice to this phase).
- **The network id**, iOS's recipe (`amule-lan-net-ios-v1`: prefix, gateway,
  no DHCP, the resolver's IPv4 servers sorted, no domains — iOS's search
  domains are global and may be a VPN's), computed in Dart and held by
  `network/ios_id_vectors.json`, written by `gen_protocol_fixtures.py`; a
  file of its own, so the Kotlin suite's `id_vectors.json` is untouched.
- **The name in the announce** is `UIDevice.current.name`, which since iOS
  16 is the model («iPhone») without an entitlement, sanitized, `iPhone`
  if empty.
- **`Info.plist`**: `CFBundleURLTypes` with the pairing scheme alone and
  `NSBonjourServices` with `_amule-lan._tcp` alone (both now required by
  the guards), and the local-network sentence mentions home sharing.
- **No notification** (decision 7): the playbacks and «Interrompi» are the
  home's banner; «Smetti di condividere» is the Settings switch.
- **The camera**: iOS lets no app open Camera, so `openCamera` answers
  `noApp`, and the text under «Apri la fotocamera» now says «Da qui non
  riesco ad aprire la fotocamera: aprila tu e inquadra il codice» — true on
  iOS and on an Android phone without a camera app. Hiding the button by a
  capability was left out: one more field in `LanSharing` for a text that
  already tells the person what to do.

Verified:

- `AMULE_ENGINE_HOST_TESTS=1 swift test`: 67 tests (the certificate, the
  Wi-Fi address, the gateway per interface, the keep-alive with streams); a
  certificate signed over the wrong bytes reddens them.
- `dart test` in `amule_lan`: 392 tests, 158 of them the server's (the
  fixtures, the relay end to end over a real loopback socket, the service
  with a fake front); a per-client stream limit and the new-identity
  deletion broken on purpose reddened them.
- The plugin's suite (the front over the channel, a host attached in the
  native side's place, «Ferma» through it), the app's (the mapping, the
  guards: the Swift listener — broken once with a TLS 1.2 maximum — the
  URL scheme, Bonjour, the server layer, `lanServer`), `apps/shared`, the
  Kotlin suite, `dart analyze`, `tool/format.sh --check`, `actionlint`.
- **iPhone 17** (`docs/vendor/ios.md`, *Phase 6*): TLS 1.3 only, the
  fingerprint equal to the one stored, the Bonjour record with `v=1`, the
  network id the Mac computed matching the phone's, and §8's order through
  the relay (`401`, `404`, `404 unsupported_version`, `403
  pairing_closed`, `405`). Sharing was turned off again afterwards, and the
  seeded network removed, so the checklist starts from scratch.

**PENDING, for the owner — pairing and playback.** With this branch's app
installed (Xcode, or the hand-signed build) and the Mac's app (main is
enough: the client did not change), both on the home Wi-Fi:

1. iPhone: Mulo. › Impostazioni › Condividi in casa: turn the switch on.
   It says it is paused because no device is paired on this network.
2. Mac: Mulo. › «Sul telefono» › pair a phone: the QR appears.
3. iPhone: open **Camera** (or the Control Center's code scanner), frame
   the QR, tap the link it offers. Mulo. opens on «Abbina un dispositivo»,
   with the Mac's name, its address and «Questa rete è nuova…». Note
   whether iOS asked to allow the local network (answer «Consenti»).
4. Tap «Abbina». Pass: the iPhone says paired, the Mac lists the iPhone
   (as «iPhone»), and Settings now says sharing is on.
5. Mac: open the iPhone, pick a finished video, play it; seek a few times,
   quickly. Pass: it plays, and the iPhone's home shows «In riproduzione
   su …» with «Interrompi».
6. iPhone: tap «Interrompi». Pass: the Mac's player stops and says the
   phone stopped it; «Riprendi» on the Mac plays again.
7. iPhone: Settings › Motore: turn on «Continua a scaricare a schermo
   spento»; play on the Mac, lock the iPhone for 5 minutes. Pass: the film
   keeps playing. Then turn the switch off, play, lock: the film stops
   (the iPhone stops serving when Mulo. leaves the screen), and the Mac
   can play it again once Mulo. is open on the iPhone.
8. iPhone: «Ferma». Pass: Condividi in casa turns off.
9. Optionally the same pairing from the TV, when it is free.

Write what was seen into `docs/vendor/ios.md`, *Phase 6*, and the upload
row of Settings while a film plays («ridotto durante la riproduzione»).

## 20. Phase 7: distribution (2026-12-06)

Done in the repository, **not run on GitHub yet** (the repository has no
remote). What it is, and the decisions taken with the owner away:

- **The `ios` job of `release.yml`**, on an `app-v<version>` tag, beside
  the others: `macos-26`, 60 minutes, Xcode 27.2 selected and required as
  in `engine-ios.yml` (the Xcode the frameworks were built and tried with;
  26.6 since 2026-12-18, section 14),
  `flutter build ios --release --no-codesign`, then `Payload/Mulo.app`
  zipped into **`Mulo-<version>-ios-unsigned.ipa`** — the name the task
  asked for, not section 7's `-ios.ipa`: "unsigned" in the file name says
  at a glance that it does not install by itself. It needs the `version`
  job, which compares the tag with both pubspecs, and the IPA's own
  `CFBundleShortVersionString` is compared with the tag again. The draft
  release now waits for it and carries seven files.
- **The engine: the published release, never built in the job.** Section 7
  and section 13 (decision 3) say the XCFrameworks are published by a
  release of this repository *with their source*; an IPA linking
  frameworks the job built itself would ship binaries no published source
  archive is guaranteed to match. So the job builds without
  `AMULE_ENGINE_IOS_LOCAL`, and SwiftPM downloads the two zips by the URL
  and checksum in `Package.swift`. Before the build a step composes the
  same URLs from `amule_release.properties` and asks for the first byte of
  each: a missing or still-draft `amule-ios-3.2.0-1` answers 404, and the
  job stops with «the iOS engine's release amule-ios-3.2.0-1 is missing or
  not published … publish it with engine-ios.yml first», instead of a
  SwiftPM error deep in Xcode's log. (CI's `ios-build` builds the engine
  itself, section 16; that is a test build and ships nothing.)
- **The licences** are the app's Flutter assets, as in both APKs
  (`Frameworks/App.framework/flutter_assets/packages/mulo_shared/assets/licenses/`):
  nothing to add to the bundle. The job checks, in the IPA's listing, the
  two engine frameworks and every file of `apps/shared/assets/licenses/`
  but its `README.md` (not declared, as for the APKs). No `LICENSE`/`NOTICE`
  beside `Payload/`: an IPA is an app, not a folder a person opens, and the
  GPL's text is already `texts/GPL-3.0.txt` inside it.
- **The SideStore source is kept** (decision 8), generated in the job:
  `sidestore-source.json`, attached to every release, so
  `https://github.com/fedehsq/mulo/releases/latest/download/sidestore-source.json`
  is the latest *published* release's, with no commit. AltStore's source
  format; per version the tag's version, the pubspec's `+build`, the date,
  the IPA's URL under the tag, its size and its **SHA-256** (SideStore reads
  `sha256` from a version, its `AppVersion.swift`; AltStore's
  documentation does not list it), `minOSVersion` 26.0. `appPermissions` declares no
  entitlement (the IPA is unsigned and its project asks for none) and
  `NSLocalNetworkUsageDescription` with the IPA's own English text, read
  from the built `en.lproj/InfoPlist.strings`: AltStore's format asks a
  source to declare the app's permissions, and they are compared with the
  app's (not tried yet, item 3 below). The icon is the 1024 px
  app icon at the tag's raw URL. The build number and the minimum iOS are
  read from the built `Info.plist` (`CFBundleVersion`, `MinimumOSVersion`),
  not written in the workflow. One app, one version: SideStore compares the
  version and offers the update.
- **`latest` stays the app's.** `releases/latest/download/…` follows
  whichever release GitHub marks latest, and an engine release published
  after an app release would take it, and the source URL with it. So
  `engine-ios.yml` creates its draft with `--latest=false`; whoever
  publishes an engine draft leaves «Set as the latest release» unticked.
- **The player's libraries on iOS**: `packages/amule_player/NOTICE` (and its
  copy in the licence folder) gained an iOS column, read from the built
  IPA's frameworks — the macOS set, from the same libmpv-darwin-build
  v0.6.0, its iOS archive; zlib is the system's — and `SOURCE.txt` names
  the IPA, that release, and how an LGPL framework is replaced (before the
  IPA is signed).
- **The README** has an iPhone entry in *Install*: SideStore (or AltStore
  Classic), the source URL, or Xcode; 7 days with a free Apple ID and the
  refresh, the three-app limit, «Elimina app» in VPN & Device Management
  deleting the data, the Local Network prompt, the screen-off switch and its
  battery, the copies in Files, no notification yet.
- **Guards** (`architecture_test.dart`): the `ios` job needs `version` and
  takes `VERSION` from it, the version job reads `apps/mulo/pubspec.yaml`,
  the release job needs `ios`; the Xcode line equal to `engine-ios.yml`'s;
  the release check before the build command; neither
  `AMULE_ENGINE_IOS_LOCAL` nor `engine_ios.sh` anywhere in `release.yml`;
  the IPA's checks (version, zip of `Payload`, the frameworks, the licence
  loop); the source written; and `release.yml` added to the readers of the
  properties that may carry no hash of their own. Timeouts and action pins
  are the existing workflow guards, which read every job. Broken once on
  purpose (the licence check emptied): red.

Verified:

- `actionlint`; `fvm dart analyze`; `fvm flutter test --exclude-tags
  golden` in `apps/mulo`.
- **The job's steps, run locally** (extracted from the parsed workflow, with
  `VERSION=1.0.0` and a tag `app-v1.0.0`), after `flutter build ios
  --release --no-codesign` with `AMULE_ENGINE_IOS_LOCAL=1` and without the
  local `Signing.local.xcconfig` (so the bundle id is the committed one,
  `com.fedeveloper.mule4dummies`, as on the runner): `Mulo.app` 56.5 MB
  (54 MB on disk), the IPA **20.9 MB** (20,929,552 bytes), with
  `AmuleDaemon` and `AmuleApi` and all the licence files; the source JSON as
  above; the release check stopping with its message (the release does not
  exist). A licence file added to the folder and not to the app made the
  pack step fail, naming it.
- **The IPA's contents run on the iPhone 17**: unzipped, its bundle id
  rewritten to the phase-0 id and signed with the owner's free-team identity
  and that id's profile — what SideStore does with the person's — installed
  over the previous build (container kept) and launched: amuled «Connected
  to Kad (firewalled)», eD2k «with LowID». It stays installed, as the
  current build.

**Open before the first real tag**:

1. Create the public repository and publish the engine: `engine-ios.yml` on
   the tag `amule-ios-3.2.0-1`, check that the runner's Xcode rebuilds
   the pinned hashes (26.6 since 2026-12-18: the runner has no 27.2, and
   the hashes were re-pinned from its build), publish the draft. Until then the `ios` job fails by design.
2. That `macos-26` carries `/Applications/Xcode_27.2.app` (unverified, like
   `engine-ios.yml`'s), and the job's duration there. **2026-12-18**: it
   does not (Xcode 26.0 to 26.6 only); both workflows pin 26.6, and the
   hashes are re-pinned from `engine-ios.yml`'s build (section 14).
3. Install a real release's IPA through SideStore with a free Apple ID
   that is not the owner's development one: whether SideStore rewrites the
   bundle id, whether it accepts the source (`appPermissions`, `sha256`),
   and that a refresh after 7 days keeps the data.
4. The icon URL resolves only once the tag is pushed to the public
   repository; a source whose icon is missing still loads.

## Sources

Inline above. The main ones:

- [Supported capabilities (iOS)](https://developer.apple.com/help/account/reference/supported-capabilities-ios)
- [TN3179 Local network privacy](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)
- [TN2277 Networking and multitasking](https://developer.apple.com/library/archive/technotes/tn2277/_index.html)
- [BGProcessingTask](https://developer.apple.com/documentation/backgroundtasks/bgprocessingtask)
- [BGContinuedProcessingTask](https://developer.apple.com/documentation/backgroundtasks/bgcontinuedprocessingtask)
- [Performing long-running tasks](https://developer.apple.com/documentation/backgroundtasks/performing-long-running-tasks-on-ios-and-ipados)
- [EXC_RESOURCE](https://developer.apple.com/documentation/xcode/exc_resource)
- [Energy Efficiency Guide, background CPU monitor](https://developer.apple.com/library/archive/documentation/Performance/Conceptual/EnergyGuide-iOS/WorkLessInTheBackground.html)
- [Watchdog terminations](https://developer.apple.com/documentation/xcode/addressing-watchdog-terminations)
- [Apple IPv6-only networks](https://developer.apple.com/support/ipv6)
- [wxWidgets iOS install notes](https://github.com/wxWidgets/wxWidgets/blob/master/docs/ios/install.md)
- [aMule source](https://github.com/amule-org/amule)
- [SideStore prerequisites](https://docs.sidestore.io/docs/installation/prerequisites)
- `docs/plans/home_streaming_protocol.md` (§2 transport and key, §4.2 network
  id, §5 lifecycle, §12 fixtures)

## Review (2026-12-06)

An independent review of the first draft, the same day, reading CLAUDE.md,
the protocol, the repository and the spike's artefacts (still in the
scratchpad). What changed, and why:

- **Owner's decisions folded in** (section 13): iOS 26, the audio
  keep-alive with proposed wording, «Ferma», no paid account (removed from
  the verdict, the distribution section, the risks and the questions; the
  multicast entitlement and Live Activities are no longer offered as paths).
- **Engine: 3.2.0, not master.** The draft left it open and leaned on
  master. Reading the tag showed the port is *smaller* on 3.2.0 (two of the
  spike's fixes and `net/route.h` are master-only), and one version keeps the
  guarded single source intact. The draft's claim that master's `amuled`
  does the PCP gateway lookup is true of master only, so on 3.2.0 the Swift
  side ports `AmulePortMapper`'s NAT-PMP/PCP and looks up the gateway itself.
- **Home sharing server added** (section 6, phase 6), as the owner expects.
  The draft deferred it and offered the iPhone as a client. I recommend a
  Swift TLS front with a Dart server, because on iOS Dart always runs when
  the server can, which removes the reason the server is Kotlin on Android,
  and lets the existing fixtures and `dart test` cover it with no new
  reader. This is a design choice the original author did not consider; a
  pure Swift port remains the fallback.
- **The engine artefact through SwiftPM, not CocoaPods.** The draft's
  `prepare_command` does not run for a pod taken by path, as the workspace
  takes it. A SwiftPM binary target downloads and SHA-checks the zip, which
  is exactly the plugin's rule, and a pure-Swift target lets the native
  decisions be tested with `swift test` on the host, as the Kotlin ones are
  with JUnit.
- **Phase 0 made a real go/no-go**, with four pass/fail criteria (device
  run, a completed download, an hour of locked keep-alive with progress, a
  `SIGKILL` survived) instead of a list of measurements; 3.2.0, the TLS
  identity and the pairing link moved into it.
- **New compromise and risk: every exit is a hard kill** (C10, patch 6). The
  draft treated a clean stop as an open item; on iOS the normal end of the
  process is `SIGKILL`.
- **Backups**: the simplest consistent rule is one attribute on the engine's
  folder, `Documents/` left alone — not excluding the copies too.
- **Distribution made concrete** (unsigned IPA job, SideStore source as a
  release asset at a stable `latest/download` URL), and the 7-day check done
  at once by installing over, not gating phase 0.
- **GPL**: the XCFramework is our binary, so its source archive ships next to
  it; the draft only pointed at this repository.
- **Guards**: the draft's list missed the pairing URL scheme (the iPhone,
  as server, receives the QR link), the deployment-target and entitlement
  guards, `NSBonjourServices`, the identity guard's new `ios/` folder, no
  binaries in the plugin, `Package.swift`'s checksum against the properties
  file, and the CI and release jobs. The media_kit carrier guard needs no
  change: it already picks up `ios` from the runner folder.
- **The spike's claims hold up** on its artefacts (one exported symbol per
  dylib, load-time linking with no `dlopen`, no duplicate Objective-C class,
  config in the container). Slightly overstated: "they link only iOS
  frameworks" — IOKit is still linked through wxBase, to confirm on the
  device; and the clone was shallow (56 commits visible, not 572), which
  limits what can be read about master's history from it.
- **Estimates raised** from 6–9 to 11–15 weeks: the server (3–4 weeks), CI,
  and a native side and patch set that the draft's 1–2 weeks each
  underestimated.

Disagreements with the original author: the server's language (Dart behind a
Swift TLS front rather than "a Swift port is its own project"), CocoaPods for
the engine, and master as the engine's base. Where the draft said the iPhone
could be a client, the owner's decision makes it a server instead.
