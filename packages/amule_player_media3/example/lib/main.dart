// The preview widget over Media3, on a locally served file. Media3 and the
// mpv fallback accept `http` only: in a folder with a video, run
//
//   python3 -m http.server 8080
//
// forward the port to the device (`adb reverse tcp:8080 tcp:8080`), and then
// `flutter run --dart-define=PREVIEW_URL=http://127.0.0.1:8080/<file>`.
// `--dart-define=PREVIEW_PLAYER=mpv` plays with mpv on a SurfaceView alone,
// to compare.
import 'package:amule_player/amule_player.dart';
import 'package:amule_player_media3/amule_player_media3.dart';
import 'package:material_ui/material_ui.dart';

const previewUrl = String.fromEnvironment(
  'PREVIEW_URL',
  defaultValue: 'http://127.0.0.1:8080/sample.mkv',
);

/// `media3` (the default: Media3, mpv for a file it refuses) or `mpv`.
const previewPlayer = String.fromEnvironment(
  'PREVIEW_PLAYER',
  defaultValue: 'media3',
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Once, before building a player: the fallback is mpv.
  await initializePreviewPlayer();
  runApp(const MaterialApp(home: PreviewPage()));
}

class PreviewPage extends StatefulWidget {
  const PreviewPage({super.key});

  @override
  State<PreviewPage> createState() => _PreviewPageState();
}

PreviewPlayerGateway _mpv() =>
    MediaKitPreviewGateway(output: PreviewVideoOutput.surface);

class _PreviewPageState extends State<PreviewPage> {
  final PreviewPlayerGateway _player = previewPlayer == 'mpv'
      ? _mpv()
      : Media3PreviewGateway(
          fallback: _mpv,
          onFallback: (reason) => debugPrint('Playing with mpv: $reason'),
        );

  @override
  void initState() {
    super.initState();
    _player.open(Uri.parse(previewUrl), format: formatOf(previewUrl));
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    body: PreviewPlayerView(
      gateway: _player,
      available: const [PreviewRange(start: 0, end: 1)],
      labels: PreviewPlayerLabels(
        play: 'Play',
        pause: 'Pause',
        waiting: 'Waiting…',
        seekBar: 'Position',
        error: "Can't play this file",
        formatTime: (d) =>
            '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}',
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
        controlsScrim: Colors.black54,
      ),
    ),
  );
}

/// The format from the extension: it picks mpv's demuxer options on a
/// fallback.
PreviewFormat formatOf(String url) =>
    switch (url.split('.').last.toLowerCase()) {
      'mkv' || 'webm' => PreviewFormat.matroska,
      'mp4' || 'm4v' || 'mov' => PreviewFormat.mp4,
      'mp3' => PreviewFormat.mp3,
      'avi' => PreviewFormat.avi,
      _ => PreviewFormat.other,
    };
