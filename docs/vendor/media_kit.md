# media_kit: libmpv with FFmpeg inside

The «Anteprima» player is `media_kit` 1.2.6, `media_kit_video` 2.0.1 and
`media_kit_libs_video` 1.0.7, whose native libraries come from
`media_kit_libs_android_video` 1.3.8 and `media_kit_libs_macos_video` 1.1.4 —
all pinned exactly by the app's `pubspec.yaml` (guarded). Only
`packages/amule_player/lib/src/gateway/` imports it. The declared contract is
media_kit's README and API docs; here is what was found out by playing files
that are still downloading, from the loopback server of
`packages/amule_engine/lib/src/services/preview_stream_server.dart`, and what
the code holds in place.

Two setups were tried. The playback behaviour (ranges, holds, seeks, the parts
each container needs) was measured with mpv 0.42 + FFmpeg against a real
aMule 3.2.0 download. The security findings were tried on media_kit's own
libmpv (mpv 0.36 + FFmpeg 6.0), the one the app ships.

## Reading a file with holes

- A request whose range **starts** in a part that is not on disk gets `416`
  at once, and mpv takes it as the end of what can be read: it gives up on an
  AVI's `idx1` or an MP4's trailing atoms and plays what is there.
- A response that **runs into** a gap must be held open until the part
  arrives. Closing it early makes mpv retry the range and then stop for good.
- mpv's own `network-timeout`, as media_kit sets it, is 5 s: with a held read
  that is a dropped connection. `mpvOptionsFor` raises it to 600 s.
- While a read is held mpv cannot seek, **not even to data that is already
  there**. A seek is therefore a
  reload at a time — `Player.open(Media(url, start:))` — never a `seek`. In
  media_kit 1.2.6 `open` does a `stop` (which also breaks the held read) and
  then loads the file, and its `on_load` hook applies `start` to that file
  only. A hand-written `loadfile … replace` would do the same to mpv but leave
  media_kit's own playlist and `playing`/`buffering` flags out of step.
- `open` always restarts playing: opened paused, `buffering` stays true and the
  wait never ends.
- Which parts each container needs before mpv starts (MKV, WebM and MP3 part 0;
  AVI part 0 and the last; MP4 part 0 and, with `moov` at the end, from
  `moov`'s part on) is in `preview_readiness.dart`, measured the same way.
- An MP4 "faststart" file with a `free` atom at the end makes lavf read up to
  the end before starting, so a missing part stops it: `fflags=+ignidx` avoids
  it. A VBR MP3 seeks to the wrong place without its Xing TOC: `usetoc=1`.

## Errors are log lines, and most are not fatal

- media_kit 1.2.6 has no "playback failed" event. `Player.stream.error`
  (`NativePlayer`, `real.dart`) is every mpv log line at level `error` whose
  prefix is `file`, `vd`, `ad`, `cplayer` or `stream`, plus `ffmpeg` lines
  starting with `tcp:`. Many of them leave the video playing: a hardware
  decoder that fails to set up and falls back to software, "error while
  decoding" on a damaged frame of a partial file, or the `tcp:` error of a
  held read that a reload breaks.
- Published as they came, they put «Non riesco a riprodurre il file» over a
  video that kept playing, until the next reload (reported on the Galaxy A15,
  2026-11-18). So `reducePlayback` keeps such an error pending and publishes
  it only after 3 s without progress (`errorConfirmDelay`, timed by
  `ErrorConfirmation` in the gateway); progress — the position moving on by
  `waitingClearsAfter`, or the first frame of an opening — drops it, pending
  or already shown. A failed `loadPreview` is fatal: shown at once, cleared
  only by the next `open` or `reloadAt`.
- The opening's read-ahead (up to `demuxer-max-bytes`, 32 MiB) reaches the
  gap after the requested point within milliseconds, while the first frame
  takes hundreds of milliseconds on Android: the preview server holds that
  read before anything is shown. `PreviewPlayback.opening` says the first
  frame has not come yet, and the app's «non ancora arrivato» hint waits for
  it (`showsMissingPartHint`).
- **Not seen on a device yet.** On 2026-11-18 the Galaxy A15 (Android 14) had
  no download a preview could open: the only partial one with data was an MKV
  without part 0, receiving nothing, and the route refuses completed files
  (`GET /downloads/{hash}` is `404` for them). Both diagnoses above come from
  reading media_kit's and our code. The one `error`-level line logged while
  opening that screen was `media_kit: property not found _setProperty(osc,
  1)`, whose prefix media_kit does not forward to `stream.error`. The held
  read is now logged at debug level (`Anteprima: lettura tenuta alla parte
  N`, `PreviewSession`), to compare with the first frame next time.

## The defaults are made for streaming

- media_kit sets `demuxer-lavf-o` on its own (`NativePlayer._create`):
  `seg_max_retry=5`, `strict=experimental`, `allowed_extensions=ALL` and a
  `protocol_whitelist` with `file`, `https`, `udp`, `rtp`, `tls`, `data`,
  `crypto`. With those, an HLS playlist named `.mkv` made FFmpeg open
  `file:///etc/hosts`.
- Setting `demuxer-lavf-o` replaces that whole list. `mpvOptionsFor` keeps
  `strict=experimental` (dropping it could stop a file that opens today) and
  sets `protocol_whitelist=[http,tcp]`; `allowed_extensions` falls back to
  FFmpeg's restricted list.
- The whitelist alone still lets an `http:` URL to another host through: a
  playlist, MKV ordered chapters or a MOV `dref` would make the player fetch
  it. `access-references=no` stops mpv following any reference. With both, the
  hostile playlist opens nothing, and MP4, MKV, WebM, AVI and MP3 still play.
- `NativePlayer.setProperty` does not report whether mpv accepted the value: a
  rejected one would silently leave media_kit's defaults in place. The gateway
  reads `access-references` and `demuxer-lavf-o` back after setting them
  (`mpvOptionsApplied`) and refuses to open the file when they did not take.
  mpv rewrites the list in its own form (the square brackets may go), so the
  check is on meaning — no `file` protocol, no `allowed_extensions=ALL`, a
  whitelist present — not on the exact text.
- `Player.open` does not hand the URL to mpv: it writes it into a temporary
  playlist file and loads that with `loadlist`, and mpv reads a playlist only
  when references are allowed. With `access-references=no` in force every
  preview failed with "Unable to load playlist" (found on macOS, 2026-11-14:
  the measurements above had been taken with mpv's own `loadfile`). The
  gateway therefore sets `access-references=yes` right before `open`, for
  media_kit's own playlist — which holds our loopback URL and nothing else —
  and puts it back to `no` in an `on_load` hook (`NativePlayer.onLoadHooks`),
  which mpv runs before it opens the file's demuxer. Tried on media_kit's
  libmpv: a `loadlist` read with `yes`, then `no` set in `on_load`, plays a
  real file and still refuses the hostile HLS playlist ("Not opening … due to
  --access-references=no").

## Hardware decoding on a Fire TV: MPEG-4 Part 2 goes to software

Tried on 2026-11-17 on a Fire TV Stick 4K (AFTKM, Fire OS 8.1.8.5 = Android
11, 32-bit userspace, MediaTek MT8696, PowerVR GE9215), «Mulo. TV» as a
profile build, media_kit 1.2.6 / media_kit_video 2.0.1 /
media_kit_libs_android_video 1.3.8. The file: an XviD AVI (MPEG-4 Part 2,
624x352, 25 fps, MP3 audio), streamed from a paired phone. The same file
played perfectly in the macOS app.

- **Symptom**: the picture stuttered at a couple of frames a second, the
  position stayed at `0:00`, audio ran on. Not the network (mpv's demuxer
  cache held 100 s) and not the CPU (the app at ~3%). logcat's
  `MediaCodecLogger` printed `updatePTSTime Possible seek found! last pts:X
  cur pts:0` every second or two, and a decoder bitrate of 8–222 Kbps.
- **Cause**: media_kit on Android sets `hwdec=auto-safe` and
  `hwdec-codecs=h264,hevc,mpeg4,mpeg2video,vp8,vp9,av1` — `mpeg4` included,
  which mpv's own default list leaves out. mpv picked
  `mpeg4_mediacodec` (`OMX.MTK.VIDEO.DECODER.MPEG4`, mediacodec-copy). An
  AVI carries no PTS (XviD's packed B-frames), and FFmpeg's MediaCodec
  wrapper warned `Input packet is missing PTS` and sent 0; the decoder gave
  frames back with timestamps going backwards, mpv logged `Invalid video
  timestamp: 0.080000 -> -0.040000` for each, then `Audio/Video
  desynchronisation detected!`. Measured with mpv's properties every 5 s:
  `time-pos` stuck at `-0.04`, `avsync` growing by ~5 s every 5 s,
  `estimated-vf-fps` 4.3 falling to 1.5.
- **Not the cause**: media_kit_video's surface listener (`widListener`, a
  `seek` on every surface change) ran once, at the first frame, as it should.
- **What fixed it**: `hwdec-codecs` set to mpv's own default list,
  `h264,vc1,hevc,vp8,vp9,av1,prores` (read from the libmpv media_kit ships,
  mpv 0.36.0, in both the Android `libmpv.so` and the macOS framework):
  `mpvDefaultHardwareDecodedCodecs`, set by `mpvOptionsFor` with the other
  options before each load, on every platform. mpv then decodes MPEG-4
  Part 2 in software: `time-pos` advancing 5 s every 5 s, `avsync`
  ~0.00003, `estimated-vf-fps` 25, `frame-drop-count` 0, no `Possible
  seek`, the app at 40–80% of one core (of four). D-pad seeks (±10 s steps)
  reload at the new time as on the desktop. H.264/HEVC/AV1 stay in hardware.
- **Why every platform**: on the desktop media_kit sets no `hwdec-codecs`,
  so the list is already mpv's and nothing changes. On Android it drops
  `mpeg4` and `mpeg2video` (both cheap in software) and adds `vc1` and
  `prores`, which `hwdec=auto-safe` (then; see below) leaves to software
  where MediaCodec has no decoder for them. The phone app's Android preview
  goes through the same media_kit path, so it gets the same fix without
  asking the platform.
  Our list lands after media_kit's only because `setProperty` waits for the
  `VideoController` to be initialised (`waitForInitialization: true`, the
  default), and media_kit sets its own list during that initialisation.
- **Also tried**: keeping the hardware decoder and adding `fflags=+genpts`
  to `demuxer-lavf-o` also played at 25 fps with the same CPU. Not taken:
  it touches the option that holds the security whitelist, applies to every
  AVI whatever its codec, and leaves B-frame ordering to a MediaCodec
  wrapper that already lost the timestamps once.
- **Not tried**: an XviD AVI previewed on an Android phone, and the Windows
  libmpv's default list (not in the local cache; media_kit's Windows build
  is the same mpv generation).

## Hardware decoding on a TCL Google TV: no copy back to memory

Tried on 2026-12-06 on a TCL Google TV (Android 11, 32-bit userspace,
Realtek rtd288o, Mali-G31, a 60 Hz 1080p panel), with media_kit's libmpv
(`mpv v0.36.0-549`), through `packages/amule_player/example` as a profile
build playing a local HTTP URL, so the network was out of the picture. The
files: Big Buck Bunny (H.264 High, 1920x1080, 30 fps, 3.5 Mbit/s, MP4) and
a Game of Thrones episode (H.264 High, 1280x720, 23.976 fps, MKV, DTS).
Both juddered all the way through, with no pause and no buffering, when
played from the phone in «Mulo. TV».

- **Cause**: media_kit on Android sets `hwdec=auto-safe`, and with `vo=gpu`
  mpv picks `mediacodec-copy`: each frame goes back to memory through the
  vendor's codec service and is uploaded again. Here the `media.codec`
  process sat at 85–87% of a core and the decoder delivered about 18 frames
  a second, whatever the resolution. mpv's properties, sampled every 5 s:
  BBB `frame-drop-count` +7 a second (about 420 a minute) with `time-pos`
  advancing 1.9 s every 5 s; GoT +16 a second (about 950 a minute). The
  demuxer cache held 60 s: not the network. (The Fire TV Stick 4K's copy is
  cheap enough, so it never showed.)
- **Software** (`hwdec=no`) is worse: BBB at 300% CPU, +24 dropped a second.
- **`hwdec=mediacodec` with `vo=mediacodec_embed`** (zero copy, the video
  on the surface): BBB with 0 dropped frames, `media.codec` at 10%. Not
  taken: a codec decoded in software (an XviD AVI) shows a black picture,
  because that VO draws only MediaCodec frames.
- **`hwdec=mediacodec` with media_kit's `vo=gpu`** (libmpv's AImageReader
  interop, zero copy): BBB and GoT with no frame dropped after the start
  (10 and 2 at the opening, none in the following minute), `media.codec`
  at 10–11%, the app at 70–80% of one core of four. An XviD AVI falls back
  to software as before (`hwdec-current=no`, 1 frame dropped). Taken:
  `mpvOptionsFor` sets `hwdec=mediacodec,auto` (`mpvHardwareDecoders`)
  before every load. Set as a property at load time it wins over
  media_kit's, for the same reason as `hwdec-codecs`.
- **On the desktop** mpv skips `mediacodec`, which does not exist there, and
  `auto` is media_kit's own default: on macOS the same file still decodes
  with `videotoolbox`, 0 dropped frames (tried the same day).
- **Not tried yet**: the change on the phone app (Galaxy A15), on the Fire TV,
  and through «Mulo. TV» playing from the phone with the fix installed
  (installed at the end of the session, not yet watched); Windows (where
  `auto` is unchanged); HEVC and AV1 files. 23.976 fps on the 60 Hz panel: see the next
  section.
- **Open risks**, not tried either:
  - The TV's `minSdk` is 25, and AImageReader needs API 26: on Fire OS 6
    `mediacodec` is expected to fail over to `auto`.
  - Rotation, HDR and 10-bit HEVC through the zero-copy GL path.
  - Repeated seeks: each `reloadAt` re-creates the decoder and its
    AImageReader.
  - Android emulators: our `hwdec` overrides the `hwdec=no` media_kit forces
    there.

## 24p on the TCL's 60 Hz panel: an irregular cadence, and no mpv option fixes it

Measured on 2026-12-06 on the same TCL and the same profile build of the
example, after the `hwdec` fix, with the Game of Thrones episode (720p,
23.976 fps, DTS). The person still saw some judder on it, while Big Buck
Bunny (30 fps) looked smooth, and every other streaming app on the TV
plays 24p smoothly.

- **The panel has one mode**: `dumpsys display` lists only 1920×1080 at
  60 Hz. *Corrected on 2026-12-06, later the same day*: that is not the
  rate the TV composes at. SurfaceFlinger's `VSYNC period` is 20 ms
  (50 Hz) on the launcher and through this playback, and it moves to 60 Hz
  only when a `SurfaceView` layer votes a frame rate
  (`Surface.setFrameRate`); the same vote on Flutter's own surface leaves
  it at 50 Hz. So the hint does have something to change, but only from a
  real surface — see `docs/plans/tv_video_plane.md`. *Corrected again on
  2026-12-06, in the afternoon*: the same vote, from «Mulo. TV» and from
  the morning's prototype reinstalled, left it at 50 Hz; the measured gain
  of the SurfaceView is the 50 Hz one (the plan, section 9), and what moved
  the composer in the morning is not known.
- **Not a drop, not the audio**: 0 frames dropped after the start,
  `vo-delayed-frame-count` 0, `avsync` within 0.3 ms. The DTS track is
  decoded by mpv in software (`audio-codec-name=dts`), `audioserver` at
  about 10% of a core.
- **The cadence is irregular.** `dumpsys SurfaceFlinger --latency` on the
  app's Flutter layer gives the time each frame reached the screen.
  23.976 fps on 60 Hz is a clean 3:2 pulldown when frames alternate 2 and 3
  vsyncs (every adjacent pair sums to 5). Ours do it only 58–64% of the
  time, with runs like `2222`, `333` and single-vsync frames (`113`): the
  frames come out of mpv's GL swap into the Flutter texture and are picked
  up at whatever vsync Flutter composes next. That is the judder.
  *Corrected on 2026-12-06*: those percentages divided 20 ms intervals by
  16.7 ms, so they do not measure it — at 50 Hz a 3:2 pulldown cannot
  happen at all (the best is 2 vsyncs a frame with a 3 every ~12 frames).
  Measured again in vsyncs of 20 ms: 14–19 single-vsync and 25–30
  triple-vsync intervals in 127 frames, against an ideal of 0 and ~11.
  The judder is real; the cause stands (the Flutter texture), plus the
  50 Hz composition. The same applies to the 61–66% of the
  `mediacodec_embed` bullet below.
- **`video-sync=display-resample` is worse**: mpv does not know the display
  rate here (`display-fps` empty: it renders into a SurfaceTexture, not a
  window), so it needs `override-display-fps=60` — which was wrong, the
  composer ran at 50 Hz (see the correction above) — and then its vsync
  timing is meaningless — `vsync-jitter` 0.8 (normal is under 0.05),
  about 25 mistimed and 28 delayed frames a second, `avsync` drifting to
  −0.25 s, and the app at 140% CPU against 70%. With
  `interpolation=yes`, `tscale=oversample`: jitter 0.68, about 16 mistimed
  a second, 4 more frames dropped. `linear` and `mitchell` were not tried:
  they rely on the same broken vsync timing and cost more.
- **`vo=mediacodec_embed`** (set through `VideoControllerConfiguration`;
  set as a property before the surface exists it aborts in
  `vo_mediacodec_embed.c:40`, `WinID` 0): 0 dropped, app at 61%, but the
  cadence is the same, 61–66% clean pairs. In media_kit the embed path
  still renders into a Flutter `SurfaceTexture`, composited as UI.
- **What the native players do**: the TCL's own media player, on the same
  file, shows its video as a `SIDEBAND` layer in SurfaceFlinger — the
  Realtek hardware video plane, paced by the video pipeline. No mpv option
  reaches that plane from a Flutter texture.

Decision: no option changed. The remaining judder is a known limit of
drawing video through a Flutter texture on this TV. The way out would be a
real video surface — MediaCodec output on an Android `SurfaceView` (a
platform view), or a native player for the files MediaCodec decodes — a
design change, not an mpv option.
Both were prototyped and measured on 2026-12-06: `docs/plans/tv_video_plane.md`.

## Native libraries

- **Android**: `media_kit_libs_android_video` downloads its libmpv jars from
  GitHub into its own build folder at Gradle *configuration* time, checked by
  MD5 — which catches a corrupted download, not a substituted one.
- **macOS**: `pod install` runs `media_kit_libs_macos_video`'s `make`, which
  downloads the libmpv xcframeworks into the pub cache, checked by SHA-256. The
  plugins have no Swift Package Manager support, so macOS builds go through
  CocoaPods.
