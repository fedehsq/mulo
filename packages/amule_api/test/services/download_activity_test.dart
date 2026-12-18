import 'dart:convert';
import 'dart:io';

import 'package:amule_api/src/api/amule_dtos.dart';
import 'package:amule_api/src/mappers/download_item_mapper.dart';
import 'package:amule_api/src/models/download_item.dart';
import 'package:amule_api/src/services/download_activity.dart';
import 'package:amule_api/testing.dart';
import 'package:test/test.dart';

void main() {
  DownloadItem file(String hash, DownloadStatus status) =>
      aDownload(hash: hash, name: '$hash.mkv', status: status);

  test('the first read does not announce files already finished', () {
    final step = downloadCompletions(
      unfinished: const {},
      downloads: [
        file('aa', DownloadStatus.completed),
        file('bb', DownloadStatus.downloading),
      ],
    );

    expect(step.finished, isEmpty);
    expect(step.unfinished, {'bb'});
  });

  test('a file seen halfway and then complete is announced once', () {
    final first = downloadCompletions(
      unfinished: const {},
      downloads: [file('BB', DownloadStatus.downloading)],
    );
    final second = downloadCompletions(
      unfinished: first.unfinished,
      downloads: [file('bb', DownloadStatus.completed)],
    );
    final third = downloadCompletions(
      unfinished: second.unfinished,
      downloads: [file('bb', DownloadStatus.completed)],
    );

    expect(second.finished.map((item) => item.name), ['bb.mkv']);
    expect(third.finished, isEmpty, reason: 'already announced');
  });

  test('a file gone for one read and back complete is announced', () {
    // The engine moves it to the shared files: for one read it may be missing.
    final first = downloadCompletions(
      unfinished: const {},
      downloads: [file('cc', DownloadStatus.completing)],
    );
    final gap = downloadCompletions(
      unfinished: first.unfinished,
      downloads: const [],
    );
    final back = downloadCompletions(
      unfinished: gap.unfinished,
      downloads: [file('cc', DownloadStatus.completed)],
    );

    expect(gap.finished, isEmpty);
    expect(back.finished.map((item) => item.hash), ['cc']);
  });

  test('a file that appears already complete is not announced', () {
    // Added finished (a file the engine already had): nobody saw it
    // arrive.
    final first = downloadCompletions(
      unfinished: const {},
      downloads: const [],
    );
    final second = downloadCompletions(
      unfinished: first.unfinished,
      downloads: [file('dd', DownloadStatus.completed)],
    );

    expect(second.finished, isEmpty);
  });

  group('downloadsInProgress', () {
    DownloadItem item({
      DownloadStatus status = DownloadStatus.downloading,
      int speed = 0,
      int transferring = 0,
      int sources = 0,
      int unavailable = 0,
    }) => DownloadItem(
      hash: 'ee',
      name: 'ee.mkv',
      sizeBytes: 100,
      completedBytes: 0,
      speedBytesPerSecond: speed,
      status: status,
      progressPercent: 0,
      totalSources: sources,
      transferringSources: transferring,
      unavailableSources: unavailable,
    );

    test('a file nobody has does not keep the computer awake', () {
      // amuled still calls it `downloading`: seen on 2026-11-14.
      expect(downloadsInProgress([item()]), isFalse);
      expect(downloadsInProgress([item(sources: 3, unavailable: 3)]), isFalse);
    });

    test('a file that is arriving, or has sources to arrive from, does', () {
      expect(downloadsInProgress([item(speed: 1024)]), isTrue);
      expect(downloadsInProgress([item(transferring: 1)]), isTrue);
      expect(
        downloadsInProgress([
          item(status: DownloadStatus.waiting, sources: 4, unavailable: 1),
        ]),
        isTrue,
      );
    });

    test('paused or finished does not; while completing it does', () {
      expect(
        downloadsInProgress([
          item(status: DownloadStatus.paused, speed: 1024, sources: 5),
          item(status: DownloadStatus.completed),
        ]),
        isFalse,
      );
      expect(
        downloadsInProgress([item(status: DownloadStatus.completing)]),
        isTrue,
      );
      expect(downloadsInProgress(const []), isFalse);
    });
  });

  // The iOS keep-alive decides the same in Swift (`downloadsWorthKeepingAlive`),
  // and its suite reads the same file: a rule changed on one side only
  // goes red on the other.
  test('the shared fixture: the verdict for each downloads body', () {
    final cases =
        (jsonDecode(
                  File(
                    'test/fixtures/downloads_in_progress.json',
                  ).readAsStringSync(),
                )
                as Map<String, dynamic>)['cases']
            as List<dynamic>;
    expect(cases, isNotEmpty);
    for (final entry in cases.cast<Map<String, dynamic>>()) {
      final downloads = downloadItemsFromDto(
        DownloadsResponseDto.fromJson(entry['body'] as Map<String, dynamic>),
      );
      expect(
        downloadsInProgress(downloads),
        entry['worth_keeping_alive'],
        reason: entry['name'] as String,
      );
    }
  });
}
