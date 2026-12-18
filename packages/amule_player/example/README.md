# amule_player example

Plays a media file served over plain HTTP on the loopback with
`PreviewPlayerView`. The player only opens `http` URLs — no `file:`, no
`https` — so serve a folder with a video in it:

```sh
python3 -m http.server 8080
```

The example ships no platform folders. Create them once, then run it:

```sh
flutter create --platforms=android,macos .
flutter run -d macos --dart-define=PREVIEW_URL=http://127.0.0.1:8080/<file>
```

On Android, `--dart-define=PREVIEW_OUTPUT=surface` draws the video on a
`SurfaceView` (with the content's frame rate voted on it) instead of a
texture — the output a TV wants.

On macOS a sandboxed app needs `com.apple.security.network.client` in its
entitlements to reach the server.

Inside the repository the example is a member of the root pub workspace
(`resolution: workspace`); copied elsewhere, drop that line from its
`pubspec.yaml`.
