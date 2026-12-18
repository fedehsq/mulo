# TV video plane — design plan

Status: **prototype measured on 2026-12-06** on the TCL Google TV of
[android_tv.md](../vendor/android_tv.md). **Reviewed the same day**
(section 8): the open questions are decided, for the owner to confirm.
**Phases 1–4 built and tried the same afternoon** (section 9): «Mulo. TV»
draws on a SurfaceView. **Path B (section 11) built the same evening**
(section 12): Media3 first, mpv for the files it refuses. Phases 5 and 6 are the owner's: checklists in
section 5.
The prototypes, the measuring scripts and every raw dump are outside it, in
the session's scratchpad (`tv-video/`), and were uninstalled from the TV.

«Mulo. TV» plays 23.976 fps files with a visibly irregular cadence on this
TV, while the TV's own player and the streaming apps are smooth. This plan
measures where the irregularity comes from, two ways out, and recommends
one.

## 1. The problem, measured again

### The TV composes at 50 Hz, not 60

`dumpsys display` lists one mode, 1920×1080 at 60 Hz, and the earlier
notes took that as the panel's rate. SurfaceFlinger disagrees: its `VSYNC
period` is **20 000 000 ns** and its `refresh-rate` **50.000000 fps**, idle
on the launcher and during most playback, and every present time in
`dumpsys SurfaceFlinger --latency` is a multiple of 20 ms. It moves to 60 Hz
only when a layer votes a frame rate (`Surface.setFrameRate`, shown as
`23.98fps ExactOrMultiple` in the HWC table) — and only from a SurfaceView
layer: the same vote on Flutter's own window surface left it at 50 Hz.
Why the Realtek composer idles at 50 Hz is not known (a European set; the
TV tuner activity sits in the task stack). It is what it is on this device,
and it is not what Android reports.

Two consequences for the earlier notes, corrected on 2026-12-06 by the
review, dated, in place (`docs/vendor/media_kit.md`, *24p on the TCL's 60 Hz
panel*; `docs/vendor/android_tv.md`, *24p still judders a little*):

- The «58–64% clean 3:2 pairs» was computed by dividing 20 ms intervals by
  16.67 ms. The judder it saw is real, but the number does not measure it.
- At 50 Hz a 23.976 fps file cannot be 3:2: the best possible is a frame
  every 2 vsyncs with a 3-vsync frame every ~12 frames (a small hitch twice
  a second). A 30 fps file at 50 Hz is 2-2-1 by necessity.

### The method

- **Files**, on the Mac, served over `adb reverse` by a small HTTP server
  with single byte ranges (the shape `LanStreamProxy` relays): Game of
  Thrones S1E02 (H.264 High 1280×720, 23.976 fps, MKV, 6-channel DTS; a
  178 s head of the episode), Big Buck Bunny (H.264 1920×1080, 30 fps, MP4,
  MP3) and an XviD AVI (MPEG-4 Part 2 720×406, 30 fps, MP3).
- **One prototype app** (`com.example.tvv.protob`, Flutter 3.50, profile,
  `armeabi-v7a`) with every path behind one switch, the same translucent
  bar (a focusable button and a `Slider`) drawn by Flutter over the video,
  and a reload at a new start time after 62 s (a new `open` at `start:` for
  mpv, a new player at a position for ExoPlayer).
- **Cadence**: three `dumpsys SurfaceFlinger --latency` samples of 127
  frames on the video's layer, 6 s apart, 20 s into playback; the histogram
  of the intervals between actual present times in vsyncs, and the RMS of
  each frame's on-screen time from an ideal clock at the content rate
  (perfect quantisation is about 5.8 ms at 50 Hz, 4.8 ms for 3:2 at 60 Hz,
  0 for 30 fps at 60 Hz).
- **CPU**: `top` every 5 s for 25 s (percent of one core; four cores).
- **Composition**: the HWC table of `dumpsys SurfaceFlinger`.

## 2. What was measured

### 23.976 fps (Game of Thrones, 127-frame samples)

| Path | Vsync | Intervals in vsyncs (1 / 2 / 3) | RMS | App | `surfaceflinger` | `media.codec` |
|---|---|---|---|---|---|---|
| **Today**: media_kit, Flutter texture, `vo=gpu`, `hwdec=mediacodec,auto` | 50 Hz | 14–19 / 76–87 / 25–30 | 7.8–8.3 ms | 63% | 21% | 10% |
| Today + frame-rate vote on Flutter's surface | 50 Hz | 20–21 / 73–74 / 31–32 | 7.8–7.9 ms | 51% | 16% | 8% |
| **A**: mpv on a SurfaceView, `vo=gpu` | 50 Hz | 2–5 / 105–111 / 13–16 | 6.2–7.3 ms | 39% | 20% | 8% |
| A, `vo=mediacodec_embed` | 50 Hz | 1–3 / 109–113 / 12–13 | 6.1–6.3 ms | 27% | 18% | 9% |
| **A + `Surface.setFrameRate(23.976)`**, `vo=gpu` | **60 Hz** | **0 / 62–63 / 63** (3:2) | 4.7–5.2 ms | 38% | 19% | 9% |
| A + frame rate, `vo=mediacodec_embed` | **60 Hz** | **0 / 62–63 / 62–63** (3:2) | 5.2–5.6 ms | 21% | 13% | 8% |
| **B**: `video_player_android` 2.13.0, `platformView` (ExoPlayer 1.9.2 on a SurfaceView) | **60 Hz** | **0 / 62–63 / 63–64** (3:2) | 4.3–5.4 ms | 56% | 17% | 12% |
| B, own Media3 1.9.2 view (no `video_player`; one sample) | 60 Hz | 0 / 62 / 64 | 4.9 ms | 37% | 10% | 8% |
| B, **tunneled** (own Media3 view) | (60 Hz) | — the video is a **sideband** layer, outside SurfaceFlinger | — | 41% | 3% | 3% |

Ideal at 50 Hz: about 0 / 115 / 11. Ideal at 60 Hz: 0 / 63 / 63, alternating.

**The histogram hides the cadence breaks** (added by the review, from the
same dumps). A 3:2 can have 63 twos and 63 threes and still break: a `22`
or a `33` in a row is a frame held one vsync too short or too long. Counted
per 127-frame sample:

| Path (60 Hz) | Breaks in the 3:2 (`22`/`33`) | Per second |
|---|---|---|
| A + vote, `vo=gpu` | 10, 8, 6 | 1.1–1.9 |
| A + vote, `vo=mediacodec_embed` | 13, 10, 6 | 1.2–2.5 |
| B, `video_player` | 1, 0, 1 | 0–0.2 |
| B, own Media3 view | 1 | 0.2 |

The RMS cannot see them (a 3:2 already swings ±8 ms, and a break stays
inside that), which is why A and B look equal in the table above. They are
not: A is far better than today at 24p, and still about ten times less
regular than ExoPlayer.
mpv saw nothing wrong on any path: 0 frames dropped, `avsync` under 0.3 ms,
DTS decoded by mpv (`audio-codec-name=dts`). ExoPlayer dropped 0 frames
(`DecoderCounters`).

### 30 fps (Big Buck Bunny, XviD AVI)

| Path | Vsync | BBB (1 / 2 / 3) | XviD (1 / 2 / 3) | XviD decoder | App (XviD) |
|---|---|---|---|---|---|
| Today | 50 Hz | 42–45 / 77–84 / 0–4 | 46–48 / 71–74 / 5–6 | mpv software | 70% |
| A, `vo=gpu` | 50 Hz | 43–49 / 71–82 / 1–6 | 43–44 / 79–82 / 1–3 | mpv software | 38% |
| A, `vo=mediacodec_embed` | 60 Hz¹ | 7–10 / 105–112 / 7–10 | **black picture** | — (software frames have nowhere to go) | 103% |
| A + frame rate, `vo=gpu` | 60 Hz | 6–8 / 110–113 / 7–8 | 4–9 / 109–116 / 5–8 | mpv software | 41% |
| B (`video_player`) | 60 Hz | 0 / 125–126 / 0 | 0 / 125–126 / 0 | `OMX.realtek.video.decoder` (hardware) | 56% |
| B, own view / tunneled | 60 Hz | — | 0–1 / 124–126 / 0 | hardware | 49–51% |

¹ Without a vote; why this one run went to 60 Hz is not known.

At 30 fps on 60 Hz, with the vote, 10–14% of mpv's intervals are not 2
vsyncs (a 1 and a 3 in pairs): 2.2–4.1 hitches a second, each a frame shown
for 17 ms and its neighbour for 50 ms; between them mpv's frames sit on
either of two vsync phases (14–37% of the frames on the minority one).
ExoPlayer: no interval other than 2, RMS 0.6 ms. At 24 fps see the breaks
above: mpv is a 3:2, not a clean one. (The «6% of the frames» this plan
first gave counted only the 1s.)

### Everything else

- **Composition.** No mpv path and no non-tunneled ExoPlayer path reaches
  the hardware video plane: the SurfaceView layer is composed by
  SurfaceFlinger with the GPU (`CLIENT`), or as an overlay (`DEVICE`) for
  the small XviD frame. Only **tunneled** ExoPlayer gets a `sideband
  stream`, as the TCL's own player does — `surfaceflinger` drops from ~17%
  to 3%. What makes the cadence regular is the SurfaceView (SurfaceFlinger
  latches the producer's buffers directly instead of waiting for a Flutter
  frame) plus the frame-rate vote (which moves the composer to 60 Hz); not
  the plane.
- **Why mpv is slightly worse at 30 fps.** mpv 0.36's `mediacodec_embed`
  releases each output buffer at `flip_page` with `render=1` and no
  timestamp (`vo_mediacodec_embed.c:75`, `av_mediacodec_release_buffer(buffer,
  1)`; unchanged on mpv's master). FFmpeg has
  `av_mediacodec_render_buffer_at_time`, which mpv never calls. So
  SurfaceFlinger shows each frame at the vsync after mpv flips it, and mpv,
  which does not know the vsync (`display-fps` is empty on Android), flips
  on its audio clock. ExoPlayer releases with `releaseOutputBuffer(index,
  releaseTimeNs)` snapped to the Choreographer's vsync, and votes the frame
  rate itself (the `23.96fps ExactOrMultiple` in the HWC table).
  `vo=gpu` is no better (review, from mpv 0.36's source in the scratchpad):
  `context_android.c`'s `swap_buffers` is a bare `eglSwapBuffers`, with no
  `eglPresentationTimeANDROID` and no presentation feedback, and the
  Android context reports no vsync. mpv renders a frame when its audio clock
  says so and SurfaceFlinger shows it at the next vsync after the buffer
  lands; when that instant sits near a vsync boundary, render-time jitter
  decides the vsync, and the cadence breaks. No mpv option changes this
  (`display-resample`, below, needs the vsync feedback that is missing);
  only a patched libmpv would — see section 4, *Rejected*.
- **`video-sync=display-resample`** on the SurfaceView (with
  `override-display-fps=60` and the vote) is as broken as on the texture:
  mpv presented every vsync, `vsync-jitter` 0.3–0.55, 32 frames dropped and
  42 mistimed in 10 s, the composer stayed at 50 Hz.
- **Flutter over the video.** Both kinds of platform view (Hybrid
  Composition; `initSurfaceAndroidView` falls back to it for a SurfaceView)
  drew the translucent bar over the video in `screencap`. D-pad focus stayed
  in Flutter: right/left moved focus between the button and the slider, OK
  pressed the button, the platform view never took the keys (the same events
  on paths A and B). The `Slider` itself did not step with the arrows, which
  is Flutter's slider and not the platform view (`PreviewRangeBar` handles
  its keys itself). A tunneled video is invisible to `screencap` (black
  under the bar), so whether the bar blends over the sideband plane **has to
  be checked by eye**. Two 720p captures came out cropped or with the bar
  missing; most likely `screencap` and the video layer, not the screen —
  also to be checked by eye.
- **First frame and reload** (open → position past start, over `adb
  reverse` on Wi-Fi, which dominates): today 5.5–12.5 s, A 1.5–9.4 s, B
  4.3–9.4 s (ExoPlayer buffers 2.5 s before it starts, and an MKV seek
  decodes from the previous keyframe: 147 frames skipped), tunneled 4.2 s.
  No path is clearly faster; the network path needs measuring on the real
  proxy.
- **DTS.** mpv decodes it in software everywhere (FFmpeg). ExoPlayer
  selected the DTS track and the TV's audio HAL decoded it
  (`OMX_ADEC … audio_decoder.dts`, `rtk_audio_offload`), because this TCL
  licenses DTS (`media_codecs_realtek_audio.xml`). On a device without a DTS
  decoder ExoPlayer plays the video silent unless an AV receiver takes DTS
  passthrough; phones and, as far as known, Fire TV sticks without a
  receiver have none. Media3's FFmpeg audio extension would decode it — in
  our process, in C.
- **AVI/XviD.** Media3's `AviExtractor` played the AVI with the Realtek
  hardware MPEG-4 decoder, timestamps right, 0 dropped — the very file mpv
  can only play in software (`hwdec-codecs` leaves `mpeg4` out since the
  Fire TV's stutter).
- **Cleartext.** ExoPlayer's HTTP stack refused `http://127.0.0.1` until the
  manifest allowed cleartext (`Source error`); mpv's sockets do not ask.
  Path B needs a network security config allowing cleartext to the loopback
  only.

## 3. The candidates

### A. mpv on a real SurfaceView

A Flutter platform view (Hybrid Composition) holding an Android
`SurfaceView`; its `Surface` becomes a JNI global reference through
media_kit's own helper (`MediaKitAndroidHelper.newGlobalObjectRef`, the call
`media_kit_video` makes for its texture) and is handed to libmpv as `wid`,
with `android-surface-size`, `gpu-context=android`, `opengl-es=yes`, and
`vo` set after `wid` (media_kit_video's order: `vo=null` first, or libmpv
crashes). No `VideoController` at all, so the gateway also sets what
`media_kit_video`'s Android controller sets on attach (2.0.1,
`android_video_controller/real.dart`): `vid=auto` — media_kit's `Player`
creates mpv with `vid=no`, and without it there is no picture — `hwdec`,
`force-window=yes` and the `sub-*` options; never its `hwdec-codecs`, which
`mpvOptionsFor` owns. Once `container-fps` is known the
view calls `Surface.setFrameRate(fps, FRAME_RATE_COMPATIBILITY_FIXED_SOURCE)`
(API 30). This is how mpv-android, the standalone app, works (a SurfaceView,
`vo=gpu`, `hwdec=mediacodec`), less its `display-fps-override`, which would
be wrong here (Android says 60, the composer runs 50).

- `vo=gpu` with `hwdec=mediacodec,auto` covers everything with one VO:
  hardware formats zero-copy through AImageReader, XviD and the rest in
  software with a picture. `vo=mediacodec_embed` costs less CPU (21% against
  38%) but shows black for software codecs, so it would need a VO chosen per
  file before opening — not worth it for 17% of one core on a TV.
- The prototype shim is ~60 lines of Kotlin and ~40 of Dart.
- Not solved: the hardware video plane. mpv's cadence breaks (1–2 a
  second at 24p, 2–4 at 30p; section 2), which are libmpv's and not the
  surface's. Surface teardown is asynchronous (see risks).

### B. Android's own player (Media3 ExoPlayer) on a SurfaceView, mpv as fallback

`video_player_android` 2.13.0 already offers `VideoViewType.platformView`
backed by a SurfaceView, on Media3 1.9.2; or a small plugin of our own
(~80 lines) that also gives tunneling, decoder counters and track
selection, which `video_player` does not expose.

- Best cadence measured, at both rates, and tunneling reaches the hardware
  plane — the only path that does.
- Formats on this TV: MKV/H.264/DTS, MP4, AVI/XviD all played, the XviD in
  hardware. Elsewhere: DTS depends on the device; whatever Media3 cannot
  extract or decode (older AVI variants, DivX 3, WMV/VC-1 in AVI, MPEG-PS,
  odd MKV codecs) needs the fallback, decided before or after a failed open.
- Tunneling is all or nothing per playback: the decoder and the audio track
  must both support it (the XviD was not tunneled), and A/V sync moves into
  the vendor's hardware.

## 4. Recommendation: A first, then an eye test decides whether B follows

*Rewritten by the review (section 8). The first version said A + vote and
B «measure the same» at 24p; the cadence-break count in section 2 says
otherwise.*

**Cadence.** A with the vote fixes most of what the person sees: from 50 Hz
with 14–19 one-vsync frames per 127 to a 3:2 at 60 Hz with no one-vsync
frame. It does not reach ExoPlayer: 1–2 breaks in the 3:2 a second at 24p
(ExoPlayer about 0.1), 2–4 hitches a second at 30p (ExoPlayer none). The
residue is libmpv's (no presentation time on Android, section 2) and no
option of ours removes it. Whether a 3:2 break a second is visible on this
TV is a question for the eye, not for `dumpsys`: section 5, phase 5.

**Format coverage.** A keeps mpv's: every container and codec FFmpeg reads,
DTS decoded in software on every device, the XviD with a picture. B needs
mpv anyway for what Media3 does not play, and DTS on a Fire TV without a
receiver would come out silent under B unless the fallback catches it.

**Security** (CLAUDE.md, *The preview*, *Accepted risk*). A changes nothing:
the same libmpv, the same `mpvOptionsFor`, `loadPreview` and its checks;
only the output surface differs. B looks better at first — Media3's
extractors are Kotlin/Java in our process, the decoders run in the
sandboxed `media.codec`/`media.swcodec` — but as long as mpv is the fallback
a hostile file can choose to be one Media3 refuses and reach FFmpeg in our
process all the same. The accepted risk would stay, with a second parser
(Media3's) added in front of it. B pays off on security only if the TV drops
mpv, which drops the formats above.

**How many players.** A: one, as today, plus a Kotlin shim. B: two on the
TV — two error models, two ways to report `playback_stopped` (protocol §10),
two seek paths (`SeekCoalescer`'s single `reloadAt` would map to a new
Media3 player or a `seekTo`), media_kit and Media3 both pinned and read at
every upgrade, and the guard set doubled.

**A comes first under either outcome.** If B follows, mpv stays the path
for everything Media3 does not play, and that path should not stay on the
texture at 50 Hz. So the SurfaceView, the vote and the teardown protocol
are built once, for mpv, and B — if it comes — is added beside them.

**The phone preview.** Its holds (a response held open across a gap,
`416` at a start in a missing range) and `reloadAt` rely on mpv, and Media3's
`DefaultHttpDataSource` gives up a held read after 8 s by default. B would
be TV-only (the TV plays finished files, so no holds there). A could serve
the phone too, but is not used there: see decision 3.

**The desktop.** Unchanged under both: no platform view, no shim.

**The Fire TV** (Fire OS 6–8, API 25–30). The vote needs API 30; below it A
still gets the SurfaceView, which alone took 24p from 14–19 single-vsync
frames to 2–5 (at 50 Hz). The vote is always seamless-only (decision 7), so
from API 31 it cannot switch the HDMI mode; API 30 has no such flag, and
what Fire OS 8 does with a vote is phase 6.

**media_kit pinning.** A leans on two media_kit internals: the helper class
(`MediaKitAndroidHelper`, in `media_kit_libs_android_video`, reached by
reflection exactly as `media_kit_video` 2.0.1's `VideoOutput.java` does) and
the `vo=null` → `android-surface-size` → `wid` → `vo` order of its
`widListener`. Both are inside the exact pins the apps hold (guarded). A
broken reflection fails at run time with no picture, not at build time, so
the pins of `media_kit_video` and `media_kit_libs_android_video` the surface
output was tried with are written down and compared by a guard (section 5):
an upgrade then goes red until someone has played a file on the TV.

**Rejected** (review):

- **A patched libmpv** that presents at a time (`eglPresentationTimeANDROID`
  in `context_android.c`, or FFmpeg's `av_mediacodec_render_buffer_at_time`
  in `vo_mediacodec_embed`). It is the real fix for the residue, but it
  means building and shipping our own libmpv and FFmpeg, outside media_kit's
  pins, and owning their security updates. The right place is upstream mpv;
  a contribution there, picked up by a later media_kit, is an option for the
  owner, not part of this plan.
- **A re-presenter of our own**: mpv draws into an `ImageReader`, and Kotlin
  re-presents each frame on the Choreographer's vsync with a phase lock. An
  extra GPU copy on a Mali-G31 and a timing loop to maintain, to guess what
  libmpv knows and does not say.
- **B tunneled now**: A/V sync moves into the vendor's hardware, all or
  nothing per playback, and whether Flutter's controls blend over a sideband
  layer was not seen (`screencap` cannot show it). Only if B is chosen, and
  only after non-tunneled B, which already measured a clean cadence.

**When B follows.** If the person, with A installed, sees the difference
against the TCL's own player on a 24p pan (phase 5), build B **non-tunneled**
for MKV/MP4 with H.264/HEVC and an audio track the device decodes, chosen
before opening, with A for everything else and for any open B refuses. That
is a plan of its own: two players' error, seek and `playback_stopped`
models, the cleartext-to-loopback network config, Media3 pinned and guarded
like media_kit.

## 5. Implementation plan

Each phase lands with the CLAUDE.md text and the guards it changes, in the
same commit (CLAUDE.md, *Guard tests*: «in both places … in the same
commit»), not in a closing docs phase.

| # | Work | Proves | Size |
|---|---|---|---|
| 1 | **The decisions, pure, in `packages/amule_player/lib/src/gateway/`** (no media_kit import): the attach sequence (`vo=null`, `android-surface-size`, `wid`, `vo=gpu`, then media_kit's attach properties), the detach sequence (`vo=null`, `wid=0`), the frame-rate vote (decision 7) and the surface-reference lifecycle (decision 8) as a reducer returning effects | Unit tests, one deliberate break per rule: the order, a vote for 0/NaN/250, a second vote on `reloadAt`, a reference released before its detach | S |
| 2 | **The player's Android side** (a plugin, MIT, Kotlin package `amule.player`, no app identity): a platform-view factory for a `SurfaceView` (not focusable), its surface events, the vote (`Build.VERSION.SDK_INT` ≥ 30, seamless only), the global reference by reflection on media_kit's helper in one Kotlin file, deleted only on Dart's acknowledgement. The channel is a pigeon bridge (`packages/amule_player/pigeons/`). With the CLAUDE.md and guard changes below | The plugin builds in both apps; its Kotlin decisions (which `setFrameRate` overload at which API level, the reference table) in plain JUnit; the guards green | M |
| 3 | **The surface output in the gateway**: `MediaKitPreviewGateway` takes the output as a constructor argument (texture, today's default; surface); for the surface it creates no `VideoController`, applies phase 1's sequences under its one lock, votes after each load, and `buildVideo` returns the `PlatformViewLink` (`initExpensiveAndroidView`: Hybrid Composition chosen, not fallen back to). `mpvOptionsFor` and `loadPreview` unchanged. The example gets the choice | Package tests with the fake; the example plays GoT, BBB and the XviD on the TCL | M |
| 4 | **The TV uses it**: `apps/tv/lib/bootstrap.dart` passes the surface output; nothing else in the TV changes | On the TCL: the same `dumpsys` method as section 2, expecting A + vote's numbers; D-pad, focus ring, the controls' auto-hide over the video; Home, Back, screen off and «Riprendi» during playback, 20 times each, on a debuggable build with CheckJNI on (`adb shell setprop debug.checkjni 1`), no crash and no JNI abort; 50 `reloadAt` in a row; one file then another at a different rate. Results in `android_tv.md` | S |
| 5 | **The eye test** (the owner): a slow 24p pan on the TCL, «Mulo. TV» against the TV's own player. Recorded in `android_tv.md` | Decides whether B (section 4) gets its own plan | — |
| 6 | **Fire TV** (the owner's stick, API 30): phase 4's checks, and whether the vote changes the HDMI mode or blanks the screen at open or at a `reloadAt` | Results in `fire_tv.md`; if it blanks, decision 7 is revisited there | S |

**Rollback.** One argument: the TV's `bootstrap()` goes back to the texture
output. The texture path stays in the gateway (the phone and the desktop use
it), so a rollback reverts no plugin code.

### Phase 5 — the owner's eye test (checklist)

Phases 1–4 are done (section 9). This one needs a person in front of the
TCL, the paired phone with sharing on, and about 30 minutes. Results go in
`docs/vendor/android_tv.md`, dated, one line per box.

What to know first: on 2026-12-06, in the afternoon, the vote no longer
moved this TV to 60 Hz — not even the morning's prototype did — so what you
will see is the SurfaceView at the composer's own 50 Hz (section 9). That is
already the big step (a frame every 2 vsyncs with a 3-vsync frame every ~12,
against today's irregular mix); the 3:2 at 60 Hz is a bonus the TV grants
when it wants.

- [ ] Install the build (`apps/tv`, `fvm flutter build apk --profile`,
      `adb install -r`), or use the one left on the TV.
- [ ] Find a **slow 24p pan**: in «Il trono di spade» S1-02 the opening
      titles (the camera glides over the map and its clockwork, the first
      two minutes), or any long slow camera pan in the episode. Watch it on «Mulo. TV» for a
      minute, from your usual distance.
- [ ] Copy the same file to a USB stick and play it with the TCL's own
      player (Media / USB app). Watch the same pan.
- [ ] Before each viewing, note the panel rate if you can:
      `adb shell dumpsys SurfaceFlinger | grep refresh-rate` (50 or 60).
- [ ] Verdict, one of: (a) no difference you can see; (b) «Mulo. TV» judders
      a little, the TV's player does not; (c) both judder. Write which, and
      at which rate.
- [ ] A 30 fps file the same way (Big Buck Bunny, the opening meadow).
- [ ] With the controls on screen (press a key), does the video stutter
      more than with them hidden? (Each control redraw is a Flutter frame
      over the video.)
- [ ] Seeking with the remote: a tap of the right arrow jumps about 10 s
      (checked over `adb` after the focus fix, 3:14 → 3:25); a held arrow
      accelerates (30 s, 1 min, 2 min steps) and is one jump at release —
      `adb` cannot hold a key on this TV (`sendevent` is denied), so this
      one is by hand.
- [ ] The look of the controls over the video: the gradient, the focused
      thumb, the time. Nothing cropped at the edges (overscan).
- [ ] **Decision**: (a) → B stays shelved; (b) at 60 Hz → B gets a plan of
      its own (section 4, *When B follows*); (b) at 50 Hz only → first
      find what moves the TCL to 60 (section 9, *Still open*), then look
      again.

### Phase 6 — the Fire TV (checklist)

The owner's Fire TV Stick 4K (AFTKM, Fire OS 8, API 30, see
`docs/vendor/fire_tv.md`). About 45 minutes. Results go in `fire_tv.md`,
dated.

- [ ] `adb connect <stick>:5555`; `adb shell getprop ro.build.version.sdk`
      (30 expected: the vote is the two-argument call there, decision 7).
- [ ] Install the profile build over «Mulo. TV» (`adb install -r`, keeps
      the pairing), play «Il trono di spade» S1-02 (23.976 fps).
- [ ] **Does the screen blank** at the open (a mode switch)? At a seek
      (`reloadAt`: press right, wait)? It must not at a seek (the vote is
      once per surface and rate); at the open, note it. If it blanks at the
      open, decision 7 is revisited: the vote off on Fire OS, or seamless
      only enforced differently.
- [ ] `adb shell dumpsys SurfaceFlinger | grep -E "refresh-rate|ExactOrMultiple"`
      while it plays: the rate, and `23.98fps ExactOrMultiple` on the
      `SurfaceView` layer.
- [ ] Cadence, if the tools are at hand: the three `--latency` samples of
      section 1 on the `SurfaceView - com.fedeveloper.mulo.tv/…` layer, and
      the `22`/`33` count (`cad2.py` in the session's scratchpad does both).
- [ ] The XviD AVI plays with a picture (software decoding, `vo=gpu`).
- [ ] A 1080p HEVC file and a 4K HEVC file, if on the phone.
- [ ] Home during playback, back to the app, «Riprendi» — five times. Back
      to the list and in again — five times. No crash; `adb logcat -s
      amule_player` ends each time with «0 references held».
- [ ] D-pad: the controls come back with a key, the arrows seek, OK
      pauses; the focused thumb is visible over the video.
- [ ] CPU: `adb shell top -b -n 3 -d 5 | grep -E "mulo|media.codec|surfaceflinger"`
      during playback with the controls hidden.
- [ ] Verdict on smoothness by eye against the stick's own players (Prime
      Video, or a local file with the stick's media player if installed).

### What CLAUDE.md and the guards will need

For the implementer. Done on 2026-12-06 with phases 1–4 (section 9).

- *Stack*, native bridges: a third pigeon bridge, the player's — schema
  `packages/amule_player/pigeons/<name>.dart`, outputs
  `packages/amule_player/lib/src/bridges/<name>.g.dart` and
  `packages/amule_player/android/src/main/kotlin/amule/player/<Name>.g.kt`,
  its one Dart caller the gateway file — named as the other two. *Generated
  Code* names it with the others (excluded by its `*.g.dart`/`*.g.kt`
  suffix; its regeneration command).
- *Architecture*, the tree: `amule_player` gains `pigeons/`, `android/` and
  `lib/src/bridges/`; the pubspec gains a `flutter: plugin:` section for
  Android only and `pigeon` as a dev dependency (check the TECH-STACK guard,
  which compares with the pubspecs). The phone app registers the plugin too,
  unused there.
- Guard, one place opening each native channel: the player's generated
  channel and its one caller; no hand-written channel in the player's
  Kotlin either.
- Guard, identity: the player's `android/` and `pigeons/` read like the
  engine plugin's.
- Guard, media_kit (*The preview*): `package:media_kit` and
  `media_kit_video` still imported by `media_kit_preview_gateway.dart` alone
  — the surface output lives there; the pure sequences of phase 1 do not
  import media_kit. New: the player's Kotlin names
  `com.alexmercerind` in one file only. New: the pins the surface output was
  tried with (`media_kit_video`, `media_kit_libs_android_video`) are written
  beside it and equal the TV's pins, so an upgrade is tried on the TV before
  it goes green.
- *The preview*, the player bullet: an Android side, the surface output and
  the teardown protocol (decision 8), and why the reflection.
- *The preview*, *Accepted risk*: one sentence — on the TV mpv draws on a
  `SurfaceView`; decoding, options and checks unchanged; the shim calls a
  media_kit helper by reflection, inside the pinned versions.
- *The TV app*: the video is a platform view (Hybrid Composition) under the
  Flutter controls; the vote, seamless only, from API 30; `minSdk` stays 25.
- *Testing*: the player's JUnit suite in the command list and in the
  `kotlin` CI job (`./gradlew :amule_player:testDebugUnitTest`, through the
  phone app's Gradle project, which already reaches the player);
  `coverage.sh` unchanged (Dart only).
- Untouched: «Keep time in the UI» (the vote is decided in the gateway
  after a load; no timer anywhere — the reference is released on an
  acknowledgement, not after a delay as media_kit's own `VideoOutput` does);
  «one question about the platform» (the surface output is chosen by the
  TV's composition root, which only runs on Android; the API-level check is
  Kotlin's); the Kotlin listening-socket guard; the TV's manifest guards (no
  permission added).

## 6. Risks

- **Surface teardown is asynchronous.** Android destroys the SurfaceView's
  surface on its own schedule, on the main thread, which in Flutter 3.50 is
  also Dart's: `surfaceDestroyed` cannot wait for Dart. Read in mpv 0.36
  (review): `vo_android_init` takes its own reference to the window
  (`ANativeWindow_fromSurface`) and releases it only in `vo_android_uninit`,
  so once the surface is gone mpv's swaps fail with EGL errors on a window
  that still exists — not a use-after-free, unlike the desktop's
  `OpenPreview` crash (a callback into deleted Dart). The hazard is the
  **JNI global reference** behind `wid`: mpv reads it whenever it creates a
  VO, and deleting it while `wid` still names it is a JNI use-after-free.
  Hence decision 8: the reference is deleted only after Dart has applied
  `vo=null` and `wid=0`. That mpv's `vo=gpu` survives a few failed swaps
  without aborting is phase 4's check.
- **Hybrid Composition** renders Flutter above a platform view through extra
  overlay surfaces and changes the threading of the raster; the TV app's
  focus ring and the controls' 4 s auto-hide have to be looked at again.
  Not seen to cost frames here (`surfaceflinger` 19% against 21% today).
- **The vote and mode switches** (Fire TV, Google TVs with 24 Hz modes): a
  switch would blank the screen. Seamless only (decision 7); voted once per
  surface and rate, so a `reloadAt` never votes again.
- **The 50/60 Hz behaviour is one device's.** What moves this composer to 60
  Hz was found by trying, not by reading the Realtek code; other TVs may
  ignore the vote. Then A is still the SurfaceView without the texture's
  extra frame of latency, and no worse than today.
- **media_kit internals.** Using `wid` directly bypasses `media_kit_video`'s
  Android controller, which media_kit may change in any version. The pins
  hold it, and the new guard makes an upgrade wait for a try on the TV.

## 7. Decisions (were the open questions)

Decided by the reviewer on 2026-12-06, the owner away and his instruction
«the cleanest solution, regardless of time». **For the owner to confirm.**

1. **A first, B only if the eye test asks for it** (section 4). Not B
   tunneled now.
2. **`vo=gpu` everywhere.** One VO for every codec; `mediacodec_embed`
   would need a VO chosen per file and showed no better cadence (its breaks,
   1.2–2.5 a second, are mpv's too).
3. **The phone preview stays on the texture.** It is a preview, not a
   viewing; a phone recreates its surface at every rotation and multi-window
   change, which multiplies decision 8's path for no gain the person asked
   for. The capability is a constructor argument, so the phone could take it
   later with one line in its `bootstrap()` and no platform question.
4. **`minSdk` stays 25.** No vote below API 30 (Fire OS 6–7): the
   SurfaceView alone, at the composer's own rate. Raising it would drop
   working Fire TVs for a smaller cadence gain.
5. **The vendor notes are corrected now** (done in this review, dated).
6. **The shim lives in `amule_player`**, not in the TV app (the player's
   Dart would depend on a view type an app registers) and not in a new
   package (one more workspace member for one Kotlin class).
7. **The vote**: `Surface.setFrameRate(container-fps,
   FRAME_RATE_COMPATIBILITY_FIXED_SOURCE)`, seamless only — the two-argument
   call on API 30 (which has no seamlessness flag; as far as known Android 11
   changes the rate only within the current mode group, which phase 6
   checks on the Fire TV) and
   `CHANGE_FRAME_RATE_ONLY_IF_SEAMLESS` explicitly from API 31, as Media3
   does by default. Only for a finite rate between 10 and 120 fps
   (`container-fps` is absent or wrong for variable-rate and audio files: no
   vote). Once per surface and rate: a `reloadAt` of the same file never
   votes again; a new surface (after a teardown) or a new rate does. Never
   `display-fps-override`, never `video-sync=display-*` (section 2).
8. **Surface teardown protocol**: Kotlin reports `destroyed` and returns;
   the gateway, under its one lock, sets `vo=null` then `wid=0` and
   acknowledges; only then Kotlin deletes that global reference. A new
   surface gets a new reference and runs the attach sequence after any
   pending detach. Disposing the player runs the same detach first. No
   timer.

## 8. Review (2026-12-06)

An independent review of this plan against CLAUDE.md, the raw dumps and the
prototypes in the scratchpad, and mpv 0.36's and media_kit 2.0.1's sources.
What it changed:

- **The 24p claim was wrong.** Every 1/2/3 histogram in section 2 checks out
  against the dumps, but the histogram cannot tell a clean 3:2 from a broken
  one. Re-counted from the same dumps: A + vote breaks the 3:2 1–2 times a
  second, ExoPlayer about 0.1. Added to section 2; section 4 rewritten.
- **The 30 fps figure was understated**: 10–14% of intervals and 2–4
  hitches a second, not «6% of the frames».
- **Why mpv cannot do better** is now read in the source, for `vo=gpu` too:
  a bare `eglSwapBuffers`, no presentation time, no vsync on Android. No
  mpv option fixes it; a patched libmpv would, and is rejected (section 4).
- **The teardown risk was misplaced.** mpv holds its own `ANativeWindow`
  reference, so a destroyed surface is an EGL error, not a crash; the
  dangerous lifetime is the JNI global reference, and media_kit's own answer
  (delete it after 5 s) is a timer. Decision 8 replaces it with an
  acknowledgement.
- **A missing property**: without a `VideoController` nothing sets
  `vid=auto` (media_kit's `Player` starts mpv with `vid=no`): the surface
  output sets what the controller would, `hwdec-codecs` aside.
- **The vote**: seamless only from API 31, and once per surface and rate,
  so a `reloadAt` cannot blank the screen; API 30 (the Fire TV) is left to
  phase 6.
- **Phases**: CLAUDE.md and the guards move with the code, not into a last
  docs phase; the pure decisions come first; an eye-test gate decides B; a
  rollback is named; CheckJNI on during the teardown checks.
- **Guards**: added the generated-code exclusion, the Kotlin side of the
  media_kit guard, the tried-with pins guard, the `kotlin` CI job and the
  phone app registering the plugin.
- **Vendor notes** corrected now, minimally and dated:
  `docs/vendor/media_kit.md` (*24p on the TCL's 60 Hz panel*: the 50 Hz
  composition, the percentages, the `override-display-fps=60` that was
  wrong) and `docs/vendor/android_tv.md` (*24p still judders a little*).

**Where the reviewer disagrees.** Not with building A first: it is needed
under either outcome, keeps one decoder and one risk, and fixes most of the
judder. But A is not «as good as ExoPlayer at 24p», and if the owner's bar
is «as smooth as the TV's own player», measurement already says only B
reaches it for the files Media3 plays. The plan therefore does not decide B
away: phase 5 puts the question to the eye, where it belongs.

## 9. Implementation (2026-12-06)

Phases 1–4 built and tried on the TCL the same day, by an agent, the owner
away. Phases 5 and 6 are his: the checklists are in section 5.

### What was built

- **Phase 1**, `packages/amule_player/lib/src/gateway/surface_output.dart`,
  pure, no media_kit: `surfaceOutputSetup`, `surfaceAttachSequence`,
  `surfaceDetachSequence`, `frameRateToVote` (10–120, finite) and
  `reduceSurface` (decision 8 and the once-per-surface-and-rate vote), with
  `surface_output_test.dart`. Each rule was broken once on purpose and went
  red: the attach order, a vote for 250, for 0 and for NaN, a second vote
  on a reload, a release before its detach (on a destroy and on a
  replacement), `hwdec` in the setup.
- **Phase 2**, the plugin (`flutter: plugin:` for Android only, package
  `amule.player`): `AmulePlayerPlugin.kt` (the view factory, the host API),
  `PlayerSurfaceView.kt` (a non-focusable `SurfaceView`, one global
  reference per surface), `PlayerSurfaceDecisions.kt` (`frameRateCallFor`,
  `SurfaceRefTable`, JUnit), `MediaKitGlobalRefs.kt` (the reflection, the
  only file naming `com.alexmercerind`, with the «Tried with» line), the
  pigeon schema `pigeons/player_surface.dart`. CLAUDE.md, TECH-STACK, the
  guards and the `kotlin` CI job in the same change.
- **Phase 3**, `MediaKitPreviewGateway(output: PreviewVideoOutput.surface)`;
  the example takes `--dart-define=PREVIEW_OUTPUT=surface`.
- **Phase 4**, `apps/tv/lib/bootstrap.dart` passes it. The phone and the
  desktop stay on the texture.

### Decisions taken while building

1. **The setup is set once, at construction, not at every attach**
   (`surfaceOutputSetup`), as media_kit_video does at its controller's
   creation: `vid=auto` must be in place before the first load, or the file
   opens with no video track and `container-fps` is not reported. The attach
   is only `vo=null`, size, `wid`, `vo=gpu`.
2. **`hwdec` is not in the setup** either: `mpvOptionsFor` sets it at every
   load, and two writers would race.
3. **The rate comes from `observeProperty('container-fps')`**, not from a
   poll after the load: every load (a reload too) reports it, and the
   reducer's once-per-surface-and-rate rule does the rest. No timer.
4. **No refresh seek after an attach** (media_kit_video seeks to the current
   position): a seek is a reload in this player, and on the TV a surface is
   only recreated after Home or Back, which dispose the player anyway.
5. **`releaseView`** besides `releaseSurface`: when the gateway is disposed
   it detaches, releases, and tells Kotlin that its views hand out no more
   references — a surface the view got afterwards would be released by
   nobody. A double release (a destroy after the dispose already released
   the surface) deletes nothing (`SurfaceRefTable.release` gives a
   reference once).
6. **Each gateway listens on a channel suffixed with its platform view's
   id** (pigeon's `messageChannelSuffix`), so no global dispatcher is
   needed.
7. **The position reaches the UI once a second over a surface**
   (`publishesOverSurface`). Not in the plan; found on the TV: mpv reports
   the position at every frame, the player's widgets rebuilt at the video's
   rate, and Flutter's own layer, changing 24 times a second over the
   SurfaceView, took back most of the gain (below). The reducer keeps the
   exact position; only what is published is coarser. Texture output
   unchanged (there the video forces a Flutter frame anyway).
8. **`Log.i`, not `Log.d`**, for the plugin's one line per surface, release
   and vote («N references held»): the TCL drops a non-debuggable app's
   debug lines. It is how phase 4 counted leaks, and how phase 6 can match
   a blank screen to a vote.
9. **The plugin's `minSdk` is 24** (Flutter's), not the TV's 25: nothing in
   it needs more, and a published package should not raise its hosts.
10. **The example keeps no platform folder**: its README already says to
    `flutter create --platforms=android .`; for the TCL one was created,
    with `INTERNET` in the main manifest, and deleted afterwards.

### What phase 4 measured

On the TCL, profile builds, «Il trono di spade» S1 and Big Buck Bunny played
from the paired Galaxy A15 over the LAN (the real path), CheckJNI on
(`setprop debug.checkjni 1`). The cadence counted as section 2, plus the
review's metric.

| «Mulo. TV», 23.976 fps | Vsync | 1 / 2 / 3 per 127 | Irregular intervals a second¹ | App CPU |
|---|---|---|---|---|
| Texture (before) | 50 Hz | 29–31 / 75 / 19–21 | 6.0–6.7 | 125–165% |
| SurfaceView, position at every frame | 50 Hz | 7–19 / 78–101 / 18–28 | 1.3–3.7 | 106–175% |
| **SurfaceView, position once a second** (shipped) | 50 Hz | **1–4 / 107–114 / 11–15** | **0.2–0.8** | 65–128% |
| Example app, SurfaceView, no controls (adb reverse) | 50 Hz | 2 / 111 / 13 | 0.4 | 38% |

¹ At 50 Hz a 24p file is a 2 with a 3 every ~12 frames: «irregular» counts
the 1s and the `33` pairs. The `22`/`33` metric of the review is for a 3:2
at 60 Hz, which did not happen this afternoon (below). The app's CPU
includes the LAN proxy (TLS in Dart) and DTS decoded in software.

Big Buck Bunny (30 fps) on the SurfaceView: 44–46 / 74–78 / 3–5 at 50 Hz,
which is the 2-2-1 a 30 fps file needs at 50 Hz; the vote changed to
`30.00fps ExactOrMultiple` when the file changed (one vote per surface and
rate, seen in the log).

- **The vote no longer moved the TCL to 60 Hz.** The vote is on the layer
  (`23.98fps ExactOrMultiple`), the API-30 two-argument call, but
  `refresh-rate` stayed 50.000000 — and the morning's prototype,
  reinstalled unchanged, stayed at 50 too. SurfaceFlinger reports «Use
  content detection: off»: what moved the composer to 60 in the morning
  was not the vote alone, and is not known. So the SurfaceView's gain here
  is the 50 Hz one (section 2: «A, `vo=gpu`, 50 Hz»), not the 3:2.
- **Flutter's layer over the video matters.** With the position published
  at every frame the player's widgets rebuilt 24 times a second, and the
  cadence lost most of the gain; hence decision 7 above. With the controls
  shown (a key pressed), Flutter redraws once a second.
- **Teardown, CheckJNI on**: Home → «Riprendi» ×20 and Back → the file
  again ×20: one process throughout, no JNI abort, the crash buffer empty,
  the plugin's «references held» back to 0 after each and never above 1.
  Screen off (`input keyevent SLEEP`) once: the player was released (0
  references held) — and the TV went to standby with its network, so the
  remaining 19 could not be run from `adb` (the TV answers neither `adb`
  nor ping nor Wake-on-LAN in standby).
- **`reloadAt`**: 100 right-arrow presses 1.5 s apart (two runs of 50): the
  position moved on (0:01 → 3:18 → 7:18), playback continued, same
  process, no vote in the log during the run.
- **D-pad**: the keys stay with Flutter; the controls come back with a key
  and hide again; «Riprendi» has the focus after Home.
- **The example** played GoT, BBB and the XviD with the surface output.

### Still open

- What moves the TCL's composer to 60 Hz (phase 5 depends on it for the
  3:2; at 50 Hz the SurfaceView already gives the best cadence 50 Hz
  allows).
- Screen off ×20: needs the person (the TV leaves the network).
- The first frame over the LAN took 15–30 s on several opens, on both
  outputs (the spinner over a playing intro, position stuck near 0:01): not
  measured further; the proxy and the phone's upload are the suspects.
- Phases 5 and 6 (section 5).

## 10. Investigation for path B (2026-12-06)

An agent, the same evening, on the same TCL, over `adb`; no code under
`apps/` or `packages/` changed. The morning's prototype
(`com.example.tvv.protob`) was reinstalled with one extra mode for the
window preferences, and uninstalled at the end; the TV's settings were only
read. Files from the Mac over `adb reverse` (`rangeserve.py`): Game of
Thrones S1E02 (`got.mkv`, 23.976 fps, DTS 5.1), the same video with AAC
(`got_aac.mkv`), and synthetic `testsrc2` clips at 23.976, 25, 30, 50 and
60 fps (H.264 720p, AAC). Raw dumps in the session's scratchpad
(`pathb/out/`).

### What the panel runs at, and who decides

SurfaceFlinger is not the place to look. The display has **one mode**, as
apps see it too (`Display.getSupportedModes()` from the prototype:
`{id=1, 1920x1080, 60.000004}`), content detection is off, and the rate
SurfaceFlinger prints is the period it *measures* from the hardware vsync
(at 50 Hz its `VsyncReactor` sits at `mPeriodTransitioningTo=16666666`,
waiting for a 60 Hz that its one config promises and the hardware does not
deliver). The panel's timing belongs to Realtek's scaler, and three
interrupt counters in `/proc/interrupts` show it without root: `VGIP ISR`
(the video input, two per input frame; absent when nothing feeds the video
plane), `MEMC ISR` and `DDOMAIN ISR` (the display side).

| What plays | Video on the plane? | `VGIP`/s | Panel (SF) | `MEMC`/s |
|---|---|---|---|---|
| Nothing (launcher, «Mulo. TV» paused) | no | — | 50 or 60, the last one (below) | 75 at 50, 84 at 60 |
| TCL player, 23.976 fps (GoT, and the clip) | sideband | 48.0 | **60** | 84 |
| TCL player, 25 fps | sideband | 50.0 | **50** | 75 |
| TCL player, 30 fps | sideband | 60.0 | **60** | 90 |
| TCL player, 50 fps | sideband | 100 | **50** | 100 |
| TCL player, 60 fps | sideband | 120 | **60** | 120 |
| Media3 tunneled, 23.976 fps (DTS, and AAC) | sideband | 48.0 | **60** | 81 |
| Media3 tunneled, 25 fps | sideband | 50.0 | **50** | 75 |
| Media3 not tunneled, when DVO (below) | `DEVICE` layer | 48 / 50 | **60 / 50** | 81 / 75 |
| Media3 not tunneled, when not DVO | no (`CLIENT`) | — | unchanged | — |
| mpv on the SurfaceView (`vo=gpu`), with or without the vote | no (`CLIENT`) | — | unchanged | — |
| mpv `vo=mediacodec_embed`, 25 fps | no (`CLIENT`, «pixel mode») | — | unchanged | — |

- **The panel follows the rate family of the video on the plane**: 24p,
  30p and 60p give 60 Hz, 25p and 50p give 50 Hz. Never 48 or 24 Hz: the
  24p film goes in at 23.976 frames a second (`VGIP` 48) and comes out at
  60 Hz, so the scaler itself turns 24 into 60. The HWC logs it as
  `VideoScalerTvService: tv-enable-adaptive` + `tv-connect` when a video
  reaches the plane.
- **The rate stays after the video goes.** Closed after a 24p or 30p video
  (the TCL player, tunneled, or DVO), the panel stays at 60 Hz with only the
  UI on screen, and stayed there through the next mpv playback; after a 25p
  one, at 50 Hz.
- **The Google TV launcher resets it.** Home with nothing else: the hero
  banner's trailer autoplays through DVO (`DvoComposer: vsc-connect …
  1920/1080`, `tv-connect`) and the panel went from 60 to **50 Hz** within
  10 s.

### 1. The TCL's own player with a 23.976 fps file

`com.tcl.ui_mediaCenter/com.tcl.common.mediaplayer.video.UI.VideoPlayerActivity`
(opened with `am start -a android.intent.action.VIEW -d http://… -t
video/x-matroska`; it takes `http`):

- **Player**: not MediaCodec. Realtek's own `RtkMediaPlayer` in the media
  server (`RtkPlayer`, `InputMKV`, `curlHttpSrc` in its log); it reads the
  MKV's `frameDuration=3753` (90 kHz ticks, 23.976 fps).
- **Layers**: the video is a **sideband** layer (`DEVICE`, source crop
  `-1`), the UI one `CLIENT` layer over it.
- **Display**: from 50 Hz before (the launcher had left it there) to **60
  Hz** within 2 s of the start; `VGIP` 48/s. No other mode exists, so no
  HDMI or panel mode switch in Android's sense, and no blanking was logged;
  the change of rate is the scaler's own.
- **Audio**: the DTS track (`Current audio is DTS`) bypasses AudioFlinger
  entirely — every output thread in standby — and is decoded by Realtek's
  audio DSP to the speakers.
- **Motion processing** (Settings → Immagine → Video avanzato → Movimento,
  read with `uiautomator`, nothing changed): **«Riduzione tremolio» 10
  (the maximum)**, «Nitidezza movimento» **on**, «Cinema della natura»
  off; picture mode «Standard». No property or `settings` key carries them
  (`getprop`, `settings list` searched); the MEMC device nodes
  (`/sys/class/vpqmemc`) are not readable by the shell.

**Tunneled Media3** (the morning prototype's `nativetunnel`, Media3 1.9.2,
`setTunnelingEnabled(true)`): the same signature as the TCL player on every
file tried — a sideband layer, `VGIP` at twice the content rate, the panel
at 60 Hz for GoT and the 23.976 clip and at 50 Hz for the 25 fps clip. GoT
with DTS was tunneled (`tunneling=true` on both tracks), its audio on an
`OFFLOAD` output with `AUDIO_FORMAT_DTS` and `HW_AV_SYNC`, to the speakers:
the TV decodes DTS in its HAL. 149 `tunnel: av-sync header not found`
warnings in the first second, none after; position advancing, 0 frames
dropped.

### 2. What moves the TCL to 60 Hz — and why the morning vote «worked»

Nothing an app calls on the window or the surface. Measured with the panel
at 50 Hz, mpv on the SurfaceView playing GoT:
`WindowManager.LayoutParams.preferredRefreshRate` 24 and 60,
`preferredDisplayModeId` 1, `Surface.setFrameRate(23.976,
FIXED_SOURCE)` (the vote on the layer, `23.98fps ExactOrMultiple`): the
panel stayed at 50 every time. `setFrameRate` with `COMPATIBILITY_DEFAULT`
was not measured (the prototype's call failed, «Surface has already been
released», after the window change recreated the surface); with one mode
and content detection off SurfaceFlinger has nothing to choose either way.

**What moves it is a video on the plane**, at the rate family above, and
the last one wins. The morning's logs fit: between 13:16 and 13:46 every
SurfaceView run was at 60 Hz, vote or not (`aemb_bbb` and `aemb_xvid`
voted nothing), because earlier plane sessions — ExoPlayer runs, 24p and
30p files — had left the panel at 60. In the afternoon a 50 Hz source had
come last (the launcher's trailer, or anything else at 25p on the plane),
so the panel sat at 50 and the vote, which never did anything, «stopped
working». Nothing in the picture mode, the time of day or the HDMI input
is involved. Corollary for path A: mpv's cadence on this TV depends on
what played before it.

### 3. Plane cadence or MEMC?

Not separable over `adb`: the scaler's output is not observable from
Android, and toggling the MEMC setting to compare would have changed the
owner's TV. What is measured: the TCL player and tunneled Media3 feed the
**same path** (sideband → `VGIP` at the content rate → the scaler, which
turns 24p into 60 Hz itself → the panel), with «Riduzione tremolio» at its
maximum on that path. mpv never reaches it (`VGIP` silent): its frames are
part of the graphics plane, which the scaler's frame-rate conversion and
MEMC do not process. So **tunneled Media3 gets whatever the TCL player
gets**, MEMC included, and the question does not change B's design. The
owner can settle it by eye in a minute: «Riduzione tremolio» to 0, watch
the 24p pan in the TCL player, put it back to 10. If the TCL player then
judders like a plain 3:2, its «super fluid» is MEMC; if not, the scaler's
cadence is enough.

### Non-tunneled Media3 reaches the plane only by luck

Realtek's HWC has a second way onto the plane, DVO: a SurfaceView layer
whose buffers come from the Realtek decoder in «reference mode»
(`OMX_VDEC: update port mode: RAW_ANB -> DVO_ANB`, `HWC_VIDEO_EXT:
setCompositionType … 0x2 -> 0x1`, a `DEVICE` layer, `VGIP` running, the
panel switching). The decoder chooses it at configure time, and only if
(a) the codec is configured for adaptive playback (Media3 does; FFmpeg's
MediaCodec wrapper does not, so mpv's `mediacodec_embed` stays in «pixel
mode» — `consumer-usage: usage=0x900, adaptive=0`) and (b) the surface's
consumer usage already carries HWC's bit (`0x900`). (b) is a race with
SurfaceFlinger: in 2 of 7 non-tunneled opens the decoder saw `0x100`,
went to pixel mode, and HWC's bit arrived a few seconds later
(`state=Executing … usage=0x900`), too late. Those two played `CLIENT`, at
whatever rate the panel had. Tunneled opens reached the plane 5 times out
of 5 today (and every time in the morning).

### 4. DTS under tunneled Media3

- **This TCL**: yes. Media3 selects the DTS track in tunneled mode and
  hands it to the HAL (no audio decoder in our process), which decodes it.
- **A device without DTS** (reasoned from Media3's docs and source; the
  Fire TV was not reachable). Android has no platform DTS decoder;
  `MediaCodecAudioRenderer` supports DTS only as passthrough, when
  `AudioCapabilities` says the HDMI sink takes it (an AV receiver or a TV
  that decodes DTS). Otherwise the track is unsupported, and with
  `DefaultTrackSelector`'s default (exceed renderer capabilities when
  nothing else can be selected) the open fails on the audio renderer
  rather than playing silent — to be confirmed on the Fire TV. A file with
  a second, supported audio track would play that one.
- **The FFmpeg extension** (`media3-decoder-ffmpeg`, `FfmpegAudioRenderer`)
  decodes DTS and DTS-HD (FFmpeg's `dca`), AC-3, E-AC-3, TrueHD and more
  to PCM, chosen with `DefaultRenderersFactory.setExtensionRendererMode(
  EXTENSION_RENDERER_MODE_ON)` only when no MediaCodec renderer supports
  the format. Its `DecoderAudioRenderer` reports `TUNNELING_SUPPORTED`, so
  a tunneled video can keep it. Costs: Google publishes no artifact — the
  module is built locally with the NDK against FFmpeg (the README asks for
  6.0) — and FFmpeg is LGPL (our build must stay LGPL: no `--enable-gpl`),
  a second FFmpeg in the APK next to media_kit's, and a C decoder of
  stranger's data in our process again (*Accepted risk*). DTS's patent
  licensing is the integrator's question, as it is today for mpv's FFmpeg.

### Recommendation for B

**Tunneled Media3 first, mpv for the rest, decided per file by trying.**

- **To Media3, tunneled**: every file. Its extractors cover MKV, MP4,
  WebM, MPEG-TS/PS and AVI (`AviExtractor`, not in Google's format table
  but measured working in the morning); `DefaultTrackSelector` with
  `setTunnelingEnabled(true)` tunnels only when the selected video and
  audio renderers both can, and plays non-tunneled otherwise (the XviD in
  the morning: DVO, not sideband).
- **To mpv**: whatever Media3 refuses. No list of extensions or codecs in
  our code: Media3 answers per file — `onTracksChanged` with the selected
  video track not supported, no audio track playable while the file has
  one, or `onPlayerError` before the first frame — and the gateway then
  opens the same URL with mpv, once, without asking the person. «Without a
  platform question»: the TV's `bootstrap()` builds a gateway that has
  both; the phone and the desktop keep mpv alone; no `Platform.is…`.
- **DTS**: on devices that decode or pass it (this TCL), Media3 tunneled.
  Elsewhere, two options for the owner: (a) fall back to mpv for that file
  (already decodes DTS in software; costs the plane on the Fire TV), or
  (b) add the FFmpeg extension, built with `dca`, `ac3`, `eac3`,
  `truehd` only. (a) first: no new native code, and the Fire TV's own
  smoothness on mpv is not measured yet (phase 6).
- **Frame rate and mode calls**: none for B on this TV — the vendor scaler
  follows the video on the plane, and the vote, the window preferences and
  the mode id change nothing here. Media3 votes `Surface.setFrameRate` on
  its own (`setVideoChangeFrameRateStrategy`, default only-if-seamless),
  which is right for TVs with real modes (Fire TV, other Google TVs): keep
  it, add nothing. Path A's vote can stay (harmless here) but should not be
  described as what moves this TCL.
- **The surface**: a SurfaceView in a Hybrid Composition platform view, as
  path A's; tunneled video is a sideband stream, so `screencap` shows black
  under the controls, and whether the controls' gradient blends over the
  plane must be checked by eye. The same teardown rules (decision 8) apply
  to Media3's surface.
- **Seeks**: `SeekCoalescer`'s one `reloadAt` becomes one `seekTo` on the
  same Media3 player (no new connection per seek, unlike mpv); MKV seeks
  decode from the previous keyframe.
- **Cleartext**: a network security config allowing `http` to
  `127.0.0.1` only (the `LanStreamProxy`), as section 2 found.

**Risks.**

- **One TV measured.** The «panel follows the plane» behaviour is
  Realtek's; other Android TVs do it with HDMI modes (`setFrameRate`) or not
  at all. Tunneling is also the least-tested path in most vendors' stacks.
- **mpv after a 25p source** (the launcher's trailer) still plays at 50 Hz
  — the files that fall back keep today's cadence.
- **A/V sync moves into the vendor's hardware** in tunneled mode, and the
  start of a DTS tunneled playback logs a burst of `av-sync header not
  found`; long playback, seeks and pause/resume need trying.
- **Two players on the TV**: two error models, two ways to report
  `playback_stopped` (protocol §10), Media3 pinned and guarded like
  media_kit (section 4, *How many players*).
- **Security**: Media3's extractors (Java) in our process; mpv's FFmpeg
  still reachable by any file Media3 refuses, so the accepted risk stays.
- **DTS elsewhere**: an open that fails on the audio renderer must fall
  back, not show an error.
- **MEMC is the TV's setting**: with «Riduzione tremolio» at 0 the plane's
  advantage may shrink to the scaler's own 3:2 — still regular, never
  mpv's breaks.

What to try next, before a B plan: the MEMC toggle by eye (section 10, 3);
a tunneled seek and pause loop; the Fire TV's behaviour with a tunneled
24p file (mode switch, blanking, DTS without a receiver).

## 11. Path B design (reviewed)

An independent review of section 10, the same evening, by an agent that did
not run the measurements: CLAUDE.md, this plan, the raw dumps in the
session's scratchpad (`pathb/out/`), the player's code as it stands after
path A, and Media3 1.9.2's source, read where section 10 reasoned from the
docs (`DefaultTrackSelector`, `MediaCodecAudioRenderer`,
`RendererCapabilities`, `AviExtractor`, `StreamFormatChunk`,
`ProgressiveMediaPeriod`). No device was used. **For the owner to confirm**,
like section 7.

### Verdict on section 10

**Agreed in direction**: tunneled Media3 first for every file on the TV,
mpv as the per-file fallback decided by trying, no codec lists, no
frame-rate calls of our own, the gateway built by the TV's `bootstrap()`.
It is the only path measured to reach the TCL's video plane, and so the
only one that gets what the TCL's own player gets — whatever part of that
is the scaler's cadence and whatever is MEMC. Path A stays, as the
fallback's output.

**Corrected or completed** (each one changes the design below):

1. **DTS on a device without it does not fail: it plays silent.** Read in
   the source: `MediaCodecAudioRenderer.supportsFormat` returns
   `FORMAT_UNSUPPORTED_SUBTYPE` when neither a decoder nor the sink (HDMI
   passthrough) takes the format, and `isFormatSupported` lets a track
   exceed capabilities only for `FORMAT_EXCEEDS_CAPABILITIES`, never for
   an unsupported subtype. So `exceedRendererCapabilitiesIfNecessary`
   (default `true`) does not apply: the DTS track is not selected, the
   audio renderer gets nothing, the video plays **with no sound and no
   error**, and — since `maybeConfigureRenderersForTunneling` wants one
   audio *and* one video renderer with a selection — **not tunneled**.
   Section 10's «the open fails on the audio renderer» is wrong; its other
   trigger, «no audio track playable while the file has one», is the one
   that catches it, and it must be read from `Tracks`, not from an error.
2. **A track Media3 cannot parse is dropped before `Tracks` sees it.**
   `AviExtractor` maps a handful of FourCCs (`XVID`, `DIVX`, `DX50`,
   `FMP4`, `MP42`, `MP43`, `H264`, `MJPG`…) and ignores every other video
   stream («Ignoring track with unsupported compression»): a DivX 3
   (`DIV3`) AVI — common on eD2k — reaches the player as an audio-only file.
   Likewise an AVI's MP2 audio (`0x50`, not in its four audio tags) and the
   codecs `MatroskaExtractor` does not know. `Tracks` then shows no video (or
   no audio) **at all**, which «the selected video track not supported»
   cannot catch. The fallback needs to know what the file should contain:
   see *The fallback decision*.
3. **Unseekable is a refusal too.** An MKV without cues, an AVI without
   `idx1`: Media3 builds an unseekable `SeekMap`, and `ProgressiveMediaPeriod`
   «treat[s] all seeks into non-seekable media as being to t=0» — a right
   arrow would restart the film. mpv seeks in both. Known at prepare, so it
   joins the decision.
4. **`seekTo` opens a connection like mpv's reload, outside the buffer.**
   Inside the buffered range Media3 seeks in its sample queues with no
   request; outside it cancels the load and opens a new ranged `GET`. The
   protocol's two streams per client are enough either way (below).
5. **Media3 does not belong in `amule_player`'s Android module.** Every app
   that takes the player registers its plugin, and R8 keeps whatever the
   plugin class reaches: the phone's APK would carry Media3 (and Guava)
   unused, with its licences, pins and guards. Media3 goes in a **package of
   its own**, which only the TV depends on (*Architecture*). Decision 6 in
   section 7 rejected a new package «for one Kotlin class»; this is a second
   player, and the reason is what the phone must not ship.
6. **Decision 8 does not apply to Media3's surface.** It exists because a
   JNI global reference crosses from Kotlin to libmpv through Dart. Media3's
   player and its `SurfaceView` are both Kotlin: `setVideoSurfaceView`
   registers Media3's own holder callback, which clears the surface on
   `surfaceDestroyed` synchronously on the main thread. No reference crosses,
   no acknowledgement is needed.
7. **Missing from section 10**: the video's aspect ratio (Media3 scales the
   decoder's output to fill the surface; mpv letterboxes inside it),
   embedded subtitles (mpv draws them today; a bare `SurfaceView` under
   Media3 draws none), keeping the screen on (Media3's `PlayerView` does it;
   a bare view does not), no `DefaultDataSource`/`DefaultMediaSourceFactory`
   (they would let a URL reach `file://`, `content://`, HLS or DASH), and
   HTTP retries that must not fight `playback_stopped`.

### Architecture

**A new workspace member, `packages/amule_player_media3`**, MIT, a Flutter
plugin for Android only (Kotlin package `amule.player.media3`), published
like the others, depending on `amule_player` by a hosted constraint
(`^0.1.0`, as `amule_engine` takes `amule_api`). It carries no app identity
and imports no `package:media_kit`. Its tree repeats the player's:

```text
packages/amule_player_media3/
  lib/
    amule_player_media3.dart   # the public API: Media3PreviewGateway, and nothing else
    testing.dart               # the fake bridge, for tests only
    src/
      gateway/                 # Media3PreviewGateway; the pure decisions (fallback, signals, video box)
      bridges/                 # pigeon output — never edited by hand
      testing/
  pigeons/media3_player.dart   # the bridge's schema
  android/src/main/kotlin/amule/player/media3/
    AmuleMedia3Plugin.kt       # the host API, the view factory, the player table
    Media3PlayerHolder.kt      # one ExoPlayer: build, listen, report, release
    Media3SurfaceView.kt       # a non-focusable SurfaceView, attached to its player by id
    Media3Decisions.kt         # pure: which HTTP errors are retried, keep-screen-on, the report's shape
    Media3PlayerBridge.g.kt
  android/src/test/kotlin/…    # JUnit, plain
  test/                        # mirrors lib/src/
  example/                     # the preview widget on a local URL, as amule_player's
```

**The interface.** `PreviewPlayerGateway` keeps its shape. One addition, to
`open`: `bool expectsVideo = true` — whether the file is a video (the
phone's `PhoneFile.kind`, protocol §9). `MediaKitPreviewGateway` ignores it;
the fake records it; `PhonePlaybackController` (in `mulo_shared`, so the
desktop too, where it changes nothing) passes `file.kind ==
PhoneFileKind.video`. The default is the safe side: a caller that does not
pass it gets a fallback where a video track is missing, never a silent
picture. It is the only change to `amule_player`'s Dart.

**`Media3PreviewGateway implements PreviewPlayerGateway`**, built only by
the TV's `bootstrap()`:

```dart
player: Media3PreviewGateway(
  fallback: () => MediaKitPreviewGateway(output: PreviewVideoOutput.surface),
  onFallback: (reason) => logger.i('Playing with mpv: $reason'),
),
```

It holds one Media3 player (in Kotlin, by id) and, only once a file falls
back, one mpv gateway built by `fallback` — so a file Media3 plays never
creates a libmpv instance. `initializePreviewPlayer()` stays in the TV's
`bootstrap()` (the fallback needs it). The rest of the app sees one
`PreviewPlayerGateway`: `PhonePlaybackController`, `PhonePlaybacks`, the
screen and `PreviewPlayerView` do not change.

- **`playback`** is the gateway's own `ValueNotifier`. While Media3 plays,
  it publishes Media3's state through `reducePlayback` (the same reducer,
  so the same semantics for the UI); once fallen back, it re-publishes the
  mpv gateway's `playback` as it is.
- **`buildVideo`** returns a `ValueListenableBuilder` over which player is
  active: Media3's `PlatformViewLink` (view type
  `amule_player_media3/surface`, creation parameter the player id,
  `initExpensiveAndroidView` as path A) inside a box of the video's aspect
  ratio, or the mpv gateway's own `buildVideo`. `PreviewPlayerView` already
  wraps it in `ExcludeFocus`; the swap happens inside it.
- **The bridge** (pigeon, schema `pigeons/media3_player.dart`):
  - Dart → Kotlin, `Media3PlayerHostApi`: `create() → id`;
    `open(id, url, startMs, request)`; `seekTo(id, ms, request)`;
    `setPlaying(id, playing)`; `stop(id)`; `release(id)`.
  - Kotlin → Dart, `Media3PlayerEvents` on a channel suffixed with the
    player id (as path A's views): `onTracks(request, facts)` (has video,
    video supported, has audio, audio supported, a text track selected,
    seekable, duration), `onState(request, state, playWhenReady,
    positionMs)`, `onVideoSize(width, height, pixelRatio)`,
    `onError(request, code, message)`.
  - `request` grows at every `open` and `seekTo`; an event carrying an
    older one is dropped by the Dart side, as the mpv gateway's
    generation does.
- **The Kotlin player** (`Media3PlayerHolder`): `ExoPlayer.Builder` with
  `ProgressiveMediaSource.Factory(DefaultHttpDataSource.Factory(), extractors)`
  — never `DefaultMediaSourceFactory` or `DefaultDataSource` — where
  `extractors` is `DefaultExtractorsFactory()` with constant-bitrate seeking
  on (an MP3 without a Xing header seeks); `DefaultTrackSelector` with
  `setTunnelingEnabled(true)`; Media3's default
  `setVideoChangeFrameRateStrategy` (only if seamless) and no call of our
  own; `DefaultHttpDataSource` with `allowCrossProtocolRedirects` false (its
  default). The position is reported once a second while playing (a
  `Handler` on the main looper: Kotlin keeps that clock, Dart keeps none),
  and at every state change — the same rate path A publishes over a surface
  (decision 7 of section 9).
- **The view** (`Media3SurfaceView`): a `SurfaceView`, not focusable,
  `setVideoSurfaceView` on its player when created, `clearVideoSurfaceView`
  when disposed if the player still lives. `keepScreenOn` follows
  `Media3Decisions.keepsScreenOn(playWhenReady, state)` (playing, buffering
  or ready): a film must not end in the TV's screensaver.
  *To check while building*: whether path A has the same gap — media_kit
  keeps the screen on through `wakelock_plus` from its `VideoController`,
  which the surface output does not create.

**The fallback decision**, pure Dart (`decideMedia3`, in `src/gateway/`):

| Input | Outcome |
|---|---|
| `onTracks`, a video file, no video track **or** none supported | fall back («no playable video track») |
| `onTracks`, any file, no audio track **or** none supported | fall back («no playable audio track») — a truly silent video loses the plane, nothing else |
| `onTracks`, a text track selected (a default or forced subtitle) | fall back, until phase B5 draws them |
| `onTracks`, not seekable, with a duration | fall back («not seekable») |
| `onTracks`, none of the above | keep: start playing |
| `onError` before the first `ready` of the first `open`, code in 3000–3999 (parsing), 4000–4999 (decoding), 5000–5999 (audio track) | fall back, with the code |
| `onError`, an I/O code (2000–2999: the phone unreachable, `409 playback_stopped`, cleartext refused) or `ERROR_CODE_UNSPECIFIED`/remote/timeout | fail: an error, as today — mpv would meet the same phone |
| `onError` after the first `ready` | fail: an error, as today |
| `stop`, `dispose`, a newer `open` | nothing: the request is over |

«Supported» is `Tracks.isTypeSupported(type, /* allowExceedsCapabilities= */
true)`: what the selector would select. Ranges of codes, not a list of
codecs: they are Media3's public, stable error families. The fallback runs
once per `open`: mpv's own failure is the end, shown as it is today.

**What the person sees.** Media3 is prepared **paused** (`playWhenReady`
false) and the gateway starts it only when the decision on `onTracks` says
keep: no frame and no sound can come from Media3 before the decision, so a
fallback cannot flash a picture or a blip of audio. Throughout, the
published state is the opening one — `opening` and `waiting` true, the
requested position, no error — and a fallback never publishes Media3's
error: the decision is taken before anything is published. The mpv
gateway's `open` then starts with the same opening state, so the spinner
simply lasts longer (Media3's prepare over the LAN, about a second, plus
mpv's open). The fallback opens mpv **at the last requested position** (a
`reloadAt` during the opening counts). Before it, Media3's player is
released (its connection to the proxy closes), and `onFallback` logs the
reason: the only trace, on purpose — the person does not need to know which
player plays.

**Seeks.** `SeekCoalescer` is unchanged: one `reloadAt` per burst of keys.
`reloadAt(p)` publishes the opening state and calls `seekTo(p)` with a new
request; Media3 serves it from its buffer or with one new ranged `GET`. The
proxy relays `Range` as it is, with `Connection: close` per response, which
`HttpURLConnection` follows. The phone allows two content streams per client
and closes the oldest on a third (protocol §10): Media3 has one load in
flight per period (an MP4 whose `moov` is at the end, or an MKV whose cues
are, reads them in sequence), and a cancelled load whose socket lingers is
the second. A fallback adds mpv's connection after Media3's release: at
worst a third, which closes the lingering one. MKV seeks decode from the
previous keyframe (section 2: 147 frames skipped): the wait is longer than
an in-buffer seek, not wrong.

**HTTP errors.** A `LoadErrorHandlingPolicy` of our own
(`Media3Decisions.retryDelayFor`, JUnit): an HTTP status from the phone is
final except `503 too_many_streams` (retried after its `Retry-After`, one
second); an I/O exception is retried as Media3's default does. Media3's
default would retry a `409 playback_stopped` with delays, re-asking a phone
that said stop; the proxy's `stoppedByPhone` already stops the player, and
the error is an I/O code, so it never falls back.

**The state, mapped to the existing reducer** (`media3Signals`, pure Dart):

| Media3 (current request) | Signals to `reducePlayback` |
|---|---|
| `open`/`reloadAt` sent (Dart side) | `PlaybackTracking.opening(…)`, then `BufferingSignal(true)` at once: Media3 has none of media_kit's stop-then-load noise, so the «requested» stage is skipped |
| `STATE_BUFFERING` | `BufferingSignal(true)` |
| `STATE_READY` | `BufferingSignal(false)` — the first one after a request ends the opening |
| `STATE_ENDED` | `BufferingSignal(false)`, `PlayingSignal(false)` |
| `playWhenReady` | `PlayingSignal` — not `isPlaying`, which is false while buffering and would flip the play/pause icon and hold the controls at every rebuffer |
| position (1 s while playing, and at each state) | `PositionSignal` |
| duration from `onTracks` (`C.TIME_UNSET` → none) | `DurationSignal` |
| `onError`, decided «fail» | `ErrorSignal(fatal: true)` |
| `stop()` | `StopRequestedSignal` |

Media3 has no non-fatal error stream, so `ErrorConfirmation` is not used on
this path. `playOrPause` toggles `playWhenReady`; `stop` stops the player
and keeps it for a new `open`.

**The video box.** `onVideoSize` gives width, height and the pixel aspect
ratio; `videoBoxFor` (pure) turns them into the aspect ratio Dart wraps the
platform view in, centred on the theme's background. A tunneled video's
plane window is the view's rectangle, so the box is also where the plane
draws.

**Controls and focus.** Unchanged: the controls are Flutter over a Hybrid
Composition view, the view is not focusable and sits inside `ExcludeFocus`,
the auto-hide is `ControlsAutoHide`. What is new is only visual: over a
tunneled video the controls blend with the hardware plane, not with a
SurfaceFlinger layer, and `screencap` cannot show it (section 2). The
TCL's own player draws a translucent UI over its sideband video, so it is
expected to work; it is checked by eye in phase B0.

**Teardown.** `dispose` → `release(id)`: `ExoPlayer.release()` on the main
thread (Media3 waits for its playback thread, up to its own release
timeout), the player removed from the table, the view's later
`clearVideoSurfaceView` finding nothing. The view and the player go away in
either order; a view created for a released id attaches nothing. If the
file had fallen back, the mpv gateway's `dispose` runs as today (decision
8). No timer anywhere in Dart.

**Home and «Riprendi».** Unchanged above the gateway: `PhonePlaybacks`
disposes the controller on `onHide`, which disposes the gateway, which
releases Media3 (or mpv). «Riprendi» builds a new controller and a new
gateway, which tries Media3 again: a refused file costs about a second more
at every «Riprendi», and remembering refusals across playbacks would be
state with nothing to gain.

### Security: the new *Accepted risk*

**Assessment: the bound is unchanged; the common case is better; one new
surface.** A hostile file can still reach FFmpeg in our process: it only
has to be one Media3 refuses (a FourCC `AviExtractor` does not map is
enough), and the fallback is automatic. So the worst case — a decoder bug
of FFmpeg's in the TV app's process — is exactly today's. What changes is
everything else: the files Media3 plays (most of them) are parsed by
Media3's extractors, in Java/Kotlin, where a malformed box is an exception
or at worst a memory exhaustion, not memory corruption, and decoded by the
platform's codecs in `media.codec`/`media.swcodec`, sandboxed processes of
the system — or, tunneled, by the vendor's hardware path. A vendor decoder
bug then compromises a system process, not ours, and is the system's to
patch. New: Media3's parsers in our process (memory-safe), and the
platform's and the vendor's decoders fed with files from strangers
(outside our process). And one constraint Media3 must be held to, as mpv
is by `protocol_whitelist`: it opens nothing but the URL it was given.

The paragraph for CLAUDE.md, *The preview*, after the current one:

> **On the TV, Media3 first.** «Mulo. TV» plays a phone's file with Media3
> (ExoPlayer, tunneled where the device allows) and falls back to mpv for a
> file Media3 refuses, decided per file by trying. Media3's extractors run
> in our process, in Java and Kotlin; its decoders are the platform's, in
> the system's sandboxed media processes or the vendor's hardware. That
> moves most files away from FFmpeg, but not the bound: a file made to be
> refused still reaches libmpv and FFmpeg in our process, exactly as above,
> and the risk accepted above is still the TV's. What keeps Media3 to the
> one URL: a progressive source over `DefaultHttpDataSource` only — no
> `DefaultDataSource`, no `DefaultMediaSourceFactory`, no HLS, DASH,
> SmoothStreaming or RTSP module on the classpath, no cross-protocol
> redirect — and the TV's network security config, which allows cleartext
> to `127.0.0.1` only (the proxy): a redirect to another host over `http` is
> refused by the platform, over `https` by Media3. Media3 is pinned to an
> exact version by the TV (guarded), and an upgrade is read with its
> release notes like media_kit's.

**Cleartext.** `apps/tv/android/app/src/main/res/xml/network_security_config.xml`:
`<base-config cleartextTrafficPermitted="false">` and one `<domain-config
cleartextTrafficPermitted="true">` with `<domain
includeSubdomains="false">127.0.0.1</domain>`; the manifest names it
(`android:networkSecurityConfig`) and has no `usesCleartextTraffic`. It
binds client libraries that ask the platform (Media3's `HttpURLConnection`);
it does not touch servers (the pairing listener, plain HTTP inbound) or
native sockets (mpv's). The TV makes no other plain-HTTP request: the phone
is reached over pinned TLS. *To check while building*: that the release APK
still pairs (Dart's `HttpClient` may consult the policy on Android; it makes
only TLS requests, so it should not care).

### DTS, and what the Fire TV sees

- **This TCL**: Media3 selects DTS, tunnels it, the HAL decodes it
  (section 10). No fallback.
- **A device without DTS and without a DTS-capable HDMI sink** (likely most
  Fire TV sticks on a TV's own speakers): read in the source, the DTS track
  is not selectable, so a file whose only audio is DTS shows *no supported
  audio* in `Tracks` → the decision falls back → mpv decodes DTS in
  software, on path A's surface, at whatever rate the stick's HDMI mode is.
  A file with DTS and a second track (AC-3, E-AC-3, AAC) plays that track
  under Media3, which Fire TVs decode (Dolby is licensed there), tunneled if
  the stick allows it. With an AV receiver that takes DTS, `AudioCapabilities`
  says so and Media3 passes it through.
- **The FFmpeg extension stays out.** A second FFmpeg, built by us, in C, in
  our process, to save the fallback for DTS-only files on some sticks: the
  same risk the fallback already carries, plus a native build to own. To
  reconsider only if phase B6 shows those files are common and mpv plays
  them badly on the stick.

### The phone and the desktop

Nothing in B touches them. The phone's preview (`PreviewController`, the
held reads, `416`, `reloadAt` as a reload) stays `MediaKitPreviewGateway`
on the texture; the desktop's playback of a phone's file stays
`MediaKitPreviewGateway`. The phone app does not depend on
`amule_player_media3` (guarded), so its APK carries no Media3. The only
shared change is `open`'s `expectsVideo`, ignored by mpv.

### Dependencies

- **Media3 1.9.2**, the version measured, `androidx.media3:media3-exoplayer`
  alone in the package's `build.gradle.kts` (it brings `-common`,
  `-container`, `-datasource`, `-decoder`, `-extractor` and Guava). If a
  newer stable is out when this is built, that one — read with its release
  notes, with phase B2's checks run on it. Never `-ui`, `-session`,
  `-exoplayer-hls`/`-dash`/`-smoothstreaming`/`-rtsp`,
  `-datasource-*` or `-decoder-ffmpeg`.
- **Exact pins in the TV**, like the media_kit ones: a Gradle dependency
  resolves to the highest version anything asks for, so
  `apps/tv/android/app/build.gradle.kts` declares a `constraints` block with
  `strictly("1.9.2")` for every `androidx.media3` module on the release
  runtime classpath. The package's own declaration stays a plain version,
  as a published plugin's must.
- **Licences**: Media3 and Guava are Apache-2.0. `apps/shared/assets/licenses/`
  gains `texts/Apache-2.0.txt` and a `media3/` folder with the NOTICE files
  the resolved artifacts carry (listed from `./gradlew :app:dependencies
  --configuration releaseRuntimeClasspath` in `apps/tv/android`, not from
  memory), with source and date in the folder's `README.md`; the phone's
  table (`third_party_licenses.dart`) lists them as «Media3 (TV build)», as
  it lists aMule's Android build on every platform — one set for both apps.
- **TECH-STACK.md**: a Media3 section (why Media3 and not
  `video_player`: tunneling, track facts and error codes it does not
  expose). Its guard compares with pubspecs; it learns to read the
  `androidx.media3` coordinates of the package's Gradle file too.
- **APK size**: measured, not guessed — the TV's release APK with and
  without, with `apkanalyzer`, in phase B4; expected a couple of MB after R8
  next to libmpv's tens.

### What CLAUDE.md and the guards will need

Landed with the code, phase by phase, in the same commit as each guard.

- *Stack*: a Media line for Media3 (the TV only, the fallback to media_kit,
  exact pins in `apps/tv`); a fourth pigeon bridge, the Media3 player's —
  schema, Dart and Kotlin outputs, its one Dart caller
  (`media3_preview_gateway.dart`) — named like the other three; *Generated
  Code* lists it.
- *Architecture*, the tree: `packages/amule_player_media3`; the pub
  workspace's members; *Layer Decision Rules*: «Plays a file on the TV with
  the platform's player → `packages/amule_player_media3`».
- *The preview*: the player bullet gains «on the TV, Media3 first»; the new
  *Accepted risk* paragraph above. *The TV app*: the player line (Media3
  tunneled, mpv per file; the network security config).
- *Testing*: `(cd packages/amule_player_media3 && fvm flutter test)`; its
  JUnit suite run through the **TV's** Gradle project (`cd apps/tv/android
  && ./gradlew :amule_player_media3:testDebugUnitTest`: the phone's project
  does not include it), and the `kotlin` CI job writing the TV's wrapper
  first; `tool/coverage.sh` gains the ninth suite.
- Guards, new:
  - `androidx.media3` imported only in `amule_player_media3`'s Kotlin, and
    `package:amule_player_media3` only by `apps/tv` (the phone app and
    `mulo_shared` neither depend on it nor import it);
  - `Media3PreviewGateway(` built only in `apps/tv/lib/bootstrap.dart`;
  - its Kotlin names no `DefaultDataSource`, `DefaultMediaSourceFactory`,
    `HlsMediaSource`, `DashMediaSource`, `SsMediaSource`, `RtspMediaSource`,
    and sets no `allowCrossProtocolRedirects(true)`;
  - its Gradle file declares `androidx.media3` modules from an allow-list
    (`media3-exoplayer`), and the TV's `strictly` pins cover every module
    of the release classpath at one version equal to the package's;
  - the TV's network security config: cleartext off at the base, on only
    for `127.0.0.1` without subdomains, named by the manifest, and no
    `usesCleartextTraffic` in any of its manifests (the TV's manifest
    guard list grows by one);
  - one place opening each native channel, the identity guard (no `Mulo`,
    `mule4dummies`, `fedeveloper`), the package's layers (each populated
    layer non-empty), `testing.dart` out of production code, no
    `package:media_kit`, no timer in its widgets — all as `amule_player`'s;
  - the licence table lists the new files (the existing guard, extended by
    the files themselves).
- Guards, changed: the media_kit guard is untouched (`media_kit` still in
  one file); the TECH-STACK guard reads Gradle for Media3; «one question
  about the platform» is untouched (none is asked: the TV's
  `bootstrap()` chooses).

### Phases

Each phase lands with its CLAUDE.md text and guards. «Device» means the
TCL over `adb`, by an agent, unless marked **(eye)** or **(owner)**.

| # | Work | Proves, and how |
|---|---|---|
| B0 | **Before any code**, on the morning's prototype (no repository change): a tunneled seek and pause loop (50 seeks, 20 pauses) on GoT with DTS and on the AAC copy; position, `VGIP` and the sideband layer after each; whether mpv on today's TV shows an MKV's default subtitles. **(eye)**: the translucent bar over a tunneled video — visible, blended, not cut; the MEMC toggle of section 10, 3 | Tunneling survives seeks and pauses on this TV (A/V sync, no black plane, no `av-sync` burst after a seek), and the controls can sit over it. If the bar does not blend, B is built non-tunneled (DVO by luck, section 10) or not at all — the owner decides |
| B1 | **The pure decisions**, Dart, in the new package: `decideMedia3`, `media3Signals`, `videoBoxFor`; Kotlin: `retryDelayFor`, `keepsScreenOn` | Unit tests and JUnit, one deliberate break per rule: a DIV3-like report (audio only for a video file) falls back; a DTS-like report (audio present, unsupported) falls back; a `409` (I/O code) fails and does not fall back; an error after the first `ready` fails; a stale request is dropped; `playWhenReady`, not `isPlaying`, drives `playing`; `503` retried, `409` not |
| B2 | **The Kotlin plugin and the gateway**: holder, view, bridge, `Media3PreviewGateway` with the fallback; the example takes `--dart-define=PREVIEW_PLAYER=media3` | Package tests on the fake bridge: across a fallback no published state carries an error, the position is the last requested, `stop`/`dispose` during the fallback open nothing, Media3 is released before mpv opens, the view swap. On the TCL with the example over `adb reverse` (its manifest given the same network config): GoT and the 23.976 clip sideband with `VGIP` 48 and the panel at 60; the 25 fps clip at 50; the XviD on Media3 (DVO or `CLIENT`, not a fallback); a `DIV3` AVI (`ffmpeg -c:v msmpeg4v3`) and an MKV without cues fall back to mpv with a picture |
| B3 | **The TV uses it**: `bootstrap()`, `expectsVideo` from `PhoneFile.kind`, the network security config, the strict pins, licences, TECH-STACK | On the TCL over the LAN (the real proxy): the §10 table's signature for GoT (DTS, sideband, 60 Hz); `reloadAt` ×50 with the arrows (position moves on, the phone's stream count never above 2 in its log, no fallback); Home → «Riprendi» ×20 and Back → the file ×20 (one process, `logcat` clean, the player released each time); «Interrompi» on the phone → «stopped» on the TV, no fallback, no retries in the phone's log; a DTS-only file with the TV's DTS decoder turned off is not possible here — the DTS fallback is B1's test and B6's check; 30 minutes of playback: no screensaver, memory steady (`dumpsys meminfo`, Media3 buffers up to 50 s); the release APK's size against the previous one; the release APK still pairs |
| B4 | **The owner's eye test (owner)**: section 5's phase 5 checklist, now with «Mulo. TV» on Media3 against the TCL's player, the same 24p pan and the same 30p meadow | The point of B: no visible difference. If there is one, the MEMC toggle (B0) says whose it is |
| B5 | **Subtitles on Media3**: Kotlin forwards `onCues` text; the view draws it over the video with the TV's text style, under the controls; bitmap cues (PGS, VobSub) keep the fallback | Only if B0 found mpv shows them today. Until then the decision falls back on a selected text track, so nothing is lost. Tests: the cue mapping, pure; on the TCL an MKV with a forced Italian SRT track stays on Media3 and shows it |
| B6 | **The Fire TV (owner)**: section 5's phase 6 checklist on Media3: a DTS-only MKV falls back (the log line) and has sound; an AC-3 MKV stays on Media3; tunneled or not (`dumpsys SurfaceFlinger`, sideband); does Media3's own frame-rate call switch the HDMI mode or blank at open or at a seek; the XviD AVI's frame rate on Media3 (`dumpsys media.player` or the `DecoderCounters` log line: dropped frames) | Results in `fire_tv.md`. A 2 fps XviD (below) triggers the contingent rule |

### Risks, ranked

1. **Tunneling's vendor bugs fail silently.** A plane that stays black, A/V
   drifting, a seek that never ends: none of them is an error, so the
   fallback cannot catch them. B0 and B3 exist for this one TV; elsewhere
   it is the least-tested path in most stacks. Mitigation if a device shows
   it: tunneling off for every file (one parameter of the Kotlin holder),
   keeping Media3's cadence, which already measured clean.
2. **The controls over the hardware plane** (B0, by eye). If they do not
   blend, the whole UI over a playing video needs rethinking or B goes
   non-tunneled.
3. **A hardware decoder that plays badly without an error.** On a Fire TV
   the MediaCodec MPEG-4 decoder played XviD at 2 fps through mpv
   (2026-11-17, CLAUDE.md *The preview*); under Media3 an XviD goes to the
   same decoder, and slowness is not an error. *Contingent rule*, built only
   if B6 shows it: `decideMedia3` gains one more input, the dropped frames
   Media3 counts in the first seconds after the first `ready`, and falls
   back to mpv at the current position past a ratio — still a decision by
   trying, still no codec list.
4. **Two players to keep.** Two error models, two pins and upgrade
   reviews, a guard set that grows. The fallback keeps the second one rare,
   not absent.
5. **Subtitles and track choice drift from mpv's.** Default and forced
   flags, the audio language Media3 prefers (the system's) against mpv's
   (the file's default): parity is checked in B3 and B5, and the decision
   falls back where parity is not there yet.
6. **One TV measured.** The «plane decides the panel» behaviour is
   Realtek's. Elsewhere Media3's own frame-rate call (only if seamless) is
   the standard Android answer, and no worse than path A's vote.
7. **Memory**: Media3's default buffer (50 s, up to ~130 MB for video) on a
   TV with 1.5–2 GB. Measured in B3; lowered in the holder if it shows.

**Rollback**: one constructor argument, as path A's — the TV's
`bootstrap()` passes `MediaKitPreviewGateway(output:
PreviewVideoOutput.surface)` instead of `Media3PreviewGateway(…)`. The
package, the network config and the pins stay, harmless; nothing else in
the TV changes.

### The panel's rate after a fallback

Section 10: on the TCL the panel follows the last video on the plane and
keeps its rate after it. A file that falls back plays on mpv at whatever
that was: a 24p DivX 3 after a 25p file plays at 50 Hz, a 2 with a 3 every
~12 frames (section 9's numbers, path A's best at 50 Hz), instead of a 3:2
at 60. **Leave it.** The only lever is a vendor side effect — putting a
short clip at the right rate on the plane before mpv opens — which would
add an asset, a visible flash and a dependency on one TV's undocumented
behaviour, for the rare files Media3 refuses (on the TCL even the XviD
stays on Media3). Path A's vote stays on the mpv surface: it does nothing on
this TCL and is the right call on TVs with modes. The vendor note
(`android_tv.md`) records the behaviour, so a stutter on a fallback file is
not chased as a bug.

## 12. Path B built (2026-12-06)

Phases B0 (what an agent can measure), B1, B2 and B3 of section 11, built by
an agent the same evening, the owner away. Decisions taken within section 11
are listed below; **for the owner to confirm**, like sections 7 and 11. B4
(the eye test) and B6 (the Fire TV) are his.

### B0 — before the code

On the morning's prototype (copied to the scratchpad's `b0/protob`, one
Media3 1.9.2 player for the whole run, tunneling on), 50 `seekTo` about 3 s
apart alternating across the file, then 20 pause/play toggles 1.5 s apart:

| | `got.mkv` (DTS 5.1) | `got_aac.mkv` (AAC) |
|---|---|---|
| Seeks / toggles | 50 / 20, no player error | 50 / 20, no player error |
| Tunneled | yes, both tracks | yes, both tracks |
| Position after each seek | follows the target | follows the target |
| Seek to `READY` | 1.05–2.9 s, median 2.0 s | 1.06–2.9 s, median 1.9 s |
| Sideband layer | at every sample, to the end | at every sample |
| `VGIP`/s · panel | 47.8–48.0 · 60 Hz throughout | 47.7–48.0 · 60 Hz throughout |
| Dropped / skipped | 0 / 0 | 0 / 0 |
| `av-sync header not found` | 0 | 0 |

- Paused holds the position (+2–14 ms over 1.5 s); resumed advances
  ~1.49 s per 1.5 s. One AAC resume jumped +2.98 s in 1.5 s: decoder
  counters are not reliable under tunneling, so whether frames were skipped
  is for the eye (B4).
- DTS stayed on the HAL's offload output across every seek (one flush per
  seek, tunnel re-armed each time). AAC logged 225 AudioFlinger «pause
  because of UNDERRUN» lines in bursts at the seeks: most likely flush
  noise, not separated from a glitch — for the eye too.
- **Subtitles under mpv, as «Mulo. TV» plays today: none.** An MKV with an
  SRT track flagged default, and the same flagged forced, on a SurfaceView
  with `surfaceOutputSetup` and `mpvOptionsFor(matroska)`: mpv selects the
  track (`sid=1`, `sub-text` set) but `sub-visibility=no` — media_kit 1.2.6
  turns libass off and leaves drawing to media_kit_video's Flutter
  `SubtitleView`, inside `Video`, which the surface output does not build.
  So the TV shows no embedded subtitle today, on either output.
- Not done by an agent: the translucent bar over a tunneled video, and the
  MEMC toggle (section 10, 3) — both by eye, in B4. `screencap` cannot show a
  sideband plane.

Raw outputs: the scratchpad's `b0/` (`got_run.txt`, `aac_run.txt`,
`out/`, `sub_default.png`, `sub_forced.png`).

### Decisions taken while building

1. **A selected text track does not fall back.** Section 11's table fell back
   on one «until B5 draws them», so that nothing was lost; B0 says mpv on the
   TV draws none either, so the fallback would cost the plane and gain
   nothing. The row is gone from `decideMedia3`, and the bridge carries no
   text fact. B5 is a new feature now, not parity.
2. **The view is built only once Media3 keeps the file.** Section 11 relied
   on «prepared paused» to show nothing before the decision; but a
   non-tunneled Media3 renders its first frame while paused. Without a
   surface a tunneled decoder is not configured and a plain one decodes onto
   Media3's placeholder surface, so nothing reaches the screen until the
   decision; the cost is the platform view's creation after it.
3. **Media3 1.11.1**, not 1.9.2: section 11 says a newer stable if one is
   out. Its release notes (1.9.3–1.11.1) were read for what this design
   touches: an MKV whose tracks follow the clusters now seeks, AVI audio
   without keyframe flags no longer runs out of memory, a tunneling race on
   the audio session id fixed, unrecognised codec profiles now
   `NO_EXCEEDS_CAPABILITIES` (still «supported» to `isTypeSupported(…,
   true)`), Kotlin 2.2 required (the build has 2.4). B0's seek loop ran on
   1.9.2; B2 and B3 below ran on 1.11.1.
4. **`media3-database` is on the classpath** (`media3-exoplayer` brings it),
   so the TV's `strictly` pins are seven modules, not six.
5. **No NOTICE to carry.** None of the Media3 and Guava artifacts, nor their
   repositories, has one. `apps/shared/assets/licenses/` gains
   `texts/Apache-2.0.txt` and `media3/components.txt` (the modules, versions
   and sources, written for the folder), listed on the phone's licence page as
   «Media3 (TV build)» and «Guava (TV build)».
6. **`reducePlayback` and its signals are exported** by `amule_player`'s
   barrel: section 11 says the gateway publishes «through `reducePlayback`
   (the same reducer)», and another package cannot reach it otherwise. With
   `expectsVideo`, the only changes to `amule_player`'s Dart.
7. **After a fallback the gateway stays mpv**, later `open`s included (on the
   TV a gateway opens one file; «Riprendi» builds a new one, which tries
   Media3 again).
8. **The tracks are reported once the timeline is the file's own** (or at
   `READY`/`ENDED`): a placeholder timeline says «not seekable, no
   duration», and the fallback would have taken it for an MKV without cues
   (`tracksKnown`, JUnit). The selected video format's size is reported with
   them: tunneled, the decoder's output size may never come.
9. **The bridge is behind a seam** (`Media3Bridge`, with the platform view's
   widget), so the gateway's tests run on `FakeMedia3Bridge`;
   `Media3PreviewGateway(testBridge:)` is guarded like the other test-only
   parameters.
10. **Found while building: path A had the screensaver gap too.**
    media_kit_video holds the wakelock from its `Video` widget
    (`video_texture.dart`), which the surface output does not build: a file
    played by mpv on the TV — before B every file, under B the fallbacks —
    could end in the screensaver. Fixed after the review: `PlayerSurfaceHostApi.setKeepScreenOn(surfaceId, on)`
    (pigeon, regenerated), Kotlin sets it on the view owning that surface,
    the gateway sends it from `keepsScreenOnFor` (playing, no error) through
    `keepScreenOnCall` (once per change, again for a new surface).
11. **After the review** (an independent reviewer, the same evening):
    - Media3 starts only once its view has a surface: Kotlin reports
      `onSurfaceReady` (after Media3's own holder callback has the surface),
      and only then does Dart send `setPlaying`. Tunneled, the video
      renderer counts as ready without a codec, so a start at the decision
      would run the sound ahead of the picture, which then skips to a
      keyframe.
    - A `dispose` while `create` is in flight releases the player once
      created.
    - A `reloadAt` after `stop` opens the file again, as mpv's does, instead
      of leaving the opening state up for good.
    - Each fix has a fake-bridge or pure test, broken once and seen red.
    - Cosmetic, for the device run: the play/pause icon may show «paused» for
      one frame at the start (the state before `setPlaying` lands).

### What the guards and CLAUDE.md gained

As section 11 listed: *Stack* (the Media3 line, the fourth bridge),
*Architecture* (the package's tree), *The preview* (the «On the TV, Media3
first» bullet and the *Accepted risk* paragraph of section 11, verbatim), *The
TV app*, *Generated Code*, *Testing* (the suite, the JUnit suite through the
TV's Gradle project, nine suites in `coverage.sh`), *Layer Decision Rules*,
TECH-STACK (its guard reads the package's Gradle file) and the CI `kotlin` and
`checks` jobs. New guards in `apps/mulo/test/architecture_test.dart`, each
broken once and seen red: the package's imports and identity; Media3 the
TV's alone (dependencies, imports, the one builder, `androidx.media3` in its
Kotlin only); one progressive file over HTTP (the forbidden sources, the
cross-protocol redirect, the one module, the TV's seven `strictly` pins at the
package's version); the TV's cleartext to `127.0.0.1` only; `testBridge`; the
bridge's one caller; `testing.dart` out of production code; TECH-STACK. The
Dart and Kotlin decisions were each broken once too (the DivX-3-like and
DTS-like reports, a `409`, an error after `READY`, a stale request,
`playWhenReady`, the release before mpv, a stop during the fallback, no error
published, no view before the decision, unseekable; `409` retried, `503`
final, the screen on while paused, a placeholder timeline).

### Measured off the device

- **APK size**: «Mulo. TV»'s release APK with Media3 is 60.3 MB (28.4 MB
  download size). It was signed with a throwaway key, only to be measured.
  With R8's mapping, Media3 accounts for 0.70 MB of dex (`androidx.media3`,
  3,573 classes) and Guava for 0.05 MB. The plugin adds 13 KB. libmpv's
  native libraries are most of the rest.
- **Test files for B2**, made with ffmpeg in the scratchpad's `media/`:
  - `div3.avi`: `msmpeg4v3` with FourCC `DIV3`, and MP3.
  - `nocues.mkv`: `got_aac.mkv`'s first two minutes, with the Cues element
    and its SeekHead entry turned into Void elements by `brk3/strip_cues.py`,
    so the file keeps a duration but has no index.

### What the TCL showed (a quick run, the owner's request)

On 2026-12-06, about 15 minutes, as the owner asked. The final profile build
(Media3 1.11.1, every fix after the review) was installed over «Mulo. TV»
with `install -r`, keeping its data.

- **Pairing survived the update**: the paired Galaxy A15 was listed, and its
  files opened over the LAN. The network security config does not get in the
  way of the pinned TLS client.
- **«Il trono di spade» S1-07 (MKV, H.264, DTS) from the phone, on Media3**:
  - Media3 kept the file: the duration (57:47) came from its tracks, and no
    libmpv picture appeared.
  - The video was a sideband layer (`DEVICE`, source crop −1), `VGIP`
    47.7–48.2/s, `MEMC` 83/s, the panel at 60 Hz, before and after the seeks.
  - The audio went to the HAL's `OFFLOAD` output (not in standby).
  - The controls hid during playback; the play/pause button and the focused
    thumb showed over the plane in `screencap`.
  - Right-arrow taps on the focused bar jumped (1:34 → 1:49 in 4.5 s),
    and playback went on, still on the plane.
- **Home → «Riprendi», twice**: «Ho fermato la riproduzione…» and the button,
  then Media3 again on the plane (`VGIP` 48, 60 Hz). One process throughout
  (the same pid), and the crash buffer stayed empty.
- **From open to the first frame it took 18–26 s** over the LAN, each time
  (spinner at 0:00, then playing), the same delay section 9 noted for mpv.
  It lies in the proxy or the phone's upload, not in the player: still
  open.
- **The fallback**: the example app played `div3.avi` (served over `adb
  reverse`). Media3 does not extract a `DIV3` stream, so the file reached
  the player audio-only and fell back to mpv.
  - The picture is visible in `screencap`: a `CLIENT` layer, not the plane,
    with path A's `25.00fps ExactOrMultiple` vote on it.
  - The app used 30% CPU, which fits mpv's software decoding.
  - The fallback's log line did not show: `debugPrint` is not in the profile
    build's logcat on this TV.
- **Not checked by `adb`**:
  - whether picture and sound start together on a kept file — the plane is
    invisible to `screencap`; for the eye, in B4;
  - the play/pause icon flashing «paused» for one frame at the start (the
    review's item 4, cosmetic), for the same reason.

**Not run (owner asked for a quick run)**:
- the B0 loop on 1.11.1 (50 seeks, 20 pauses);
- `reloadAt` ×50;
- Home/«Riprendi» ×20 and Back ×20;
- «Interrompi» from the phone;
- the 30-minute screensaver check (on Media3 and on a fallback file);
- memory;
- the worst-case time to an error with the phone unreachable;
- the 23.976 and 25 fps clips, the XviD and the no-cues MKV in the example.

The prebuilt APKs and test files stay in the scratchpad (`brk3/apk/`,
`media/`).

The release APK pairing check cannot be run as written: the release key is
not on this Mac, and a release signed with another key cannot replace the
installed build without losing its data. Pairing was checked on the profile
build, which has the same network config.

### Media3's start buffer (2026-12-06, later)

The rebuffer after the first frame (`docs/vendor/android_lan_server.md`,
*The first frame on the TV*: first frame 4.8–6.0 s after OK, then 6–8 s
stalled, continuous from ~12–15 s) is removed by waiting for more media
before the start, the owner's choice: `Media3PlayerHolder` passes a
`DefaultLoadControl` with `bufferForPlaybackMs` 3 s (Media3's default is
1 s) for streaming; min and max buffer stay 50 s, after a rebuffer 2 s, all
in `PHONE_STREAM_BUFFER` (`Media3Decisions.kt`, pinned by JUnit, with the
bounds `DefaultLoadControl` asserts). Tunneling, the progressive source over
`DefaultHttpDataSource` and the retry policy are unchanged.

Measured on the TCL from the A15, S1-07, one open per value (the owner
allowed about ten minutes of TV time): **5 s** — first frame 15.7 s after OK,
no rebuffer; **3 s** — first frame 12.8 s, no rebuffer, the player 3.0 s
ahead one second in and further ahead after. 3 s is the smaller, and is
what ships. Not measured: a second open per value, values below 3 s (2 s
might still rebuffer, or not), and the Fire TV.

### B4 — the owner's eye test

**Passed on 2026-12-06.** The owner watched «Mulo. TV» on this build on the
TCL and confirmed it: «adesso la riproduzione è perfetta». The path B branch
was merged into `main` the same day. B6 (the Fire TV) is still his.
