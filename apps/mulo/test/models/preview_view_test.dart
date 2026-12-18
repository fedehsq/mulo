import 'package:amule_engine/models.dart';
import 'package:amule_player/amule_player.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mule/models/preview_view.dart';

PreviewState _state({
  required int sizeBytes,
  List<ByteRange> available = const [],
}) => PreviewState(
  phase: PreviewPhase.ready,
  sizeBytes: sizeBytes,
  available: available,
);

void main() {
  test('byte ranges become fractions of the file', () {
    expect(
      previewRangesOf(
        _state(
          sizeBytes: 200,
          available: const [ByteRange(0, 50), ByteRange(150, 200)],
        ),
      ),
      const [
        PreviewRange(start: 0, end: 0.25),
        PreviewRange(start: 0.75, end: 1),
      ],
    );
  });

  test('no ranges, no fractions', () {
    expect(previewRangesOf(_state(sizeBytes: 200)), isEmpty);
  });

  // A size not known yet (0) would give infinite or NaN fractions: the bar
  // would have nothing sensible to draw.
  test('no known size, no fractions even with ranges', () {
    for (final size in [0, -1]) {
      expect(
        previewRangesOf(
          _state(sizeBytes: size, available: const [ByteRange(0, 50)]),
        ),
        isEmpty,
        reason: 'sizeBytes $size',
      );
    }
  });

  group('the missing-point hint', () {
    final held = _state(sizeBytes: 200).copyWith(heldPart: () => 3);
    const stalled = PreviewPlayback(playing: true, waiting: true);

    test('the player stalled on a held read: yes', () {
      expect(showsMissingPartHint(held, stalled), isTrue);
    });

    // The regression: mpv reads up to 32 MiB ahead, the server holds that
    // read on the next gap, and meanwhile the video plays from the cache.
    test('a held read while the video plays: no', () {
      expect(
        showsMissingPartHint(held, const PreviewPlayback(playing: true)),
        isFalse,
      );
    });

    test('a player waiting with no held reads: no', () {
      expect(showsMissingPartHint(_state(sizeBytes: 200), stalled), isFalse);
    });

    // The Galaxy A15 regression (2026-11-18): on the first open mpv's
    // read-ahead reached the gap after part 0 before the first frame, and
    // the hint appeared on a point already on disk.
    test('a held read while the file opens: no', () {
      expect(
        showsMissingPartHint(held, stalled.copyWith(opening: true)),
        isFalse,
      );
    });

    test('a held read after the first frame, with the player stalled: yes', () {
      expect(
        showsMissingPartHint(held, stalled.copyWith(opening: false)),
        isTrue,
      );
    });

    test('a player stopped with an error: no, the error says it', () {
      expect(
        showsMissingPartHint(held, stalled.copyWith(error: () => 'decoder')),
        isFalse,
      );
    });
  });
}
