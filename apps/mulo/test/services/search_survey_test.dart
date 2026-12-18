import 'dart:convert';
import 'dart:io';

import 'package:amule_api/models.dart';
import 'package:amule_api/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mule/models/search_groups.dart';
import 'package:mule/services/search_grouping.dart';
import 'package:mule/services/season_downloads.dart';

/// The survey of 12 real searches, anonymised by
/// `tool/anonymise_search_survey.py`: the acceptance criteria of phases 1 and
/// 2 of docs/plans/series_grouping_v2.md measured on names as the network
/// writes them. The titles are made-up words; markers, languages, tags and
/// brackets are the real ones.
void main() {
  final fixtures = {
    for (final file in Directory(
      'test/fixtures/search_survey',
    ).listSync().whereType<File>())
      file.uri.pathSegments.last.replaceAll('.json', ''): _Fixture.read(file),
  };
  final videoFixtures = {
    for (final MapEntry(:key, :value) in fixtures.entries)
      if (key.endsWith('__video')) key: value,
  };

  test('the survey is there, with its ten video searches', () {
    expect(videoFixtures, hasLength(10));
    expect(fixtures, hasLength(11), reason: 'plus «trono di spade», type any');
  });

  test('every result comes out only once, in every search', () {
    for (final MapEntry(key: name, value: fixture) in fixtures.entries) {
      expect(
        _hashesOf(fixture.entries)..sort(),
        [for (final item in fixture.items) item.hash]..sort(),
        reason: name,
      );
    }
  });

  test('episode 0 is an extra, out of every «Scarica N episodi»', () {
    final extras = [
      for (final fixture in videoFixtures.values)
        for (final item in fixture.items)
          if (RegExp(r'(?:E|EP|x)00(?!\d)').hasMatch(item.name)) item,
    ];
    expect(extras, hasLength(2), reason: 'the two in the survey');
    for (final season in _seasonsOf(videoFixtures.values)) {
      final downloads = seasonDownloadsOf(season, const [], const {});
      for (final extra in extras) {
        expect(downloads, isNot(contains(extra)), reason: extra.name);
      }
    }

    final city = videoFixtures['the_mimodon_mogu__video']!.series.singleWhere(
      (series) => series.title == 'The Mimodon Mogu Mogu Duna',
    );
    final third = city.seasons.singleWhere((season) => season.season == 3);
    expect(third.episodes.first.isExtra, isTrue);
    expect(
      seasonDownloadsOf(third, const [], const {}),
      hasLength(8),
      reason:
          'episodes 1–8, in every language: the extra is not an '
          'episode',
    );
  });

  test('the new marker forms join a series, the refused ones '
      'do not', () {
    final thrones = videoFixtures['fanob_di_kudov__video']!;
    final inSeries = {
      for (final series in thrones.series)
        ..._filesOf(series).map((i) => i.hash),
    };
    final dashed = [
      for (final item in thrones.items)
        if (RegExp(r'S\d -\d\d-', caseSensitive: false).hasMatch(item.name))
          item,
    ];
    expect(dashed, hasLength(8));
    for (final item in dashed) {
      expect(inSeries, contains(item.hash), reason: item.name);
    }
    final bracket = thrones.items.singleWhere(
      (item) => item.name.startsWith('(DivX - ITA]'),
    );
    expect(inSeries, contains(bracket.hash), reason: bracket.name);

    final singles = {
      for (final fixture in fixtures.values)
        for (final entry in fixture.entries)
          if (entry case SingleResult(:final item)) item.name,
    };
    expect(singles, contains('Il fanob di kudov 3.05 - Biridib nol dogod.mp4'));
    expect(
      singles,
      contains('08x18 I Fovobut - Nulur gunuko il 18° zoniroluti.avi'),
    );
  });

  test('«dr house»: the doctor above «Altri risultati», the other series '
      'below', () {
    final entries = videoFixtures['zod_darig__video']!.entries;
    final divider = entries.indexWhere((entry) => entry is OtherResultsDivider);
    expect(divider, isNot(-1));

    final above = entries.take(divider);
    final below = entries.skip(divider + 1);
    expect(above, isNotEmpty);
    for (final entry in above) {
      expect(_labelOf(entry).toLowerCase(), contains('zod'));
    }
    expect(
      below.whereType<SeriesGroup>().map((series) => series.title),
      everyElement('Darig Of The Votada'),
    );
    expect(
      below.whereType<SeriesGroup>(),
      hasLength(1),
      reason: 'the two languages of House of the Dragon are a single card',
    );
  });

  group('one card per series, with no language rules', () {
    int seriesCount(String name) => videoFixtures[name]!.series.length;

    test('the series cards and the cards overall', () {
      final series = videoFixtures.values.expand((f) => f.series).length;
      final cards = videoFixtures.values
          .expand((f) => f.entries)
          .where((entry) => entry is! OtherResultsDivider)
          .length;
      // Measured on 2026-11-18: with phase 1 they were 48 series and 88
      // cards, with phase 2's editions 25 and 52. Without editions they stay
      // 25 and 52: the editions were already in one card, now their files
      // sit together. Since the 2026-11-18 survey the key ignores
      // punctuation: `(KIL)` and `KIL` are one card, and the lone `KAB` file
      // joins the one with `(KAB)`: 24 and 50.
      expect(series, 24);
      expect(cards, 50);
      expect(seriesCount('fanob_di_kudov__video'), 1, reason: 'Trono, was 3');
      expect(seriesCount('kutivoli_mot__video'), 1, reason: 'was 4');
      expect(seriesCount('kovududi_gumago__video'), 2, reason: 'was 6');
    });

    test('«trono di spade»: the series on top, nothing moves down', () {
      final entries = videoFixtures['fanob_di_kudov__video']!.entries;
      expect(_labelOf(entries.first), 'Il Fanob Di Kudov');
      expect(entries.whereType<OtherResultsDivider>(), isEmpty);
    });

    // Two words, both required: «Los Simpson» lacks the `i`, and moves down
    // below «Altri risultati». It is another name of the series, not an
    // extra article: it stays in the list, below the series searched for.
    test('«i simpson»: the series without the `i` move down', () {
      final entries = videoFixtures['i_fovobut__video']!.entries;
      final divider = entries.indexWhere(
        (entry) => entry is OtherResultsDivider,
      );
      expect(_labelOf(entries.first), 'I Fovobut');
      expect(
        entries.skip(divider + 1).whereType<SeriesGroup>().map((s) => s.title),
        ['Tam Fovobut', 'Tam Mokonobu'],
      );
    });

    test('every «Scarica N episodi» takes one file per episode', () {
      final seasons = _seasonsOf(videoFixtures.values).toList();
      expect(seasons, isNotEmpty);
      for (final season in seasons) {
        final files = seasonDownloadsOf(season, const [], const {});
        expect(files.toSet(), hasLength(files.length), reason: 'no file twice');
        expect(
          files,
          everyElement(
            predicate<SearchResultItem>(
              (file) => season.episodes.any(
                (episode) => identical(episode.representative, file),
              ),
            ),
          ),
          reason: 'only the representatives',
        );
      }
    });
  });
}

class _Fixture {
  _Fixture(this.query, this.items)
    : entries = groupSearchResults(items, query: query);

  factory _Fixture.read(File file) {
    final json = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
    return _Fixture(json['query']! as String, [
      for (final result in json['results']! as List<Object?>)
        if (result case {
          'hash': final String hash,
          'name': final String name,
          'size_bytes': final int size,
          'sources': final int sources,
          'complete_sources': final int complete,
          'file_type': final String fileType,
        })
          aSearchResult(
            hash: hash,
            name: name,
            sizeBytes: size,
            totalSources: sources,
            completeSources: complete,
            fileType: fileType,
          ),
    ]);
  }

  final String query;
  final List<SearchResultItem> items;
  final List<SearchEntry> entries;

  Iterable<SeriesGroup> get series => entries.whereType<SeriesGroup>();
}

List<SearchResultItem> _filesOf(SeriesGroup series) => [
  for (final season in series.seasons)
    for (final episode in season.episodes) ...[
      episode.representative,
      ...episode.variants,
    ],
];

Iterable<SeasonGroup> _seasonsOf(Iterable<_Fixture> fixtures) => [
  for (final fixture in fixtures)
    for (final series in fixture.series) ...series.seasons,
];

List<String> _hashesOf(List<SearchEntry> entries) => [
  for (final entry in entries)
    ...switch (entry) {
      SingleResult(:final item) => [item.hash],
      OtherResultsDivider() => <String>[],
      final SeriesGroup series => _filesOf(series).map((item) => item.hash),
    },
];

String _labelOf(SearchEntry entry) => switch (entry) {
  SingleResult(:final item) => item.name,
  OtherResultsDivider() => '',
  SeriesGroup(:final title) => title,
};
