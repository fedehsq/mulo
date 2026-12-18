# Changelog

## 0.1.0

First version.

- `Media3PreviewGateway`: a `PreviewPlayerGateway` over Media3's ExoPlayer,
  tunneled where the device allows, on a `SurfaceView` platform view.
- The fallback, decided by trying: a missing or undecodable video track (for
  a video), audio track, an unseekable file, or a parsing, decoding or
  audio-track error before the first frame opens the file with the fallback
  gateway at the last requested position. Nothing is shown before the
  decision.
- One progressive file over HTTP; HTTP statuses final but `503`.
- `FakeMedia3Bridge` in `testing.dart`.
