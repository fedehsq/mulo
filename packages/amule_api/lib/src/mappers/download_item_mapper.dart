import '../api/amule_dtos.dart';
import '../models/download_item.dart';

/// Maps [DownloadItemDto] to the domain model [DownloadItem].
DownloadItem downloadItemFromDto(DownloadItemDto dto) {
  return DownloadItem(
    hash: dto.hash,
    name: dto.name,
    sizeBytes: dto.sizeBytes,
    completedBytes: dto.completedBytes,
    speedBytesPerSecond: dto.speedBytesPerSecond,
    status: downloadStatusFromWire(dto.status),
    // Rounded down: rounded to nearest, 99.6% would show "100%" on a file that
    // has not finished yet.
    progressPercent: dto.progress.percent.floor(),
    totalSources: dto.sources.total,
    transferringSources: dto.sources.transferring,
    unavailableSources: dto.sources.unavailable,
    priority: downloadPriorityFromWire(dto.priority, auto: dto.priorityAuto),
  );
}

/// The priority of a download, from the list or from the detail.
///
/// `priority_auto` wins: with amuled choosing, `priority` is only the level it
/// chose today, and setting it back by hand would pin it.
DownloadPriority? downloadPriorityFromWire(String? priority, {bool? auto}) =>
    auto == true
    ? DownloadPriority.auto
    : switch (priority) {
        'low' => DownloadPriority.low,
        'normal' => DownloadPriority.normal,
        'high' => DownloadPriority.high,
        _ => null,
      };

/// The priority as the daemon writes it in a `PATCH`.
String downloadPriorityToWire(DownloadPriority priority) => switch (priority) {
  DownloadPriority.low => 'low',
  DownloadPriority.normal => 'normal',
  DownloadPriority.high => 'high',
  DownloadPriority.auto => 'auto',
};

/// Maps the `status` field of a download (upstream docs, `GET /downloads`).
DownloadStatus downloadStatusFromWire(String status) => switch (status) {
  'downloading' => DownloadStatus.downloading,
  'waiting' => DownloadStatus.waiting,
  'hashing' => DownloadStatus.hashing,
  'allocating' => DownloadStatus.allocating,
  'paused' => DownloadStatus.paused,
  'stopped' => DownloadStatus.stopped,
  'completing' => DownloadStatus.completing,
  'completed' => DownloadStatus.completed,
  'erroneous' => DownloadStatus.erroneous,
  'insufficient_disk' => DownloadStatus.insufficientDisk,
  _ => DownloadStatus.unknown,
};

/// Maps [DownloadsResponseDto] to the list of [DownloadItem].
List<DownloadItem> downloadItemsFromDto(DownloadsResponseDto dto) =>
    dto.downloads.map(downloadItemFromDto).toList(growable: false);

/// A shared, complete file seen as a finished download: it is what survives a
/// restart of the engine, which keeps its completed downloads in memory.
DownloadItem completedDownloadFromSharedDto(SharedFileDto dto) => DownloadItem(
  hash: dto.hash,
  name: dto.name,
  sizeBytes: dto.sizeBytes,
  completedBytes: dto.sizeBytes,
  speedBytesPerSecond: 0,
  status: DownloadStatus.completed,
  progressPercent: 100,
  totalSources: 0,
  transferringSources: 0,
);

/// The finished files of `GET /api/v1/shared`, without those still
/// downloading.
List<DownloadItem> completedDownloadsFromSharedDto(
  SharedFilesResponseDto dto,
) => dto.shared
    .where((file) => !file.incomplete)
    .map(completedDownloadFromSharedDto)
    .toList(growable: false);
