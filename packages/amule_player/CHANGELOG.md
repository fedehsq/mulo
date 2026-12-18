# Changelog

## 0.1.0

First version.

- `PreviewPlayerGateway`, and `MediaKitPreviewGateway` over media_kit
  (compatible version ranges; the app pins the exact versions). A seek is a
  reload at a time, never an mpv `seek`. `open` and `reloadAt` never throw:
  a failure arrives as `PreviewPlayback.error`. A load superseded by a newer
  `open`, `reloadAt`, `stop` or `dispose` opens nothing.
- Restricted mpv/FFmpeg options: `protocol_whitelist=[http,tcp]`, FFmpeg's
  restricted extension list and `access-references=no`, read back before
  every open (`mpvOptionsApplied`); a file does not open when they are not
  in force.
- `PreviewPlayerView` and `PreviewRangeBar`: a seek bar that seeks only
  inside the parts on disk (`snapToAvailable`), texts through
  `PreviewPlayerLabels` and colours and measures through
  `PreviewPlayerStyle`, a player error shown with
  `PreviewPlayerLabels.error`.
- Keyboard and remote: a focusable bar with a focused thumb, seek steps that
  accelerate while a key is held and are coalesced into one reload, and
  play/pause from any control.
- `PreviewPlayerStyle.controlsScrim`: the controls over the video, hiding
  during playback.
- A non-fatal mpv error counts only after 3 s without progress.
- `open(expectsVideo:)`: whether the file is a video, for a gateway that can
  refuse one (`amule_player_media3`); ignored by mpv.
- `reducePlayback` and its signals exported, so that a gateway over another
  player publishes through the same rules.
- `FakePreviewPlayerGateway` in `testing.dart`.
