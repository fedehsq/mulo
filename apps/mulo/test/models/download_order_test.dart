import 'package:amule_api/models.dart';
import 'package:amule_api/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mule/models/download_order.dart';

void main() {
  List<String> namesOf(List<DownloadItem> items) => [
    for (final item in items) item.name,
  ];

  test('the furthest along first', () {
    final ordered = downloadsInProgressOrder([
      aDownload(hash: 'a', name: 'poco.mkv', progressPercent: 5),
      aDownload(hash: 'b', name: 'quasi.mkv', progressPercent: 97),
      aDownload(hash: 'c', name: 'meta.mkv', progressPercent: 50),
    ]);

    expect(namesOf(ordered), ['quasi.mkv', 'meta.mkv', 'poco.mkv']);
  });

  test('at equal percentage the name decides, not the engine order', () {
    final forward = downloadsInProgressOrder([
      aDownload(hash: 'a', name: 'Zeta.mkv', progressPercent: 42),
      aDownload(hash: 'b', name: 'alfa.mkv', progressPercent: 42),
    ]);
    final backward = downloadsInProgressOrder([
      aDownload(hash: 'b', name: 'alfa.mkv', progressPercent: 42),
      aDownload(hash: 'a', name: 'Zeta.mkv', progressPercent: 42),
    ]);

    expect(namesOf(forward), [
      'alfa.mkv',
      'Zeta.mkv',
    ], reason: 'upper and lower case do not count');
    expect(namesOf(backward), namesOf(forward));
  });

  test('at equal name the hash decides: two reads give the same order', () {
    final first = downloadsInProgressOrder([
      aDownload(hash: 'bb', name: 'stesso.mkv', progressPercent: 10),
      aDownload(hash: 'aa', name: 'stesso.mkv', progressPercent: 10),
    ]);

    expect([for (final item in first) item.hash], ['aa', 'bb']);
  });

  test('the paused ones after those that move, even if further along', () {
    final ordered = downloadsInProgressOrder([
      aDownload(
        hash: 'a',
        name: 'in-pausa.mkv',
        status: DownloadStatus.paused,
        progressPercent: 90,
      ),
      aDownload(
        hash: 'b',
        name: 'fermato.mkv',
        status: DownloadStatus.stopped,
        progressPercent: 95,
      ),
      aDownload(hash: 'c', name: 'attivo.mkv', progressPercent: 10),
      aDownload(
        hash: 'd',
        name: 'in-coda.mkv',
        status: DownloadStatus.waiting,
        progressPercent: 20,
      ),
    ]);

    expect(namesOf(ordered), [
      'in-coda.mkv',
      'attivo.mkv',
      'fermato.mkv',
      'in-pausa.mkv',
    ]);
  });

  test('a file stopped by a problem stays among the others', () {
    final ordered = downloadsInProgressOrder([
      aDownload(hash: 'a', name: 'attivo.mkv', progressPercent: 10),
      aDownload(
        hash: 'b',
        name: 'disco-pieno.mkv',
        status: DownloadStatus.insufficientDisk,
        progressPercent: 60,
      ),
    ]);

    expect(namesOf(ordered), ['disco-pieno.mkv', 'attivo.mkv']);
  });

  test('does not touch the list it receives', () {
    final items = [
      aDownload(hash: 'a', name: 'poco.mkv', progressPercent: 5),
      aDownload(hash: 'b', name: 'quasi.mkv', progressPercent: 97),
    ];

    downloadsInProgressOrder(items);

    expect(namesOf(items), ['poco.mkv', 'quasi.mkv']);
  });
}
