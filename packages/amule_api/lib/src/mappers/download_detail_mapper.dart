import '../api/amule_dtos.dart';
import '../models/download_detail.dart';
import 'download_item_mapper.dart';

/// Maps [DownloadDetailDto] to the domain model [DownloadDetail].
DownloadDetail downloadDetailFromDto(DownloadDetailDto dto) => DownloadDetail(
  hash: dto.hash,
  name: dto.name,
  sizeBytes: dto.sizeBytes,
  status: downloadStatusFromWire(dto.status),
  parts: List.unmodifiable(
    (dto.progress.parts ?? const <DownloadPartDto>[]).map(
      (part) => downloadPartStateFromWire(part.state),
    ),
  ),
  directory: dto.directory,
  partFileName: dto.partFileName,
  priority: downloadPriorityFromWire(dto.priority, auto: dto.priorityAuto),
  media: switch (dto.media) {
    final media? => MediaInfo(
      duration: switch (media.durationSeconds) {
        final seconds? when seconds > 0 => Duration(seconds: seconds),
        _ => null,
      },
      bitrateKbps: media.bitrateKilobitsPerSecond,
    ),
    null => null,
  },
);

/// The state of a part. An unknown value counts as missing: that is the
/// prudent side, because a part taken as complete would be served.
DownloadPartState downloadPartStateFromWire(String state) => switch (state) {
  'complete' => DownloadPartState.complete,
  'pending' => DownloadPartState.pending,
  _ => DownloadPartState.unavailable,
};
