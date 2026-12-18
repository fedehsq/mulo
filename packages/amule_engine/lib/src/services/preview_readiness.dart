import 'dart:math';
import 'dart:typed_data';

import 'package:amule_api/models.dart';

import '../models/preview.dart';

/// The size of an eD2k part (aMule's `PARTSIZE`): part `i` is
/// `[i * ed2kPartSize, min((i + 1) * ed2kPartSize, size))`.
///
/// In the `.part` the data already sits at its final offset (a sparse file): a
/// part the engine calls `complete` is byte for byte that of the finished file
/// (measured with aMule 3.2.0: 35 parts out of 35 identical).
const int ed2kPartSize = 9728000;

/// The byte range of part [index] in a file of [sizeBytes].
ByteRange partRange(int index, int sizeBytes) => ByteRange(
  index * ed2kPartSize,
  (index + 1) * ed2kPartSize < sizeBytes
      ? (index + 1) * ed2kPartSize
      : sizeBytes,
);

/// How many parts a file of [sizeBytes] has. An empty file has none.
int partCountOf(int sizeBytes) =>
    (sizeBytes + ed2kPartSize - 1) ~/ ed2kPartSize;

/// The container, from the file name; `null` if the preview cannot read it.
///
/// From the extension, not the bytes: it is needed before the head arrives
/// too, to tell which parts to wait for.
PreviewContainer? previewContainerOf(String fileName) {
  final dot = fileName.lastIndexOf('.');
  if (dot < 0) return null;
  return switch (fileName.substring(dot + 1).toLowerCase()) {
    'mkv' || 'webm' || 'mka' => PreviewContainer.matroska,
    'mp4' || 'm4v' || 'm4a' || 'mov' => PreviewContainer.mp4,
    'mp3' => PreviewContainer.mp3,
    'avi' => PreviewContainer.avi,
    _ => null,
  };
}

/// The ranges of the file already on disk: the complete parts, merged when
/// contiguous.
List<ByteRange> availableRanges(List<DownloadPartState> parts, int sizeBytes) {
  final ranges = <ByteRange>[];
  for (var i = 0; i < parts.length; i++) {
    if (parts[i] != DownloadPartState.complete) continue;
    final range = partRange(i, sizeBytes);
    if (ranges.isNotEmpty && ranges.last.end == range.start) {
      ranges[ranges.length - 1] = ByteRange(ranges.last.start, range.end);
    } else {
      ranges.add(range);
    }
  }
  return List.unmodifiable(ranges);
}

/// Where an MP4's index (`moov`) is, read from the top-level atoms in the
/// file's head.
sealed class Mp4Layout {
  const Mp4Layout();
}

/// `moov` starts in the head and ends at [end] (which may lie beyond it).
final class Mp4MoovAt extends Mp4Layout {
  const Mp4MoovAt(this.end);

  final int end;
}

/// The next atom starts at [offset], beyond the head: after an `mdat` at the
/// head, `moov` is at the tail. Everything from there to the end is needed.
final class Mp4MoovAfter extends Mp4Layout {
  const Mp4MoovAfter(this.offset);

  final int offset;
}

/// The atoms do not add up: not an MP4 we can read.
final class Mp4Unreadable extends Mp4Layout {
  const Mp4Unreadable();
}

/// Walks the top-level atoms of [head] (the start of a file of [sizeBytes])
/// until it finds `moov` or leaves the head.
Mp4Layout probeMp4(Uint8List head, int sizeBytes) {
  final data = ByteData.sublistView(head);
  var offset = 0;
  while (true) {
    if (offset >= sizeBytes) return const Mp4Unreadable();
    if (offset + 8 > head.length) return Mp4MoovAfter(offset);
    final size32 = data.getUint32(offset);
    final type = String.fromCharCodes(head, offset + 4, offset + 8);
    // A type that is not four printable characters means we are reading
    // inside an atom, i.e. the chain is broken.
    if (!RegExp(r'^[\x20-\x7e]{4}$').hasMatch(type)) {
      return const Mp4Unreadable();
    }
    final int atomSize;
    if (size32 == 1) {
      if (offset + 16 > head.length) return Mp4MoovAfter(offset);
      atomSize = data.getUint64(offset + 8);
    } else if (size32 == 0) {
      // Up to the end of the file.
      atomSize = sizeBytes - offset;
    } else {
      atomSize = size32;
    }
    if (atomSize < 8) return const Mp4Unreadable();
    // An atom running past the end of the file, `moov` included, is a broken
    // or crafted file, not one to read: such a `moov` would wait for parts
    // that do not exist, and a huge 64-bit size (0x7FFFFFFFFFFFFFF0) made
    // `offset` overflow into a negative, and the next read threw a
    // RangeError.
    if (atomSize > sizeBytes - offset) return const Mp4Unreadable();
    if (type == 'moov') return Mp4MoovAt(offset + atomSize);
    offset += atomSize;
  }
}

/// Whether a file can already be previewed, and if not why.
sealed class PreviewReadiness {
  const PreviewReadiness();
}

/// Ready to start. [available] are the ranges already on disk;
/// [contiguousPrefix] how many bytes from the start are there with no gaps.
final class PreviewReady extends PreviewReadiness {
  const PreviewReady({required this.available, required this.contiguousPrefix});

  final List<ByteRange> available;
  final int contiguousPrefix;
}

/// Parts [missingParts] are missing, and no player starts without them.
final class PreviewWaiting extends PreviewReadiness {
  const PreviewWaiting(this.missingParts);

  final List<int> missingParts;
}

/// Never possible: a format the preview cannot read, or parts that do not
/// match the file's size.
final class PreviewUnsupported extends PreviewReadiness {
  const PreviewUnsupported();
}

/// Decides whether a download can be previewed.
///
/// The parts needed, per container (measured with mpv 0.42 and ffmpeg):
/// - MKV/WebM and MP3: the first;
/// - AVI: the first and the last, where the `idx1` index is;
/// - MP4: the first, and if `moov` is not at the head, those from where it
///   starts to the end — knowing that takes [mp4Layout], i.e. [probeMp4] on
///   the first part's bytes, which the caller passes once the first part is
///   complete.
///
/// Parts arrive in an order that is never the file's (the last first, the
/// first early thanks to `PreviewPrio`, then the rarest): that is why the
/// parts are read, not the percentage.
PreviewReadiness previewReadiness({
  required String fileName,
  required int sizeBytes,
  required List<DownloadPartState> parts,
  bool completed = false,
  Mp4Layout? mp4Layout,
}) {
  final container = previewContainerOf(fileName);
  if (container == null || sizeBytes <= 0) return const PreviewUnsupported();
  if (completed) {
    return PreviewReady(
      available: [ByteRange(0, sizeBytes)],
      contiguousPrefix: sizeBytes,
    );
  }
  final partCount = partCountOf(sizeBytes);
  // A part list that does not match the size: guessing which part is which
  // would mean serving the wrong bytes.
  if (parts.length != partCount) return const PreviewUnsupported();
  final last = partCount - 1;

  bool complete(int index) => parts[index] == DownloadPartState.complete;

  final List<int> required;
  switch (container) {
    case PreviewContainer.matroska || PreviewContainer.mp3:
      required = [0];
    case PreviewContainer.avi:
      required = {0, last}.toList();
    case PreviewContainer.mp4:
      if (!complete(0)) {
        required = [0];
      } else {
        if (mp4Layout == null) throw ArgumentError.notNull('mp4Layout');
        switch (mp4Layout) {
          case Mp4MoovAt(:final end):
            required = [
              for (var i = 0; i <= min((end - 1) ~/ ed2kPartSize, last); i++) i,
            ];
          case Mp4MoovAfter(:final offset):
            required = [
              0,
              for (var i = max(1, offset ~/ ed2kPartSize); i <= last; i++) i,
            ];
          case Mp4Unreadable():
            return const PreviewUnsupported();
        }
      }
  }

  final missing = [
    for (final index in required)
      if (!complete(index)) index,
  ];
  if (missing.isNotEmpty) return PreviewWaiting(List.unmodifiable(missing));

  final available = availableRanges(parts, sizeBytes);
  return PreviewReady(
    available: available,
    contiguousPrefix: available.first.start == 0 ? available.first.end : 0,
  );
}
