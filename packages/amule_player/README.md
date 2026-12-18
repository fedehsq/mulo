# amule_player

Preview an audio or video file **while it is still downloading**: a player
over [media_kit](https://github.com/media-kit/media-kit) (libmpv with FFmpeg)
behind a small gateway interface, and a widget whose seek bar shows which parts
of the file are already on disk and seeks only inside them.

It is a preview — enough to tell whether a file is the right one — not
streaming. It knows nothing about aMule or any app: it plays a URL, and the
caller says which ranges of the file are available. In the app
[Mulo.](https://github.com/fedehsq/mulo/blob/main/README.md) the URL comes from `amule_engine`'s loopback preview
server, which answers `416` for a range that starts in a missing part and
holds a read that runs into one until the part arrives — or from
`amule_lan`'s loopback proxy, for a finished file on a paired phone. There
the phone may stop the playback (`409 playback_stopped`): the proxy, not the
player, recognises it, and the app stops the player.

What is inside:

- `PreviewPlayerGateway`: `open(url, format:, start:, expectsVideo:)`, `reloadAt(position)`,
  `playOrPause()`, `stop()`, `buildVideo(context)`, `dispose()`, and a
  `playback` listenable. A seek is a reload at a time, never an mpv `seek`:
  while a read is held mpv cannot seek, not even to data that is there.
- `MediaKitPreviewGateway`: the real one. Its mpv options replace media_kit's
  streaming defaults with `protocol_whitelist=[http,tcp]`, FFmpeg's restricted
  extension list and `access-references=no`, so a hostile file cannot make the
  player open a local file or another host.
- `PreviewPlayerView`, `PreviewRangeBar`: the video, the controls and the
  bar. Texts come in through `PreviewPlayerLabels`, colours and measures
  through `PreviewPlayerStyle` — the widget hard-codes neither.
- Keyboard and remote: the bar takes focus when it can seek, shown by a
  larger thumb in its own colour (`PreviewPlayerStyle.focusedThumb`,
  `focusedThumbRadius`) rather than a ring. Left/right (and the media
  rewind/fast-forward keys) step by the view's `seekStep` (10 s by default),
  accelerating while a key is held (3×, 6×, 12×); OK, Enter, Space or the
  media play/pause key play and pause from any control. Steps are coalesced:
  one reload goes out when the keys have been quiet for 600 ms, snapped into
  a part on disk, instead of one per key repeat.
- `PreviewPlayerStyle.controlsScrim`, opt-in: the video fills the view and
  the controls sit over its bottom on a gradient to that colour, hiding
  after 4 s of playback without a key (they stay while paused, waiting or
  failed); a key brings them back. Null keeps the controls below the video.
- Errors: a load that fails is shown at once (`PreviewPlayerLabels.error`);
  an error mpv logs while playing counts only after 3 s without progress,
  and is dropped when frames move again — media_kit reports log lines after
  which the video plays on.
- `PreviewFormat` (`matroska`, `mp4`, `mp3`, `avi`, `other`), `PreviewRange`
  (fractions of the whole file, `0..1`), `PreviewPlayback`.

## Install

The packages are not on pub.dev: they are taken from this repository, with a
git dependency (pin a commit with `ref:` for a reproducible build).

```yaml
dependencies:
  amule_player:
    git:
      url: https://github.com/fedehsq/mulo
      path: packages/amule_player
```

A runnable sample is in [example/](example).

## Usage

```dart
import 'package:amule_player/amule_player.dart';
import 'package:material_ui/material_ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializePreviewPlayer(); // once, before building any player
  runApp(const MaterialApp(home: PreviewPage()));
}

class PreviewPage extends StatefulWidget {
  const PreviewPage({super.key});

  @override
  State<PreviewPage> createState() => _PreviewPageState();
}

class _PreviewPageState extends State<PreviewPage> {
  final _player = MediaKitPreviewGateway();

  @override
  void initState() {
    super.initState();
    _player.open(
      Uri.parse('http://127.0.0.1:8080/movie.mkv'),
      format: PreviewFormat.matroska,
    );
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: PreviewPlayerView(
      gateway: _player,
      // The parts already downloaded, as fractions of the file.
      available: const [
        PreviewRange(start: 0, end: 0.4),
        PreviewRange(start: 0.9, end: 1),
      ],
      labels: PreviewPlayerLabels(
        play: 'Play',
        pause: 'Pause',
        waiting: 'Waiting for the next part…',
        seekBar: 'Position',
        error: "Can't play this file",
        formatTime: (d) => '${d.inMinutes}:'
            '${(d.inSeconds % 60).toString().padLeft(2, '0')}',
      ),
      style: const PreviewPlayerStyle(
        background: Colors.black,
        foreground: Colors.white,
        unavailableTrack: Colors.white24,
        availableTrack: Colors.white54,
        played: Colors.cyan,
        thumb: Colors.cyan,
        waitingIndicator: Colors.white,
        focusedThumb: Colors.white,
        barHeight: 4,
        thumbRadius: 7,
        focusedThumbRadius: 11,
        controlsPadding: EdgeInsets.all(12),
        gap: 8,
        iconSize: 28,
        minTapTarget: 48,
        timeTextStyle: TextStyle(color: Colors.white),
        errorTextStyle: TextStyle(color: Colors.white),
      ),
    ),
  );
}
```

`package:amule_player/testing.dart` has `FakePreviewPlayerGateway` for tests.

## Platform notes

The native libraries come from `media_kit_libs_video`: a `.so` set per ABI
on Android (`arm64-v8a`, `armeabi-v7a`, `x86`, `x86_64`; the app's
`abiFilters` choose which ship), xcframeworks on macOS (integrated through
CocoaPods — media_kit has no Swift Package Manager support), DLLs next to the
executable on Windows. FFmpeg decodes untrusted media inside the
app's process, so **pin the media_kit packages to exact versions in your app**
(`media_kit`, `media_kit_video`, `media_kit_libs_video` as direct
dependencies, and with them the per-platform packages that carry libmpv and
FFmpeg — `media_kit_libs_android_video`, `media_kit_libs_macos_video`,
`media_kit_libs_windows_video` — which
`media_kit_libs_video` itself declares with a caret): an upgrade should be a
decision taken by reading its changelog, not a side effect of `pub upgrade`. This package declares compatible ranges so
that it resolves next to other packages.

## Tests

```sh
fvm flutter test
```

## Legal note

This package plays files that are already on the device, or on a URL the
caller gives it; it hosts, finds and downloads nothing.

## License

MIT — see [LICENSE](LICENSE). The native libraries it pulls in (libmpv and
FFmpeg under the LGPL, dynamically linked, and others) are listed in
[NOTICE](NOTICE); an app that ships them must comply with each license.
