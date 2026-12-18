import 'package:amule_api/models.dart';
import 'package:amule_api/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mule/models/search_groups.dart';
import 'package:mule/services/search_grouping.dart';
import 'package:mule/services/season_downloads.dart';

void main() {
  var nextHash = 0;
  SearchResultItem video(
    String name, {
    int sources = 42,
    SearchResultStatus status = SearchResultStatus.fresh,
  }) => aSearchResult(
    hash: (nextHash++).toRadixString(16).padLeft(32, '0'),
    name: name,
    totalSources: sources,
    completeSources: sources,
    status: status,
    fileType: 'video',
  );

  // The season as the real grouping builds it, not by hand.
  SeasonGroup seasonOf(List<SearchResultItem> results, {int? season = 1}) =>
      groupSearchResults(results, query: '')
          .whereType<SeriesGroup>()
          .single
          .seasons
          .singleWhere((group) => group.season == season);

  test('one file per episode, the one that represents it, in order', () {
    final best = video('Some.Show.S01E01.720p.mkv');
    final weaker = video('Some.Show.S01E01.1080p.mkv', sources: 1);
    final second = video('Some.Show.S01E02.mkv');

    final files = seasonDownloadsOf(
      seasonOf([second, weaker, best]),
      const [],
      const {},
    );

    expect(files, [best, second]);
  });

  test('skips the episodes already queued, downloaded or requested', () {
    final queuedBySearch = video(
      'Some.Show.S01E01.mkv',
      status: SearchResultStatus.queued,
    );
    final inDownloads = video('Some.Show.S01E02.mkv');
    final completed = video('Some.Show.S01E03.mkv');
    final requested = video('Some.Show.S01E04.mkv');
    final missing = video('Some.Show.S01E05.mkv');
    final season = seasonOf([
      queuedBySearch,
      inDownloads,
      completed,
      requested,
      missing,
    ]);

    // Without the downloads list read, the result's status counts.
    expect(seasonDownloadsOf(season, null, {requested.hash}), [
      inDownloads,
      completed,
      missing,
    ]);
    // With the list, the list counts: it is fresher.
    expect(
      seasonDownloadsOf(
        season,
        [
          aDownload(hash: queuedBySearch.hash),
          aDownload(hash: inDownloads.hash),
          aDownload(hash: completed.hash, status: DownloadStatus.completed),
        ],
        {requested.hash},
      ),
      [missing],
    );
  });

  // The status no longer picks the representative: without looking at the
  // other versions, «Scarica N episodi» would have taken a second copy of
  // the episode the person already downloaded another version of.
  test('skips an episode another version of which is already taken', () {
    final best = video('Some.Show.S01E01.720p.mkv');
    final taken = video('Some.Show.S01E01.1080p.mkv', sources: 1);
    final second = video('Some.Show.S01E02.mkv');
    final season = seasonOf([best, taken, second]);

    expect(season.episodes.first.representative, best);
    expect(seasonDownloadsOf(season, const [], {taken.hash}), [second]);
    expect(seasonDownloadsOf(season, [aDownload(hash: taken.hash)], const {}), [
      second,
    ]);
  });

  test('a multi-episode file is skipped if each one has its own file', () {
    final fifth = video('Some.Show.S01E05.mkv');
    final sixth = video('Some.Show.S01E06.mkv');
    final both = video('Some.Show.S01E05-06.mkv');

    expect(
      seasonDownloadsOf(seasonOf([fifth, sixth, both]), const [], const {}),
      [fifth, sixth],
    );
  });

  test('a multi-episode file stays if one of its episodes is missing', () {
    final fifth = video('Some.Show.S01E05.mkv');
    final both = video('Some.Show.S01E05-06.mkv');

    expect(seasonDownloadsOf(seasonOf([fifth, both]), const [], const {}), [
      fifth,
      both,
    ], reason: 'without it, episode 6 would not be downloaded');
  });

  test('with the whole season taken nothing is left', () {
    final season = seasonOf([
      video('Some.Show.S01E01.mkv', status: SearchResultStatus.downloaded),
      video('Some.Show.S01E02.mkv', status: SearchResultStatus.queued),
    ]);

    expect(seasonDownloadsOf(season, null, const {}), isEmpty);
  });

  // A recap or a behind-the-scenes is not an episode of the season: with
  // «Scarica N episodi» it would have started with the others, and been
  // counted among them.
  test('the extras, episode 0 and a file starting from 0 stay out', () {
    final recap = video('Some.Show.S03E00.Recap.mkv');
    final recapAndFirst = video('Some.Show.S03E00-E01.mkv');
    final first = video('Some.Show.S03E01.mkv');
    final second = video('Some.Show.S03E02.mkv');
    final season = seasonOf([recap, recapAndFirst, first, second], season: 3);

    expect(seasonDownloadsOf(season, const [], const {}), [first, second]);
    expect(season.episodes.where((episode) => episode.isExtra), hasLength(2));
  });
}
