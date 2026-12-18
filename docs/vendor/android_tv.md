# Android TV: «Mulo. TV» on a TCL Google TV

«Mulo. TV» (`apps/tv`) is built for Fire TV and Android TV. What was tried on
a TCL television with Google TV on 2026-12-06, over `adb` only, and what was
seen. The Fire TV results are in [fire_tv.md](fire_tv.md); the plan is
`docs/plans/tv_app.md`; how the app is built is in `CLAUDE.md`, *The TV app*.

Everything below was checked from the Mac with `adb` (`input keyevent`,
`screencap`, `dumpsys`, `logcat`). Pairing and playback need the person and
the phone, and are the checklist at the end.

## The device

- **TCL «Smart TV»**, product `G03_4K_GB_NF`, device `BeyondTV4`, build
  `RP1A.200622.001` (`AR10`).
- **Google TV** (launcher `com.google.android.apps.tv.launcherx`),
  **Android 11, API 30**. Features `leanback` and `leanback_only`.
- SoC **Realtek `rtd288o`**: four Cortex-A55 (`CPU part 0xd05`) running a
  **32-bit userspace** — the ABIs are `armeabi-v7a,armeabi` only, as on the
  Fire TV Stick 4K. An arm64-only APK would not install.
- GPU **Mali-G31**, OpenGL ES 3.2, Vulkan 1.1.
- 2 GB of RAM (about 450 MB available with the launcher up), Java heap
  growth limit 192 MB, not `low_ram`.
- Panel 1920×1080 at density 320 (xhdpi), so 960×540 dp. On Wi-Fi (`wlan0`).

## Install and start

- The universal APK (`armeabi-v7a` and `arm64-v8a`) installs with
  `adb install -r` and runs as `armeabi-v7a` (`primaryCpuAbi`). Built with
  `fvm flutter build apk --profile` (74 MB), not debug.
- `dumpsys package` lists the activity under both `LAUNCHER` and
  `LEANBACK_LAUNCHER`.
- Rendering: **Impeller on Vulkan** (`Using the Impeller rendering backend
  (Vulkan)`). No fallback to GLES was needed, and nothing was drawn wrong.
- Start time, from `am start -W` (profile build): **cold 2.4–3.3 s**
  (first start after install 3.3 s; then 2.8, 2.5, 2.4 s; from the launcher
  2.5 s), **warm 127 ms**, **hot 223 ms**.
- No crash, nothing in the crash buffer.

What the log shows at start, none of it ours to fix:

- `Intent verification failed … This intent will be IGNORED in release
  builds`, at every start — from `am start` and from the launcher alike.
  This is Flutter 3.50's stricter entry-point check: in a release build it
  ignores only the `route`, `dart_entrypoint` and cached-engine extras of an
  intent that was not sent by the app, never the launch itself, and the
  launcher's `MAIN` intent carries none of them. Harmless here.
- `KeyStore exception … (code 7)` twice, from `flutter_secure_storage`
  looking for its RSA key on the first start: key not found, then created.
- TCL's own system warnings (`TclActivityManagerService`, `nvr.ui_probe`),
  an SELinux denial reading `max_map_count`, and a lookup of
  `ro.vendor.mediatek.platform` denied.

## The launcher

Google TV on this TCL draws **«Le tue app» as a row of circles**, made from
the app's **launcher icon**, not the banner: «Mulo. TV» appears there at the
end of the row, labelled «Mulo. TV», the mark on the dark tile, cropped to a
circle, readable and not cut. The 320×180 `tv_banner.png` is in the APK
(`aapt dump badging`: `banner='res/drawable-xhdpi-v4/tv_banner.png'`) but
this launcher did not show it anywhere it was looked for. Neither this
device nor the Fire TV stick has shown the banner so far.

## The screens and the remote

- The home screen: «Mulo. TV», the line about what the app does, and the
  pairing card alone (no phone paired), with **autofocus** and the
  `accentBright` ring. The 5% overscan margin is there (96 px at 1920).
  Down and up keep the focus on the card.
- OK (`KEYCODE_DPAD_CENTER`) opens the pairing screen: the QR at the left,
  the instructions, «Il codice scade fra 1:56» counting down, and
  «Annulla» focused with its ring. «Annulla» and back both return to the
  home screen with the card focused.
- While the QR is shown, the pairing listener listens on the TV's Wi-Fi
  address only (`192.168.0.41:<random port>` in `/proc/net/tcp`), never the
  wildcard; it is gone once the screen closes.
- Back on the home screen leaves to the launcher.
- **Home on the pairing screen, then the app reopened** from the launcher
  after about two minutes: the screen was still there, the code expired
  («Il codice è scaduto senza che il telefono rispondesse…») with «Mostra
  un nuovo codice» focused. The listener stayed open while the app was in
  the background, up to the code's 120 s, as the session's own timer
  allows. Home on the home screen and reopened: same screen, card focused.
- The QR's content was not decoded (no decoder on the Mac); the phone's
  camera is the real test, below.

## Multicast

`MainActivity` takes the lock in `onStart` and leaves it in `onStop`, as
designed: `WifiService: acquireMulticastLock uid=…` at each start,
`releaseMulticastLock` when Home was pressed, and `dumpsys wifi` lists
`Multicaster{mulo_tv_mdns …}` under «Multicast Locks held» only while the
app is in front. Whether mDNS actually finds a phone through it is not tried.

## Idle cost

On the home screen, idle: **0% CPU** over three `top` samples three seconds
apart; **115 MB PSS** (Native heap 19 MB, Java heap 7 MB, code 57 MB), RSS
about 185 MB.

## Hardware decoders

From `/vendor/etc/media_codecs.xml`, which includes
`media_codecs_realtek_video.xml` (and the Dolby Vision file). `dumpsys
media.codec` does not exist on this build. One decoder,
`OMX.realtek.video.decoder`, up to 2 instances:

| Format | MIME | Max size | Notes |
|---|---|---|---|
| H.264 / AVC | `video/avc` | 4096×2176 | adaptive, tunneled |
| HEVC | `video/hevc` | 4096×2176 | up to 80 Mbit/s |
| VP9 | `video/x-vnd.on2.vp9` | 4096×2176 | up to 80 Mbit/s |
| AV1 | `video/av01` | 4096×2176 | up to 80 Mbit/s |
| MPEG-4 Part 2 | `video/mp4v-es` | 1920×1088 | not used by mpv: see below |
| MPEG-2 | `video/mpeg2` | 1920×1088 | |
| H.263 | `video/3gpp` | 1920×1088 | |
| Dolby Vision | `video/dolby-vision` | 4096×2176 | four profiles, Realtek's own decoders |

VP8 is commented out of the file. `media_codecs_realtek_video_ext.xml` (an
HEVC decoder up to 8192×4352) is on disk but not included. Secure variants
exist for the DRM path, which the app does not use.

The MPEG-4 Part 2 decoder is there, but mpv's own default `hwdec-codecs`,
which the player uses on every platform since the Fire TV's XviD stutter
(`CLAUDE.md`, *The preview*; [media_kit.md](media_kit.md)), leaves `mpeg4`
out, so an XviD AVI is decoded in software here too. Whether four A55 cores
at 32-bit keep up is the checklist's XviD item.

## Playback juddered: the decoder's copy

On 2026-12-06 every H.264 file played from the phone juddered for the whole
playback, with no pause: Big Buck Bunny (1080p30) and a Game of Thrones
episode (720p, 23.976 fps). Measured with the player's example app on a
local URL, the network ruled out: media_kit's `hwdec=auto-safe` picked
`mediacodec-copy`, the Realtek codec service spent 85% of a core copying
each frame back to memory, and mpv dropped about 7 frames a second of BBB's
30 and 16 of GoT's 24. With `hwdec=mediacodec` (zero copy into the GPU)
both play with no dropped frame and `media.codec` at 11%; an XviD AVI still
goes to software. The player now sets `hwdec=mediacodec,auto`; the
measurements are in [media_kit.md](media_kit.md), *Hardware decoding on a
TCL Google TV*.

## 24p still judders a little: a known limit

With the fix, Big Buck Bunny (30 fps) is smooth, but the Game of Thrones
episode (23.976 fps) still judders slightly (2026-12-06). The panel offers
only 60 Hz (`dumpsys display`), and no frame is dropped; the frames reach
the screen at an irregular 2/3-vsync cadence (a clean 3:2 pulldown only
58–64% of the time), because mpv's frames go through a Flutter texture.
`video-sync=display-resample` (with or without interpolation) made it
worse, and `vo=mediacodec_embed` changed nothing. The TV's own player
uses the hardware video plane (a `SIDEBAND` layer), which a Flutter texture
cannot reach. Measurements in [media_kit.md](media_kit.md), *24p on the
TCL's 60 Hz panel*. No setting was changed.

*Corrected on 2026-12-06, later the same day*: the TV composes at **50 Hz**
(SurfaceFlinger's `VSYNC period` 20 ms), not at the 60 Hz `dumpsys display`
reports, and goes to 60 Hz only when a `SurfaceView` layer votes a frame
rate (`Surface.setFrameRate`). The «58–64%» above divided 20 ms intervals by
16.7 ms and does not measure the judder, which is real; at 50 Hz a 3:2
pulldown cannot happen at all. A `SurfaceView` with the vote gives a
3:2 at 60 Hz: [the plan](../plans/tv_video_plane.md).

*Corrected again on 2026-12-06, in the afternoon*: the vote no longer moved
this TV to 60 Hz — not «Mulo. TV»'s, and not the morning's prototype,
reinstalled unchanged. The gain measured with the SurfaceView is the 50 Hz
one (below); what moved the composer to 60 Hz in the morning is not known.

## The video on a SurfaceView (2026-12-06, afternoon)

«Mulo. TV» now draws mpv on an Android `SurfaceView` (the player's
`surface` output, [the plan](../plans/tv_video_plane.md), section 9). Tried
on this TCL, profile builds, playing «Il trono di spade» S1 from the paired
Galaxy A15 over the LAN (the real path), CheckJNI on (`setprop
debug.checkjni 1`, reset afterwards):

- **Cadence**, three `--latency` samples of 127 frames on the video's layer,
  intervals in vsyncs (1 / 2 / 3), the TV at **50 Hz** both times:
  the texture (the app before the change) 29–31 / 75 / 19–21, 6–7
  irregular intervals a second; the SurfaceView 1–4 / 107–114 / 11–15,
  0.2–0.8 a second (the 50 Hz ideal is 0 / 115 / 11). App CPU 125–165% of
  a core before, 65–128% after (the LAN proxy's TLS included).
- **The vote no longer moves this TV to 60 Hz.** `23.98fps
  ExactOrMultiple` is on the SurfaceView's layer, but `refresh-rate` stays
  50 — and the morning's prototype, reinstalled, stayed at 50 too. Whatever
  moved the composer to 60 Hz in the morning is not the vote alone (the
  Scheduler reports «Use content detection: off»). Not found.
- **The position published at every frame undid most of it**: the player's
  widgets rebuilt 24 times a second, Flutter's own layer changed at the
  video's rate over the SurfaceView, and the cadence fell back to 10–19
  single-vsync frames per 127, the app at up to 175%. Published once a
  second, Flutter's layer is idle while the controls are hidden.
- **Teardown**: Home → back → «Riprendi», 20 times; Back to the list and OK
  on the file, 20 times. One process throughout, the crash buffer empty,
  and the plugin's log («N references held») back to 0 after every
  teardown and never above 1.
- **`reloadAt`**: 100 right-arrow presses, 1.5 s apart: playback went on
  (0:01 → 7:18), same process, no new vote.
- **Another file at another rate** (Big Buck Bunny, 30 fps): a new surface,
  voted `30.00fps`.
- **Screen off** (`input keyevent SLEEP`): the player was released (0
  references held), and the TV went to standby with its network — `adb`,
  ping and Wake-on-LAN no longer reached it, so this was tried once, not
  20 times.
- **D-pad**: focus never went to the platform view; the controls come back
  with a key, the arrows move the bar, «Riprendi» has the focus after Home.

## Not tried yet — for the person

Results go here, with the date.

- [ ] Pairing: scan the QR with the phone's camera, «Abbina»; the phone
      appears on the home screen. — *result:* …
- [ ] A 1080p H.264 file plays smoothly, A/V in sync. — *result:* before
      the `hwdec` fix it juddered (above); with it, to be watched.
- [ ] A 1080p HEVC file, and a 4K HEVC file (the panel is 1080p:
      downscaled). — *result:* …
- [ ] An XviD AVI (software decoding, see above): smooth at 25 fps? —
      *result:* …
- [ ] Seek with the arrows: a tap is 10 s; a held arrow accelerates
      (30 s, 1 min, 2 min) and is one jump when released. — *result:* …
- [ ] Play/pause from OK and from the remote's media play/pause key, if
      the TCL remote has one. — *result:* …
- [ ] Home during playback, then reopen: the player says it stopped and
      offers «Riprendi», which restarts from the beginning. — *result:* …
- [ ] Back from the player to the file list, and from the list to the
      home screen. — *result:* …
- [ ] The controls hide after 4 s of playback and come back with a key. —
      *result:* …
