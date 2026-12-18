import 'package:flutter/foundation.dart';

/// The container of an audio/video file, as far as the preview cares: it says
/// which parts must be there before a player can start.
enum PreviewContainer {
  /// MKV and WebM: the index is at the head.
  matroska,

  /// MP4, M4V, M4A, MOV: the index (`moov`) is at the head or at the tail.
  mp4,

  /// MP3: it starts from the head.
  mp3,

  /// AVI: the head, and the `idx1` index at the end.
  avi,
}

/// A byte range of the file, `[start, end)`.
@immutable
class ByteRange {
  const ByteRange(this.start, this.end);

  final int start;

  /// Exclusive.
  final int end;

  int get length => end - start;

  @override
  bool operator ==(Object other) =>
      other is ByteRange && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => 'ByteRange($start, $end)';
}

/// Where a preview session stands.
enum PreviewPhase {
  /// The download's detail is being read and the server opened.
  opening,

  /// Parts are missing without which no player starts: [PreviewState.missingParts].
  waiting,

  /// Playable from [PreviewState.url].
  ready,

  /// Ended badly: [PreviewState.failure] says why. There is no way back: the
  /// server and the re-reading are already stopped.
  failed,

  /// Stopped because the app went to the background: no server, no
  /// re-reading, the priority put back. It restarts when the viewer asks.
  suspended,
}

/// Why a preview session cannot go on.
enum PreviewFailure {
  /// A file type the preview cannot read.
  unsupportedFormat,

  /// The download is gone: cancelled, or removed from the list.
  notFound,

  /// The engine does not answer, or the file does not open.
  unavailable,
}

/// A preview session's state, as the screen sees it.
@immutable
class PreviewState {
  const PreviewState({
    required this.phase,
    this.url,
    this.container,
    this.sizeBytes = 0,
    this.available = const [],
    this.missingParts = const [],
    this.heldPart,
    this.duration,
    this.failure,
  });

  static const PreviewState opening = PreviewState(phase: PreviewPhase.opening);

  final PreviewPhase phase;

  /// The loopback address to give the player; present when [phase] is
  /// [PreviewPhase.ready].
  final Uri? url;

  final PreviewContainer? container;
  final int sizeBytes;

  /// The file's ranges already on disk, in order and disjoint.
  final List<ByteRange> available;

  /// The parts needed before it can start.
  final List<int> missingParts;

  /// The part the player is held waiting on, if it is.
  final int? heldPart;

  /// The duration the engine probed in the file, if it did.
  final Duration? duration;

  final PreviewFailure? failure;

  /// [failure] holds only in [PreviewPhase.failed]: a copy in another phase
  /// drops it, rather than carrying an error that no longer exists.
  PreviewState copyWith({
    PreviewPhase? phase,
    Uri? url,
    List<ByteRange>? available,
    List<int>? missingParts,
    ValueGetter<int?>? heldPart,
    Duration? duration,
    PreviewFailure? failure,
  }) {
    final next = phase ?? this.phase;
    return PreviewState(
      phase: next,
      url: url ?? this.url,
      container: container,
      sizeBytes: sizeBytes,
      available: available ?? this.available,
      missingParts: missingParts ?? this.missingParts,
      heldPart: heldPart != null ? heldPart() : this.heldPart,
      duration: duration ?? this.duration,
      failure: next == PreviewPhase.failed ? failure ?? this.failure : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PreviewState &&
      other.phase == phase &&
      other.url == url &&
      other.container == container &&
      other.sizeBytes == sizeBytes &&
      listEquals(other.available, available) &&
      listEquals(other.missingParts, missingParts) &&
      other.heldPart == heldPart &&
      other.duration == duration &&
      other.failure == failure;

  @override
  int get hashCode => Object.hash(
    phase,
    url,
    container,
    sizeBytes,
    Object.hashAll(available),
    Object.hashAll(missingParts),
    heldPart,
    duration,
    failure,
  );
}
