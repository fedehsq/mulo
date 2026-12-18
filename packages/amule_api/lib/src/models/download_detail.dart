import 'download_item.dart';

/// The state of one part of the file, as the download's detail reports it.
enum DownloadPartState {
  /// Downloaded and verified: its bytes are already on disk, at the offset
  /// they will have in the finished file.
  complete,

  /// Something is missing, and at least one source offers it.
  pending,

  /// Something is missing, and no source offers it.
  unavailable,
}

/// The duration and bitrate amuled probed in the file.
class MediaInfo {
  const MediaInfo({this.duration, this.bitrateKbps});

  final Duration? duration;
  final int? bitrateKbps;
}

/// The detail of a download: what the list does not carry, that is the parts
/// and where the file is on disk.
class DownloadDetail {
  const DownloadDetail({
    required this.hash,
    required this.name,
    required this.sizeBytes,
    required this.status,
    required this.parts,
    required this.directory,
    this.partFileName,
    this.priority,
    this.media,
  });

  final String hash;
  final String name;
  final int sizeBytes;
  final DownloadStatus status;

  /// One per part, in file order. Empty if the engine did not report them.
  final List<DownloadPartState> parts;

  /// The file's folder: Temp while it arrives, the destination folder once it
  /// has finished.
  final String directory;

  /// The name of the data file in [directory] while it arrives (`001.part`);
  /// `null` once it has finished and the file has its own name, [name].
  final String? partFileName;

  /// `null` if the engine did not report it.
  final DownloadPriority? priority;

  final MediaInfo? media;

  bool get isCompleted => status == DownloadStatus.completed;
}
