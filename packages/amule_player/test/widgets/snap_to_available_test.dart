import 'package:amule_player/amule_player.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const ranges = [
    PreviewRange(start: 0, end: 0.2),
    PreviewRange(start: 0.5, end: 0.6),
  ];

  final cases = <(double, List<PreviewRange>, double?)>[
    // Inside a stretch: the point itself.
    (0.1, ranges, 0.1),
    (0.55, ranges, 0.55),
    // A stretch's start is inside.
    (0, ranges, 0),
    (0.5, ranges, 0.5),
    // Its end is not: it is the gap's first byte, so it goes back just inside.
    (0.2, ranges, 0.2 - 1e-6),
    // Outside: the nearest stretch, at its start or just before its end.
    (0.3, ranges, 0.2 - 1e-6),
    (0.45, ranges, 0.5),
    (0.9, ranges, 0.6 - 1e-6),
    // A stretch shorter than the step: its start.
    (0.9, const [PreviewRange(start: 0.5, end: 0.5000001)], 0.5),
    // Halfway through the gap: the next stretch's start, which is on disk,
    // not the previous one's end, which is already the first missing byte.
    (
      0.5,
      const [
        PreviewRange(start: 0, end: 0.25),
        PreviewRange(start: 0.75, end: 1),
      ],
      0.75,
    ),
    // A stretch that does not start at the beginning: before it, its start.
    (0.1, const [PreviewRange(start: 0.4, end: 0.7)], 0.4),
    // No stretch: no point.
    (0.3, const [], null),
  ];

  for (final (fraction, available, expected) in cases) {
    test('$fraction in $available -> $expected', () {
      expect(snapToAvailable(fraction, available), expected);
    });
  }
}
