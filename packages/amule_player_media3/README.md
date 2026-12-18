# amule_player_media3

An [amule_player](../amule_player) `PreviewPlayerGateway` over Android's
[Media3](https://github.com/androidx/media) (ExoPlayer), **tunneled** where the
device allows, which hands a file Media3 refuses to another gateway — mpv,
through amule_player's `MediaKitPreviewGateway`.

Written for Android TV: on a TV whose video plane follows the content (a TCL
Google TV measured it), only a tunneled video reaches that plane, and with it
the TV's own frame-rate handling — a 24p film plays as the TV's own player
plays it. In the app [Mulo.](https://github.com/fedehsq/mulo/blob/main/README.md)
it plays a paired phone's finished files on «Mulo. TV».

What it does:

- Every file is tried on Media3 first, prepared paused. Media3 keeps it if it
  found a playable video track (for a video), a playable audio track, and can
  seek; otherwise — or on a parsing, decoding or audio-track error before the
  first frame — the file is opened again, once, with the fallback gateway, at
  the last requested position. The decision is by trying, never by a list of
  codecs: a DivX 3 AVI Media3 does not extract, a DTS track a device can
  neither decode nor pass through, an MKV without cues all fall back.
- Nothing flashes before the decision: the view is built only once Media3
  keeps the file, and the published state stays the opening one until the
  player that keeps it says otherwise.
- The state goes through amule_player's `reducePlayback`, so the UI behaves
  as with mpv. A `reloadAt` is a `seekTo`.
- One progressive file over HTTP and nothing else: a `ProgressiveMediaSource`
  over `DefaultHttpDataSource`, no `DefaultDataSource` or
  `DefaultMediaSourceFactory`, no streaming modules, no cross-protocol
  redirect. HTTP statuses are final but `503`, retried after its
  `Retry-After`.
- The screen stays on while playing; the picture sits in a box of the video's
  aspect ratio.

## Install

The packages are not on pub.dev: they are taken from this repository, with a
git dependency (pin a commit with `ref:` for a reproducible build).

```yaml
dependencies:
  amule_player:
    git:
      url: https://github.com/fedehsq/mulo
      path: packages/amule_player
  amule_player_media3:
    git:
      url: https://github.com/fedehsq/mulo
      path: packages/amule_player_media3
```

The plugin declares `androidx.media3:media3-exoplayer` with a plain version.
Media3 parses files in your process: pin the exact version in the app, on
every `androidx.media3` module of the release classpath, with `strictly`:

```kotlin
dependencies {
    constraints {
        implementation("androidx.media3:media3-exoplayer") { version { strictly("1.11.1") } }
        // … and -common, -container, -database, -datasource, -decoder, -extractor
    }
}
```

Media3 asks the platform before a plain-HTTP request: allow cleartext to the
loopback only, with a network security config the manifest names
(`android:networkSecurityConfig`):

```xml
<network-security-config>
    <base-config cleartextTrafficPermitted="false"/>
    <domain-config cleartextTrafficPermitted="true">
        <domain includeSubdomains="false">127.0.0.1</domain>
    </domain-config>
</network-security-config>
```

## Usage

```dart
await initializePreviewPlayer(); // amule_player's: the fallback is mpv

final player = Media3PreviewGateway(
  fallback: () => MediaKitPreviewGateway(output: PreviewVideoOutput.surface),
  onFallback: (reason) => log('Playing with mpv: $reason'),
);
await player.open(url, format: PreviewFormat.matroska, expectsVideo: true);
```

Then use it as any `PreviewPlayerGateway`, with `PreviewPlayerView`. A
runnable sample is in [example/](example). `package:amule_player_media3/testing.dart`
has `FakeMedia3Bridge`, which `Media3PreviewGateway(testBridge:)` takes in
tests.

Subtitles are not drawn (nor are they by mpv on a surface).
