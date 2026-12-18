import 'package:amule_api/src/api/amule_dtos.dart';
import 'package:amule_api/src/mappers/search_result_mapper.dart';
import 'package:amule_api/src/models/search_result.dart';
import 'package:amule_api/testing.dart';
import 'package:test/test.dart';

void main() {
  test('a result\'s `file_type` becomes a domain type', () {
    const expected = {
      'video': SearchResultFileType.video,
      'audio': SearchResultFileType.audio,
      'picture': SearchResultFileType.picture,
      'text': SearchResultFileType.document,
      'program': SearchResultFileType.program,
      'archive': SearchResultFileType.archive,
      'disc_image': SearchResultFileType.discImage,
      'something_new': SearchResultFileType.other,
    };
    expected.forEach((token, type) {
      expect(searchResultFileTypeFromWire(token), type, reason: token);
    });
  });

  test('a field the client does not read can be missing without breaking the '
      'response', () {
    final results = searchResultsPayload([searchResultPayload()]);
    (results['progress'] as Map<String, dynamic>)
      ..remove('type')
      ..remove('kad_active');
    expect(
      searchSessionFromDto(SearchResultsResponseDto.fromJson(results)).results,
      hasLength(1),
    );
    expect(SearchEntryDto.fromJson({'search_id': 7}).searchId, 7);
  });

  test('a search result\'s `status` is not dropped', () {
    expect(searchResultStatusFromWire('new'), SearchResultStatus.fresh);
    expect(searchResultStatusFromWire('queued'), SearchResultStatus.queued);
    expect(
      searchResultStatusFromWire('downloaded'),
      SearchResultStatus.downloaded,
    );
    expect(searchResultStatusFromWire('canceled'), SearchResultStatus.canceled);
    expect(
      searchResultStatusFromWire('queued_canceled'),
      SearchResultStatus.queuedCanceled,
    );
  });

  // The daemon can send two tied files in a different order at every read:
  // without the hash they swapped places after a tap on download, which
  // re-reads the search.
  test(
    'with equal sources and size the order does not depend on the daemon',
    () {
      final first = searchResultPayload(hash: 'a' * 32);
      final second = searchResultPayload(hash: 'b' * 32);
      List<String> hashesOf(List<Map<String, dynamic>> results) => [
        for (final item in searchSessionFromDto(
          SearchResultsResponseDto.fromJson(searchResultsPayload(results)),
        ).results)
          item.hash,
      ];

      expect(hashesOf([first, second]), ['a' * 32, 'b' * 32]);
      expect(hashesOf([second, first]), ['a' * 32, 'b' * 32]);

      // Case-insensitive: `C…` does not jump ahead of `b…` just for being
      // uppercase.
      final upper = searchResultPayload(hash: 'C' * 32);
      final lower = searchResultPayload(hash: 'b' * 32);
      expect(hashesOf([lower, upper]), ['b' * 32, 'C' * 32]);
      expect(hashesOf([upper, lower]), ['b' * 32, 'C' * 32]);
    },
  );
}
