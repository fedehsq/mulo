/// A stretch of the file already downloaded, as fractions of the whole file
/// (0..1).
///
/// Fractions, not bytes: the bar draws them over the duration, and the step
/// from bytes to time is linear and approximate anyway.
class PreviewRange {
  const PreviewRange({required this.start, required this.end});

  final double start;
  final double end;

  @override
  bool operator ==(Object other) =>
      other is PreviewRange && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => 'PreviewRange(start: $start, end: $end)';
}
