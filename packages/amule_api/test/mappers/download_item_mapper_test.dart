import 'package:amule_api/src/api/amule_dtos.dart';
import 'package:amule_api/src/mappers/download_item_mapper.dart';
import 'package:amule_api/src/models/download_item.dart';
import 'package:amule_api/testing.dart';
import 'package:test/test.dart';

void main() {
  group('download status', () {
    test('each of the eleven values of the contract has its own status', () {
      const expected = {
        'downloading': DownloadStatus.downloading,
        'waiting': DownloadStatus.waiting,
        'hashing': DownloadStatus.hashing,
        'allocating': DownloadStatus.allocating,
        'paused': DownloadStatus.paused,
        'stopped': DownloadStatus.stopped,
        'completing': DownloadStatus.completing,
        'completed': DownloadStatus.completed,
        'erroneous': DownloadStatus.erroneous,
        'insufficient_disk': DownloadStatus.insufficientDisk,
        'unknown': DownloadStatus.unknown,
      };
      expected.forEach((wire, status) {
        expect(downloadStatusFromWire(wire), status, reason: wire);
      });
      expect(expected.values.toSet(), DownloadStatus.values.toSet());
    });

    test('a value this version does not know does not become another one', () {
      expect(downloadStatusFromWire('new_status'), DownloadStatus.unknown);
    });

    test('99.6% is not a completed file, nor does it read 100%', () {
      final item = downloadItemFromDto(
        DownloadItemDto.fromJson(downloadPayload(percent: 99.6)),
      );

      expect(item.isCompleted, isFalse);
      expect(item.progressPercent, 99);
    });

    test('100% still being saved is not completed', () {
      final item = downloadItemFromDto(
        DownloadItemDto.fromJson(
          downloadPayload(status: 'completing', percent: 100),
        ),
      );

      expect(item.isCompleted, isFalse);
    });

    test('it is completed only when the status says so', () {
      final item = downloadItemFromDto(
        DownloadItemDto.fromJson(
          downloadPayload(status: 'completed', percent: 100),
        ),
      );

      expect(item.isCompleted, isTrue);
    });

    test('the list priority: priority_auto wins over the level', () {
      DownloadPriority? priorityOf(Map<String, dynamic> changes) =>
          downloadItemFromDto(
            DownloadItemDto.fromJson({...downloadPayload(), ...changes}),
          ).priority;

      // The default payload is `normal` with `priority_auto: true`.
      expect(priorityOf({}), DownloadPriority.auto);
      expect(
        priorityOf({'priority': 'high', 'priority_auto': false}),
        DownloadPriority.high,
      );
      expect(priorityOf({'priority': null, 'priority_auto': null}), isNull);
    });
  });

  group('sources of a download', () {
    test('`unavailable` reaches the model', () {
      final item = downloadItemFromDto(
        DownloadItemDto.fromJson(downloadPayload()),
      );

      expect(item.totalSources, 217);
      expect(item.unavailableSources, 23);
    });
  });

  group('shared files', () {
    test('only the complete ones stay, seen as finished downloads', () {
      final items = completedDownloadsFromSharedDto(
        SharedFilesResponseDto.fromJson(
          sharedPayload([
            sharedFilePayload(hash: 'a' * 32, name: 'finished.txt'),
            sharedFilePayload(
              hash: 'b' * 32,
              name: 'still-in-progress.part',
              incomplete: true,
            ),
          ]),
        ),
      );

      expect(items.map((item) => item.name), ['finished.txt']);
      final item = items.single;
      expect(item.isCompleted, isTrue);
      expect(item.progressPercent, 100);
      expect(item.completedBytes, item.sizeBytes);
      expect(item.canClearFromList, isFalse);
    });
  });

  test('a field the client does not read can be missing without breaking the '
      'list', () {
    final downloads = downloadsPayload([downloadPayload()])..remove('total');
    expect(
      downloadItemsFromDto(DownloadsResponseDto.fromJson(downloads)),
      hasLength(1),
    );
  });
}
