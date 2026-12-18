import 'package:amule_engine/models.dart';
import 'package:amule_player/amule_player.dart';

/// Whether to say «this point has not arrived yet»: only if the player is
/// held waiting *and* the server is holding a read on a missing stretch.
///
/// The held read alone is not enough: mpv reads ahead up to 32 MiB
/// (`demuxer-max-bytes`), and its read-ahead reaches the next gap long
/// before the video does. The server holds it, `heldPart` stays set, and
/// meanwhile the video goes on from the cache — the warning, looked at
/// alone, stayed on while the film was playing (macOS, 2026-11-14).
///
/// Nor is the wait enough while the file is opening: the opening's read-ahead
/// reaches the next gap in a few milliseconds, and the first frame on Android
/// asks for hundreds of them. The warning appeared at the first opening even
/// when the requested point was already on disk (Galaxy A15, 2026-11-18).
/// While opening, the spinner is enough.
bool showsMissingPartHint(PreviewState state, PreviewPlayback playback) =>
    state.heldPart != null &&
    playback.waiting &&
    !playback.opening &&
    playback.error == null;

/// The stretches already arrived as fractions of the file, for the player's
/// bar.
///
/// Bytes and time do not go hand in hand in a variable-bitrate file: the bar
/// approximates it, and that is enough for a preview. The player then jumps
/// only inside these stretches.
List<PreviewRange> previewRangesOf(PreviewState state) {
  final size = state.sizeBytes;
  if (size <= 0) return const [];
  return [
    for (final range in state.available)
      PreviewRange(start: range.start / size, end: range.end / size),
  ];
}
