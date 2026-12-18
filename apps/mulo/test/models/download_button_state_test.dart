import 'package:amule_api/amule_api.dart';
import 'package:amule_api/testing.dart';
import 'package:mule/models/download_button_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const hash = '0123456789abcdef0123456789abcdef';

  test('a file removed from the list can be downloaded again', () {
    final item = aSearchResult(
      hash: hash,
      status: SearchResultStatus.downloaded,
      alreadyDownloaded: true,
    );

    expect(
      downloadButtonStateFor(item, const [], const {}),
      DownloadButtonState.available,
    );
    expect(
      downloadButtonStateFor(item, null, const {}),
      DownloadButtonState.alreadyDownloaded,
    );
    expect(
      downloadButtonStateFor(item, [
        aDownload(hash: hash, status: DownloadStatus.completed),
      ], const {}),
      DownloadButtonState.alreadyDownloaded,
    );
  });

  for (final status in [
    SearchResultStatus.queued,
    SearchResultStatus.queuedCanceled,
  ]) {
    test('a "queued" result without the file in the list is cancelled '
        '(${status.name})', () {
      final item = aSearchResult(hash: hash, status: status);

      expect(
        downloadButtonStateFor(item, const [], const {}),
        DownloadButtonState.available,
      );
      expect(
        downloadButtonStateFor(item, null, const {}),
        DownloadButtonState.queued,
      );
    });
  }

  test(
    'a new result already downloaded: says so while the list is missing',
    () {
      final item = aSearchResult(
        hash: hash,
        status: SearchResultStatus.fresh,
        alreadyDownloaded: true,
      );

      expect(
        downloadButtonStateFor(item, null, const {}),
        DownloadButtonState.alreadyDownloaded,
      );
      expect(
        downloadButtonStateFor(item, const [], const {}),
        DownloadButtonState.available,
      );
    },
  );

  test('the list wins over the status, and the hash ignores case', () {
    final item = aSearchResult(hash: hash.toUpperCase());

    expect(
      downloadButtonStateFor(item, [aDownload(hash: hash)], const {}),
      DownloadButtonState.queued,
    );
    expect(
      downloadButtonStateFor(item, const [], const {hash}),
      DownloadButtonState.requested,
    );
  });
}
