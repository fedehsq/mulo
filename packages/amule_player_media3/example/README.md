# amule_player_media3 example

Plays a media file served over plain HTTP on the loopback with Media3, falling
back to mpv for a file Media3 refuses, in amule_player's `PreviewPlayerView`.

Serve a folder with a video in it and forward the port to the device:

```sh
python3 -m http.server 8080
adb reverse tcp:8080 tcp:8080
```

The example ships no platform folders. Create the Android one, give it
`INTERNET` in the main manifest and the cleartext-to-loopback network
security config of the package's README, then run it:

```sh
flutter create --platforms=android .
flutter run --dart-define=PREVIEW_URL=http://127.0.0.1:8080/<file>
```

`--dart-define=PREVIEW_PLAYER=mpv` plays with mpv on a `SurfaceView` alone,
to compare. The log says when a file falls back (`Playing with mpv: …`).

Inside the repository the example is a member of the root pub workspace
(`resolution: workspace`); copied elsewhere, drop that line from its
`pubspec.yaml`.
