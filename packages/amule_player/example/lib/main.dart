// The preview widget on a locally served file. The player accepts `http`
// only (no `file:`, no `https`): in a folder with a video, run
//
//   python3 -m http.server 8080
//
// and then `flutter run --dart-define=PREVIEW_URL=http://127.0.0.1:8080/<file>`.
// On Android, `--dart-define=PREVIEW_OUTPUT=surface` draws on a SurfaceView
// instead of a texture (what a TV wants: see `PreviewVideoOutput.surface`).
import 'package:amule_player/amule_player.dart';
import 'package:material_ui/material_ui.dart';

const previewUrl = String.fromEnvironment(
  'PREVIEW_URL',
  defaultValue: 'http://127.0.0.1:8080/sample.mkv',
);

/// `texture` (the default) or `surface`, Android only.
const previewOutput = String.fromEnvironment(
  'PREVIEW_OUTPUT',
  defaultValue: 'texture',
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Once, before building a player.
  await initializePreviewPlayer();
  runApp(const MaterialApp(home: PreviewPage()));
}

class PreviewPage extends StatefulWidget {
  const PreviewPage({super.key});

  @override
  State<PreviewPage> createState() => _PreviewPageState();
}

class _PreviewPageState extends State<PreviewPage> {
  final _player = MediaKitPreviewGateway(
    output: PreviewVideoOutput.values.byName(previewOutput),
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
    body: PreviewPlayerView(
      gateway: _player,
      // The parts of the file already on disk, as fractions. A local file is
      // whole; during a download the downloaded stretches go here, and the
      // bar seeks only inside them.
      available: const [PreviewRange(start: 0, end: 1)],
      labels: PreviewPlayerLabels(
        play: 'Play',
        pause: 'Pause',
        waiting: 'Waiting for the next part…',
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
      ),
    ),
  );
}

/// The format from the extension: it decides which demux options the player
/// uses.
PreviewFormat formatOf(String url) =>
    switch (url.split('.').last.toLowerCase()) {
      'mkv' || 'webm' => PreviewFormat.matroska,
      'mp4' || 'm4v' || 'mov' => PreviewFormat.mp4,
      'mp3' => PreviewFormat.mp3,
      'avi' => PreviewFormat.avi,
      _ => PreviewFormat.other,
    };
