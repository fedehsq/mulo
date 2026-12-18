import 'package:amule_api/amule_api.dart';
import 'package:amule_api/testing.dart';
import 'package:amule_engine/models.dart';
import 'package:mule/models/download_phrase.dart';
import 'package:flutter_test/flutter_test.dart';

DownloadPhraseKind? _kindOf(DownloadItem item) => downloadPhraseOf(item)?.kind;

void main() {
  group('the phrase depends on the status', () {
    const cases = {
      DownloadStatus.completed: DownloadPhraseKind.finished,
      DownloadStatus.completing: DownloadPhraseKind.saving,
      DownloadStatus.hashing: DownloadPhraseKind.checking,
      DownloadStatus.allocating: DownloadPhraseKind.preparing,
      DownloadStatus.paused: DownloadPhraseKind.paused,
      DownloadStatus.stopped: DownloadPhraseKind.paused,
      DownloadStatus.insufficientDisk: DownloadPhraseKind.noSpace,
      DownloadStatus.erroneous: DownloadPhraseKind.broken,
      DownloadStatus.unknown: DownloadPhraseKind.unreadable,
    };
    cases.forEach((status, kind) {
      test('$status', () {
        // A leftover speed does not change what is said of a stopped file.
        expect(
          _kindOf(aDownload(status: status, speedBytesPerSecond: 4096)),
          kind,
        );
      });
    });
  });

  // The «in fila», «nessuno lo ha» and «sto scaricando» phrases are gone:
  // without a measured time the line stays empty.
  group('stalled and waiting: no phrase', () {
    for (final status in [DownloadStatus.waiting, DownloadStatus.downloading]) {
      for (final (name, total, unavailable) in [
        ('with someone who has the file', 5, 2),
        ('with no sources', 0, 0),
        ('with all sources useless', 4, 4),
      ]) {
        test('$status $name', () {
          expect(
            downloadPhraseOf(
              aDownload(
                status: status,
                totalSources: total,
                unavailableSources: unavailable,
              ),
            ),
            isNull,
          );
        });
      }
    }
  });

  group('the remaining time is said only if measured', () {
    DownloadItem receiving({double? average, int speed = 2048}) => aDownload(
      sizeBytes: 1024 * 1024 * 10,
      completedBytes: 0,
      speedBytesPerSecond: speed,
      averageSpeedBytesPerSecond: average,
    );

    test('no average: no phrase', () {
      expect(downloadPhraseOf(receiving()), isNull);
    });

    test('with too low an average no figure is made up', () {
      expect(downloadPhraseOf(receiving(average: 10)), isNull);
    });

    test('with an average: the time that follows from it', () {
      final phrase = downloadPhraseOf(receiving(average: 1024 * 1024));

      expect(phrase?.kind, DownloadPhraseKind.remaining);
      expect(phrase?.remaining, const Duration(seconds: 10));
    });

    test('with a stale average but nothing arriving: no phrase', () {
      expect(
        downloadPhraseOf(receiving(average: 1024 * 1024, speed: 0)),
        isNull,
      );
    });
  });

  group('rounding', () {
    test('never fake figures', () {
      expect(
        roundedEta(const Duration(seconds: 30)).unit,
        EtaUnit.underAMinute,
      );
      expect(roundedEta(const Duration(minutes: 3)), (
        unit: EtaUnit.minutes,
        count: 5,
      ));
      expect(roundedEta(const Duration(minutes: 41)), (
        unit: EtaUnit.minutes,
        count: 45,
      ));
      expect(roundedEta(const Duration(minutes: 61)), (
        unit: EtaUnit.hours,
        count: 1,
      ));
      expect(roundedEta(const Duration(hours: 2, minutes: 20)), (
        unit: EtaUnit.hours,
        count: 2,
      ));
      expect(roundedEta(const Duration(hours: 40)), (
        unit: EtaUnit.days,
        count: 2,
      ));
      expect(roundedEta(const Duration(days: 45)).unit, EtaUnit.veryLong);
    });
  });

  group('a finished file says only what is measured', () {
    final finished = aDownload(status: DownloadStatus.completed);

    for (final (export, expected) in [
      (FileExportPhase.notTracked, DownloadPhraseKind.finished),
      (FileExportPhase.pending, DownloadPhraseKind.exportPreparing),
      (FileExportPhase.exported, DownloadPhraseKind.exportReady),
      (FileExportPhase.failedNoSpace, DownloadPhraseKind.exportNoSpace),
      (FileExportPhase.failed, DownloadPhraseKind.exportFailed),
    ]) {
      test('$export', () {
        expect(downloadPhraseOf(finished, export: export)?.kind, expected);
      });
    }

    test(
      'the export does not change the phrase of a file still in progress',
      () {
        expect(
          downloadPhraseOf(
            aDownload(totalSources: 0, unavailableSources: 0),
            export: FileExportPhase.exported,
          ),
          isNull,
        );
      },
    );
  });
}
