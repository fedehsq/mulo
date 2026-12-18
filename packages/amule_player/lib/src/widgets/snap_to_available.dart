import '../models/preview_range.dart';

/// The point of the bar that can really be jumped to, near [fraction].
///
/// The end of a stretch is excluded: it is the first byte of the gap. Inside
/// a stretch ([PreviewRange.start] included, [PreviewRange.end] excluded) it
/// is [fraction] itself; outside, the nearest stretch, measuring the distance
/// from both its edges. If the start wins, the jump goes there; if the end
/// wins, to the last point inside the stretch, [_insideEnd] before the end —
/// not a margin to have something to watch, just the nearest point that is
/// not already the gap. At equal distance the start of the next stretch
/// wins, since that byte is on disk. Null without stretches: there is no
/// point to start from.
double? snapToAvailable(double fraction, List<PreviewRange> ranges) {
  double? best;
  var bestDistance = double.infinity;
  for (final range in ranges) {
    if (fraction >= range.start && fraction < range.end) return fraction;
    // Stretches are in order: a start always comes after the previous
    // stretch's end, and with `<=` it beats it at equal distance.
    final toStart = (range.start - fraction).abs();
    if (toStart <= bestDistance) {
      best = range.start;
      bestDistance = toStart;
    }
    final toEnd = (range.end - fraction).abs();
    if (toEnd < bestDistance) {
      // A stretch shorter than the step stays at its start.
      best = range.end - _insideEnd < range.start
          ? range.start
          : range.end - _insideEnd;
      bestDistance = toEnd;
    }
  }
  return best;
}

/// A millionth of the file: enough to stay inside the stretch with `double`s,
/// too little to change the point that is shown.
const _insideEnd = 1e-6;
