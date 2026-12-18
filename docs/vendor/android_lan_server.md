# Android: the home sharing server on a real phone

The phone's side of «Condividi in casa» is Kotlin in the engine plugin
(`AmuleLan*.kt`): a TLS server on an `AndroidKeyStore` key, an NSD
registration, the pairing link from the system camera, and the upload lowered
while a stream runs. The protocol (`docs/plans/home_streaming_protocol.md`)
was written before any of it ran on a phone, and its §15 listed what had to
be tried. What was tried on 2026-11-16, and what was seen.

The devices:

- **Samsung Galaxy A15** (SM-A155F, MediaTek Helio G99 / MT6789), Android 14,
  API 34.
- **Google Pixel 10 Pro**, Android 17, API 37.
- The app at target SDK 36 (Flutter's default). The client was a MacBook
  running the app's debug build, ad-hoc signed.

Nothing here is a measurement of performance; where a value was not
measured, it says so.

## TLS 1.3 with a key that never leaves the keystore

What the docs leave open: whether Conscrypt's `SSLServerSocket` can serve
with an EC key that lives in `AndroidKeyStore`, and whether the system
`KeyManagerFactory`, initialised over the keystore with `init(keyStore,
null)`, offers that key — or whether a hand-written key manager is needed.
`AmuleLanServer.keyManagers` tries the factory first and falls back to
`SingleKeyManager` (one alias, a chain of the leaf alone), logging
«La KeyManagerFactory non offre la chiave del keystore…» or
«KeyManagerFactory non utilizzabile…» when it does.

What we saw, with sharing on and the phone on the Mac's Wi-Fi:

```sh
openssl s_client -connect <phone ip>:4714 -tls1_3 </dev/null
openssl s_client -connect <phone ip>:4714 -tls1_2 </dev/null
adb logcat | grep -i KeyManagerFactory
```

- `-tls1_3` negotiated `TLSv1.3` on both phones: cipher
  `TLS_AES_256_GCM_SHA384` (A15), key exchange X25519 (Pixel). The peer
  certificate's subject is `CN=amule-lan` (`setCertificateSubject`), and the
  chain is exactly one certificate, self-signed.
- `-tls1_2` was refused with alert 70, «protocol version». So setting
  `enabledProtocols = arrayOf("TLSv1.3")` on the socket does what the comment
  next to it says `SSLContext.getInstance("TLSv1.3")` alone would not.
- On the A15 logcat had neither fallback line: the system factory over the
  keystore offered the key, and `SingleKeyManager` was not used. On the
  Pixel that line was **not checked**; the handshake worked, which either
  path would explain.

What the code does because of it: nothing changes. The fallback stays — it
costs nothing, and one phone of one vendor is not every Conscrypt.

## NSD registration

`AmuleLanSharing` registers `_amule-lan._tcp` with `NsdManager`, a random
8-hex instance name (`lanHex(randomBytes(4))`), the port, a single TXT
attribute `v`, and — from API 33 — the Wi-Fi `Network` it serves on
(`setNetwork`, behind `Build.VERSION_CODES.TIRAMISU`).

```sh
dns-sd -B _amule-lan._tcp local.
dns-sd -L <instance> _amule-lan._tcp local.
```

- `-B` on the Mac listed one instance with a random name (`da59b05e`).
- `-L` resolved it to `<device>.local.:4714`, TXT `v=1` and nothing else.
- `NsdServiceInfo.setNetwork` is API 33 according to the SDK's
  `api-versions.xml`, which is what the `TIRAMISU` check encodes; the A15
  (API 34) takes that branch. Below 33 the call is skipped, and was not tried
  on a device.

Not verified: the client finding a phone **from inside the app** with
`multicast_dns` after the phone's address changed. Only `dns-sd` was used.

## The pairing link from the system camera

The desktop's QR holds `<Env.pairingScheme>://lan/pair?…` (`mulo://` here),
and the app's manifest has one `VIEW` filter for that scheme, host `lan`,
path `/pair`. The open questions were whether the stock camera offers to
open a custom scheme at all, and how Flutter hands the link to go_router.

- An earlier test with the Samsung's stock camera: a `market://` QR offered
  Play Store or Galaxy Store; a scheme no app registers gave «no app can open
  this». So the camera does dispatch custom schemes, and only to a
  registered filter.
- With the app installed, the camera scanned the pairing QR and opened the
  app on the confirmation screen: Flutter delivered the link as location
  `/pair?…`, whose redirect handed the offer to `PairingOfferService` and
  went to `/pair/confirm`, as `router.dart` expects.

Only the Samsung's camera was tried.

## Known networks

The A15 moved from one Wi-Fi to another — a metered hotspot, then the home
Wi-Fi. On the new network sharing paused with reason `unknownNetwork` until
a pairing completed there: the network id
(`AmuleLanDecisions.kt`) told the two apart, as designed.

## Android 17, target 36: no local-network permission yet

From target SDK 37 Android enforces its local-network protection, and the
listener, the NSD registration and the pairing announce will need
`ACCESS_LOCAL_NETWORK` (protocol §4.3). On the Pixel (Android 17) with the
app at target 36, pairing and TLS worked with no such permission declared
or granted: below target 37 it is not enforced, as the spec expected.
Raising the target remains that change too.

## Streaming, and the upload lowered while it runs

- Audio (an MP3) and video (Big Buck Bunny) played smoothly on the Mac
  through the client's loopback proxy (`LanStreamProxy`), seeks included
  (exercised on the audio). An MP3 of a few MB is fetched whole in seconds,
  and then plays from mpv's buffer.
- Rapid seeks on a long video were done, but the server's two-stream limit
  was not instrumented: whether it was hit, and how often, is not known.
- `AmuleLanUpload.kt` on the A15, watching
  `amule_engine_lan_upload.json` in the app's `noBackupFilesDir`: the record
  appeared when a stream started,
  `{"previousUp":0,"applied":{"down":0,"up":100}}` — the previous upload
  was unlimited — and was gone about 62 s later, after the MP3 had been
  fetched whole: the restore `UPLOAD_IDLE_RESTORE_MS` (60 s) after the last
  stream works.
- **Not measured**: whether 100 KiB/s (`streamUploadCapKibps`) is the right
  value — how much it helps the stream, and how much it costs the uploads.

## The first frame on the TV: where the 20 s go (2026-12-06)

«Mulo. TV» on the TCL (Realtek RTD288O, four Cortex-A55; path B's build,
tunneled Media3 behind `LanStreamProxy`) took 18–26 s from OK on a file to
the first frame, with mpv as well (`tv_video_plane.md`, §9 and §11). Two
opens of «Il trono di spade» S1-03 (MKV, 2.19 GB, about 5 Mbit/s) from the
A15, measured with no code changed: `ss -tn` and `/proc/net/dev` polled every
~0.15 s on both devices, `top -H` on the TV app, the screen captured every
4 s. Clocks against the Mac: TV +1.0 s, phone +0.05 s.

| TV time | What happened |
|---|---|
| +0 s | OK pressed |
| < 1 s | `reach` (`/info`), `/files` and the proxy's start, all within a second of the key press: discovery got no further than the last address |
| ~1 s | First content request: ~1 MB sent, then closed by the player (a probe) |
| ~1 s → ~24 s | **One** content connection, 9.6 MB at **~370–400 KiB/s**, spinner on screen |
| ~24 s | First frame (the controls hide 4 s later) |
| ~28 s on | Same connection, **1–2.5 MB/s**, controls hidden |

What the sockets said during the slow part, both opens alike:

- **The phone is not the limit.** Its send queue on that connection stayed
  at 2.2–3.2 MB: the bytes were written and waiting. A TLS 1.3 handshake
  from the Mac to the A15 took 0.11–0.34 s (`openssl s_client`, five runs).
  Two content requests in all, so neither the two-streams limit
  (`too_many_streams`) nor a seek to the MKV's cues played a part.
- **The TV's proxy is.** The TV's receive queue on the phone's connection
  sat full at ~500 KB the whole time, while the loopback connection from the
  proxy to the player stayed empty on both sides: the player waited for
  bytes, and the proxy did not read them off the socket.
- **The proxy shares the main thread.** Flutter 3.50 runs the UI isolate on
  Android's main thread (there is a `1.raster` thread, no `1.ui`), so
  `LanStreamProxy` — the TLS read, the HTTP parse, the relay — runs there
  too. While the spinner turns over the platform view (Hybrid Composition)
  the main thread is at 71–80% of a core and `HeapTaskDaemon` at 30–50%,
  with a `NativeAlloc concurrent copying GC` every ~200 ms. Playing with
  the controls hidden it is at 8–16%, with no GC, and the same proxy on the
  same connection moves 1–2.5 MB/s. Showing the controls again brings the
  main thread back to ~30% and the GCs back.

The cause, then: 9.6 MB the player buffers before its first frame, read by a
proxy starved to ~370 KiB/s because it runs on the thread that draws the
spinner. Not the phone, not TLS, not discovery, not the player's requests.
At the rate the same proxy reaches when the main thread is free, the same
9.6 MB take 4–5 s. The same mechanism explains the 15–30 s seen with mpv,
which reads through the same proxy.

The fix, made in `8cce3d6`: `LanStreamProxy` runs in an isolate of its own,
so its event loop is a Dart worker thread and not the main one. Its
`start`/`stop`/`stoppedByPhone` surface stayed as it was; what crosses into
the isolate is the phone's endpoint (pin, host, port, token) and the
factory's connection timeout, with the isolate building its own client
through `PinnedHttpClientFactory.create`.

**After the fix (2026-12-06)**, the same TV, phone and method (the profile
APK of `67e0fff`), two opens of S1-07 (MKV, 2.19 GB, the first file in the
list), from OK on the files screen. Tunneled video does not show in
`screencap`, so the first frame is read from the spinner going and the
position counter starting:

| | Before (S1-03, two opens) | After, open 1 | After, open 2 |
|---|---|---|---|
| OK → first frame | 18–26 s | ~17 s | ~8 s |
| Read rate while the spinner turns | ~370–400 KiB/s | ~1.2–1.4 MB/s | ~1.1–2.3 MB/s |
| First content request after OK | ~1 s | ~4.6 s | ~4.8 s |

- **The read rate tripled.** During the spinner the proxy now drains the
  phone's connection at 1.1–2.3 MB/s, against ~380 KiB/s before; playing,
  1.3–1.9 MB/s, as before. The proxy's isolate shows as a `DartWorker`
  thread at ~20% of a core; the main thread was still at ~55% with the
  spinner up (`top -H`, open 2, +9 s).
- **The receive queue still fills** (500 KB–1 MB on the phone's connection,
  the loopback to the player empty) for a few seconds at a time: the proxy is
  still the slower side at that moment, but at three times the rate.
- **Open 1 was measured with `screencap` every ~2 s** on the TV, which costs
  a core on this SoC; open 2 every ~4 s, as before. Open 1's ~17 s is
  likely pessimistic.
- **New, not yet explained:** the first content request now comes ~4.5 s
  after OK instead of ~1 s (the probes on the phone's port come at +2–3.5 s).
  Starting the isolate is the first suspect.
- **Open 2 rebuffered** after its first frame: from +12 s to +18 s the
  phone's connection carried nothing, with every queue on the TV empty (the
  phone was not sending), spinner back on screen and the position stuck at
  0:01, then reading resumed at 1.3–1.9 MB/s and playback with it (~+22 s).
  The phone side was not sampled this time, so where it stalled is open.

**Timed from inside, and the relay (2026-12-06, later).** The same TV, phone
and file (S1-07), with a scratch profile build that logged a timestamp at each
step of `PhonePlaybackController` and of the proxy's isolate, every content
request, the relay's chunks, and every change of the player's state; `ss`-like
queues from `/proc/net/tcp*` on both devices (the phone every ~0.3 s), `top -H`
on the TV every ~3 s, no `screencap`. Two opens with the relay of `8cce3d6`,
two with the relay changed (below); times from OK, TV clock corrected against
the Mac (±0.2 s).

| | Before, open 1 | Before, open 2 | After, open 1 | After, open 2 |
|---|---|---|---|---|
| OK → controller starts | 0.6 s | 0.6 s | — | 0.6 s |
| `reach` + `/files` | 0.25 s | 0.25 s | — | 0.25 s |
| Isolate spawned → listening | 6 ms | 24 ms | — | 7 ms |
| `player.open` → first request | 0.7 s | 0.8 s | — | 0.6 s |
| First request (probe, ~1–2 MB) | 1.5 s | 1.7 s | ~1.8 s | 1.5 s |
| Request from byte 8033 (after the probe and a read of the cues at the end) | 3.4 s | 3.7 s | ~4.0 s | 3.7 s |
| First frame (player no longer waiting) | — | 5.5 s | 6.0 s | 4.8 s |
| Rebuffer right after it | — | from 6.7 s | 7.3 → 15.2 s | 5.2 → 11.6 s, and short ones to ~14 s |
| Relay rate, spinner up | 1.2–1.3 MB/s | 1.2–1.3 MB/s | ~1.5 MB/s | ~1.4 MB/s |
| Relay rate, playing | — | — | ~2.2 MB/s | ~2.2 MB/s |

- **The first request does not come 4.5 s after OK.** In all four opens it
  came 1.5–1.8 s after OK, and the isolate was listening 6–24 ms after the
  spawn: pre-starting it would save nothing. What comes ~3.5–4 s after OK is
  Media3's *third* request: it reads ~1–2 MB from the start and closes, reads
  the 66 KB at the end of the MKV (its cues), and only then opens the
  connection it plays from, at byte 8033. The ~4.5 s above is that request.
- **The phone never stopped sending.** In every open its send queue on the
  content connection stayed at 2.5–4 MB, through the rebuffers too. During
  the spinner and the rebuffer the TV's receive queue sat full (~0.9–1 MB)
  and the loopback to the player empty: the proxy was the slow side. Once
  playing, the receive queue emptied and the rate rose to ~2.2 MB/s with the
  phone still queueing: the Wi-Fi's ceiling here.
- **The proxy is not CPU-bound but round-trip-bound, on a busy SoC.** Its
  `DartWorker` used 30–60% of a core while the queue was full; the whole TV
  was at ~87% of its four cores (the app ~290%, Media3's playback and loader
  threads, its JIT and GC on a fresh install, `surfaceflinger`). `dart:io`'s
  TLS decrypts in a pool thread, one buffer (under 8 KiB of plaintext) per
  round trip from the isolate (`_IOService.sslProcessFilter`), and the body
  arrived in chunks of ~2.8 KiB on average (8191 at most). Each chunk then
  cost the old relay a `pause`, a `flush` and a `resume`, i.e. more trips
  through the isolate's event loop.
- **The change:** the relay hands the body to the loopback socket with
  `addStream`, which pauses the phone's body only when the socket does not
  take more (the viewer's pace is kept; a test holds it). With the spinner
  up the rate went from 1.2–1.3 to ~1.4–1.5 MB/s, and playing it reaches the
  Wi-Fi's ~2.2 MB/s.
- **The rebuffer after the first frame remains.** Media3 starts after about a
  second of media, then waits 6–8 s while the proxy delivers ~1.5 MB/s and
  the player takes every byte at once. That is the round-trip cap above; what
  would remove it is TLS outside `dart:io` on the TV (a pinned Conscrypt
  client in Kotlin feeding Media3), or a larger start buffer in Media3 so it
  starts once instead of twice. Neither is done. Reusing one connection to
  the phone would save one TLS handshake per request (~0.1–0.4 s, three at
  the start), and needs a protocol change: content responses are
  `Connection: close` (§10).

**A larger start buffer in Media3 (2026-12-06, later).** The second remedy
above, chosen by the owner: `Media3PlayerHolder` builds its player with a
`DefaultLoadControl` whose start threshold for streaming
(`bufferForPlaybackMs`, a loopback `http://` URL being «streaming» to Media3)
is 3 s of media instead of 1 s; the rest stays Media3's (50 s min and max,
2 s after a rebuffer). The value is `PHONE_STREAM_BUFFER`, in
`Media3Decisions.kt`. The same TV, phone and file (S1-07), a profile build
with a scratch log of every state report (state, position, buffered
position), one open per value from OK on the files screen, the TV's clock;
the owner allowed about ten minutes of TV time, so two values and one open
each:

| `bufferForPlaybackMs` | OK → first `BUFFERING` | OK → `READY` (first frame) | Rebuffer in the next 15–18 s |
|---|---|---|---|
| 1 s (Media3's default, the runs above) | — | 4.8–6.0 s | 6–8 s, continuous from ~12–15 s |
| 5 s | 6.0 s (1.25 s buffered) | 15.7 s | none |
| 3 s | 5.8 s (1.4 s buffered) | 12.8 s | none |

- **With the spinner up the buffer grows slowly, playing it grows fast.**
  Between the first `BUFFERING` report and `READY` the buffered media grew by
  ~0.25–0.45 s per second (5 s: 1.25 → 5.4 s in 9.7 s; 3 s: 1.4 → 3.2 s in
  7.1 s); once playing, by 2.5–5 s per second (the buffered position reached
  ~60 s of media 18 s in). So a larger threshold costs more than its own
  duration in waiting, and why the spinner phase is so much slower is still
  open (the proxy's round trips on a busy SoC above are the suspect).
- **3 s does not rebuffer, but with little margin at first**: one second
  after `READY` the player was 3.0 s ahead (3.9 s buffered at 0.95 s), and
  then the margin grew every second. One open per value: a slower phone or
  Wi-Fi may still rebuffer at 3 s, which a second open would have tested.
- The first frame is later than with 1 s (12.8 s against 4.8–6.0 s), but
  playback is continuous from about the moment it was before (~12–15 s).
