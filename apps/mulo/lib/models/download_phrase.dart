import 'package:amule_api/models.dart';
import 'package:amule_engine/models.dart';

/// What to say about a download, without the words yet: those are the UI's.
enum DownloadPhraseKind {
  finished,
  exportPreparing,
  exportReady,
  exportNoSpace,
  exportFailed,
  saving,
  checking,
  preparing,
  paused,
  noSpace,
  broken,
  unreadable,
  remaining,
}

/// A download's phrase; [remaining] is there only with
/// [DownloadPhraseKind.remaining].
class DownloadPhrase {
  const DownloadPhrase(this.kind, {this.remaining});

  final DownloadPhraseKind kind;
  final Duration? remaining;
}

/// The true phrase for [item]; `null` for an active download with no remaining
/// time to tell: there the row stays empty.
///
/// A pure function so that every case can be tested without a widget. The
/// remaining time comes out only if there is a measured average and the file is
/// arriving right now: otherwise it would be an invented figure. Of a finished
/// file only what [export] measured is said: «lo trovi in Download» before the
/// copy was false.
DownloadPhrase? downloadPhraseOf(
  DownloadItem item, {
  FileExportPhase export = FileExportPhase.notTracked,
}) => switch (item.status) {
  DownloadStatus.completed => DownloadPhrase(switch (export) {
    FileExportPhase.notTracked => DownloadPhraseKind.finished,
    FileExportPhase.pending => DownloadPhraseKind.exportPreparing,
    FileExportPhase.exported => DownloadPhraseKind.exportReady,
    FileExportPhase.failedNoSpace => DownloadPhraseKind.exportNoSpace,
    FileExportPhase.failed => DownloadPhraseKind.exportFailed,
  }),
  DownloadStatus.completing => const DownloadPhrase(DownloadPhraseKind.saving),
  DownloadStatus.hashing => const DownloadPhrase(DownloadPhraseKind.checking),
  DownloadStatus.allocating => const DownloadPhrase(
    DownloadPhraseKind.preparing,
  ),
  DownloadStatus.paused ||
  DownloadStatus.stopped => const DownloadPhrase(DownloadPhraseKind.paused),
  DownloadStatus.insufficientDisk => const DownloadPhrase(
    DownloadPhraseKind.noSpace,
  ),
  DownloadStatus.erroneous => const DownloadPhrase(DownloadPhraseKind.broken),
  DownloadStatus.unknown => const DownloadPhrase(DownloadPhraseKind.unreadable),
  DownloadStatus.downloading || DownloadStatus.waiting => _activePhrase(item),
};

DownloadPhrase? _activePhrase(DownloadItem item) {
  if (item.status != DownloadStatus.downloading ||
      item.speedBytesPerSecond <= 0) {
    return null;
  }
  final average = item.averageSpeedBytesPerSecond;
  final missing = item.sizeBytes - item.completedBytes;
  if (average == null || average < _slowestSpeedForEstimate || missing <= 0) {
    return null;
  }
  return DownloadPhrase(
    DownloadPhraseKind.remaining,
    remaining: Duration(seconds: (missing / average).ceil()),
  );
}

// Below this, the average swings too much for the ratio to mean anything.
const double _slowestSpeedForEstimate = 1024;

/// The unit a remaining time is told in.
enum EtaUnit { underAMinute, minutes, hours, days, veryLong }

/// [remaining] rounded the way a person would say it: 5 minutes at a time,
/// then hours, then days. Beyond a month no number is given.
({EtaUnit unit, int count}) roundedEta(Duration remaining) {
  final minutes = remaining.inSeconds / 60;
  if (minutes < 1) return (unit: EtaUnit.underAMinute, count: 0);
  if (minutes <= 55) {
    return (unit: EtaUnit.minutes, count: (minutes / 5).ceil() * 5);
  }
  final hours = minutes / 60;
  if (hours < 23.5) {
    return (unit: EtaUnit.hours, count: hours.round().clamp(1, 23));
  }
  final days = hours / 24;
  if (days <= 30) {
    return (unit: EtaUnit.days, count: days.round().clamp(1, 30));
  }
  return (unit: EtaUnit.veryLong, count: 0);
}
