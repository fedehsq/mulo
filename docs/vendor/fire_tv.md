# Fire TV: «Mulo. TV» on the owner's stick

«Mulo. TV» (`apps/tv`) is built for Fire TV and Android TV. What was tried on
the owner's device on 2026-11-17, and what was seen. Its plan is
`docs/plans/tv_app.md`; how the app is built is in `CLAUDE.md`, *The TV app*.

## The device

- **Amazon Fire TV Stick 4K**, model `AFTKM`.
- **Fire OS 8.1.8.5**, which is Android 11, API 30. Android-based, not
  Vega OS: an APK installs and runs.
- SoC **MediaTek MT8696**. The userspace is 32-bit: the only ABI it reports
  is `armeabi-v7a`. An arm64-only APK (the phone app's) would not install.
- Hardware decoders for AVC, HEVC and AV1.

## Install, pair, play

The universal APK (`armeabi-v7a` and `arm64-v8a`, `disable-abi-filtering`)
installs by `adb` sideload. It pairs with a Pixel phone by QR, lists the
phone's finished files and plays them over home sharing.

**Debug builds are very slow on the stick.** Judge playback on a
`--profile` build, never on a debug one.

## XviD AVIs played at about 2 fps

An XviD (MPEG-4 Part 2) AVI stuttered at a couple of frames a second.
media_kit's Android `hwdec-codecs` list adds `mpeg4`, which mpv's own default
leaves out, so the MediaTek MediaCodec decoder got packets without PTS and
gave frames back with timestamps going backwards. Fixed in `b10fb0f`: mpv's
own default `hwdec-codecs` on every platform (`mpvDefaultHardwareDecodedCodecs`);
in software those files play at 25 fps. The measurements are in
[media_kit.md](media_kit.md), *Hardware decoding on a Fire TV*; the rule is in
`CLAUDE.md`, *The preview*.

## Launcher art

- Fire OS shows a sideloaded app by its **legacy launcher icon**, scaled up on
  a grey 16:9 card. A rounded tile with transparent corners read as a small
  tile on grey, which is why the TV's icon is the tile's gradient full-bleed
  (`CLAUDE.md`, *Theme*, the launcher icon).
- Android TV and the Amazon Appstore use the 320×180 banner
  (`tv_banner.png`, xhdpi).
- Fire OS may cache launcher art until a reboot. Whether the new banner shows
  after a reboot is not confirmed yet.

## The remote

The centre key arrives as `ActivateIntent` (Flutter's default binding); back
is the system's back. The player's own keys are as `CLAUDE.md`, *The TV app*,
describes.

## Open

- `minSdk 25` (Fire OS 6) is kept on purpose, so older Fire TVs are not left
  out (decided 2026-11-27), but nothing below API 30 has been tried.
- Not tried yet: HEVC 1080p and 4K playback; Home during playback on the
  device; the remote's media keys; A/V sync judged by eye; a long-held arrow
  seek, on the projector; mDNS rediscovery of a phone that changed address.
- The banner after a reboot (above).
