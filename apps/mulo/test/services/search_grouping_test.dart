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
    int totalSources = 42,
    int completeSources = 39,
    SearchResultStatus status = SearchResultStatus.fresh,
    bool alreadyDownloaded = false,
    String fileType = 'video',
  }) => aSearchResult(
    hash: (nextHash++).toRadixString(16).padLeft(32, '0'),
    name: name,
    totalSources: totalSources,
    completeSources: completeSources,
    status: status,
    alreadyDownloaded: alreadyDownloaded,
    fileType: fileType,
  );

  List<String> hashesOf(List<SearchEntry> entries) => [
    for (final entry in entries)
      ...switch (entry) {
        SingleResult(:final item) => [item.hash],
        OtherResultsDivider() => <String>[],
        SeriesGroup(:final seasons) => [
          for (final season in seasons)
            for (final episode in season.episodes) ...[
              episode.representative.hash,
              for (final variant in episode.variants) variant.hash,
            ],
        ],
      },
  ];

  // The plan's invariant: every result comes out only once.
  List<SearchEntry> grouped(
    List<SearchResultItem> results, {
    String query = '',
  }) {
    final entries = groupSearchResults(results, query: query);
    expect(
      hashesOf(entries)..sort(),
      [for (final item in results) item.hash]..sort(),
      reason: 'the hashes that go in are the ones that come out',
    );
    return entries;
  }

  List<SeriesGroup> seriesOf(List<SearchEntry> entries) =>
      entries.whereType<SeriesGroup>().toList();

  test('two episodes of the same series make a group', () {
    final first = video('Some.Show.S01E05.720p.HDTV.x264-GRP.mkv');
    final second = video('Some.Show.S01E06.720p.HDTV.x264-GRP.mkv');
    final entries = grouped([first, second]);

    expect(entries, hasLength(1));
    final series = entries.single as SeriesGroup;
    expect(series.title, 'Some Show');
    expect(series.fileCount, 2);
    expect(series.seasons.single.season, 1);
    expect(series.seasons.single.episodes.map((episode) => episode.first), [
      5,
      6,
    ]);
  });

  test('a lone episode stays a card', () {
    final lone = video('Some.Show.S01E05.mkv');
    final other = video('Other.Show.S01E01.mkv');
    final entries = grouped([lone, other]);

    expect(entries.map((entry) => (entry as SingleResult).item), [lone, other]);
  });

  test('only videos are grouped', () {
    final entries = grouped([
      video('Some.Show.S01E05.mkv'),
      video('Some.Show.S01E06.srt', fileType: 'other'),
      video('Some.Show.S01.Complete.rar', fileType: 'archive'),
      video('Some.Show.S01E07.rar', fileType: 'archive'),
    ]);

    expect(entries.whereType<SingleResult>(), hasLength(4));
  });

  test('names without a marker stay cards', () {
    final entries = grouped([
      video('Some.Movie.2019.1080p.mkv'),
      video('S01E05.mkv'),
      video('S01E06.mkv'),
    ]);

    expect(entries.whereType<SingleResult>(), hasLength(3));
  });

  // The app is for anyone: no language rules. Phase 2's per-language
  // editions made the card jump from one edition to another while the
  // results arrived, and hid files under «Altre lingue»
  // (docs/plans/series_grouping_v2.md, *Revised 2026-11-18*).
  test('one card per title, with the files of every language', () {
    final names = [
      'Some.Show.S01E05.mkv',
      'Some.Show.S01E06.mkv',
      'some_show_1x05_ITA.avi',
      'Some.Show.S01E06.iTALiAN.mkv',
      'Some.Show.S01E05.ENG.SUB.ITA.mkv',
      'Some.Show.S01E06.SUBITA.mkv',
      'Some.Show.S01E05.MULTI.mkv',
      'Some.Show.S01E06.ITA.ENG.mkv',
      'Some.Show.S01E05.ENG.mkv',
      'Some.Show.S01E06.ENGLiSH.mkv',
      'Some.Show.S01E07.ENG.mkv',
      'Some.Show.1x07.(Spanish.Italian.Subs).mkv',
      'Some.Show.S01E07.SPANISH.mkv',
    ];
    final entries = grouped([for (final name in names) video(name)]);

    final series = seriesOf(entries).single;
    expect(series.title, 'Some Show');
    expect(series.fileCount, names.length);
    final episodes = series.seasons.single.episodes;
    expect(episodes.map((episode) => episode.first), [5, 6, 7]);
    expect(
      episodes.first.representative.name,
      names.first,
      reason: 'at equal availability, the first among the results',
    );
    expect(series.key, 'some show|');
  });

  test('the title ignores case and separators', () {
    final entries = grouped([
      video('Some.Show.S01E05.ITA.mkv'),
      video('some_show_1x06_ITA.avi'),
    ]);

    final series = entries.single as SeriesGroup;
    expect(series.title, 'Some Show', reason: 'the title of the first file');
  });

  test(
    'the dash in the title does not split the series, and stays in the title',
    () {
      final entries = grouped([
        video('Night-Owl S01E01.mkv'),
        video('Night-Owl.S01E02.mkv'),
      ]);

      final series = entries.single as SeriesGroup;
      expect(series.title, 'Night-Owl', reason: 'the title of the first file');
      expect(series.fileCount, 2);
    },
  );

  test('a multi-episode `1x05-06` file is an entry of its own', () {
    final episodes =
        (grouped([
                  video('Some.Show.1x05-06.mkv'),
                  video('Some.Show.1x05.mkv'),
                ]).single
                as SeriesGroup)
            .seasons
            .single
            .episodes;

    expect(episodes.map((episode) => (episode.first, episode.last)), [
      (5, 5),
      (5, 6),
    ]);
  });

  group('the year', () {
    test('with a single year, the files without a year join and the title '
        'does not say it', () {
      final entries = grouped([
        video('Other.Show.S01E01.mkv'),
        video('Other.Show.2019.S01E02.mkv'),
      ]);

      final series = entries.single as SeriesGroup;
      expect(series.title, 'Other Show');
      expect(series.fileCount, 2);
    });

    // The UI remembers the open series by key: the file with the year that
    // arrives on a later read must not close the series.
    test(
      'the key does not change when the first file with the year arrives',
      () {
        final before = grouped([
          video('Other.Show.S01E01.mkv'),
          video('Other.Show.S01E02.mkv'),
        ]);
        final after = grouped([
          video('Other.Show.S01E01.mkv'),
          video('Other.Show.S01E02.mkv'),
          video('Other.Show.2019.S01E03.mkv'),
        ]);

        expect(
          (after.single as SeriesGroup).key,
          (before.single as SeriesGroup).key,
        );
      },
    );

    test('two years on the same episode are two series, and the files '
        'without a year stay apart', () {
      final entries = grouped([
        video('Other.Show.2005.S01E01.mkv'),
        video('Other.Show.2005.S01E02.mkv'),
        video('Other.Show.2019.S01E01.mkv'),
        video('Other.Show.2019.S01E02.mkv'),
        video('Other.Show.S01E03.mkv'),
        video('Other.Show.S01E04.mkv'),
      ]);

      expect(seriesOf(entries).map((series) => series.title), [
        'Other Show 2005',
        'Other Show 2019',
        'Other Show',
      ]);
    });

    // The v1 plan made three cards of it; since the 2026-11-18 survey a
    // single episode in common does not split (it takes disagreement on
    // two).
    test('the plan\'s example: one episode in common does not split', () {
      final entries = grouped([
        video('Other.Show.2005.S01E01.mkv'),
        video('Other.Show.2019.S01E01.mkv'),
        video('Other.Show.S01E03.mkv'),
      ]);

      expect((entries.single as SeriesGroup).fileCount, 3);
    });
  });

  group('the representative of an episode', () {
    test('is the most available, and the other versions stay variants', () {
      final rare = video(
        'Some.Show.S01E05.1080p.mkv',
        totalSources: 2,
        completeSources: 0,
      );
      final common = video(
        'Some.Show.S01E05.720p.mkv',
        totalSources: 30,
        completeSources: 12,
      );
      final other = video('Some.Show.S01E06.mkv');
      final episode = (grouped([rare, common, other]).single as SeriesGroup)
          .seasons
          .single
          .episodes
          .first;

      expect(episode.representative, common);
      expect(episode.variants, [rare]);
    });

    test('at equal availability, the daemon\'s order counts', () {
      final first = video('Some.Show.S01E05.720p.mkv', totalSources: 30);
      final second = video('Some.Show.S01E05.1080p.mkv', totalSources: 28);
      final other = video('Some.Show.S01E06.mkv');
      final episode = (grouped([first, second, other]).single as SeriesGroup)
          .seasons
          .single
          .episodes
          .first;

      expect(episode.representative, first);
      expect(episode.variants, [second]);
    });

    // A file already queued used to win: «Scarica» on another version moved
    // it into the representative's place on the re-read, and the two rows
    // swapped under the finger (Galaxy, 2026-11-17).
    test('the files\' status moves nothing: representative and versions '
        'stay where they are', () {
      final common = video('Some.Show.S01E05.b.mkv');
      final rare = video(
        'Some.Show.S01E05.a.mkv',
        totalSources: 1,
        completeSources: 0,
      );
      final rarer = video(
        'Some.Show.S01E05.c.mkv',
        totalSources: 1,
        completeSources: 0,
      );
      final next = video('Some.Show.S01E06.mkv');
      SearchResultItem withStatus(
        SearchResultItem item, {
        SearchResultStatus status = SearchResultStatus.fresh,
        bool alreadyDownloaded = false,
      }) => SearchResultItem(
        hash: item.hash,
        name: item.name,
        sizeBytes: item.sizeBytes,
        totalSources: item.totalSources,
        completeSources: item.completeSources,
        fileType: item.fileType,
        alreadyDownloaded: alreadyDownloaded,
        status: status,
      );
      List<String> layoutOf(List<SearchResultItem> results) {
        final episodes =
            (grouped(results).single as SeriesGroup).seasons.single.episodes;
        return [
          for (final episode in episodes) ...[
            episode.representative.hash,
            for (final variant in episode.variants) variant.hash,
          ],
        ];
      }

      final before = layoutOf([common, rare, rarer, next]);
      expect(before, [common.hash, rare.hash, rarer.hash, next.hash]);
      for (final after in [
        [common, withStatus(rare, status: SearchResultStatus.queued), rarer],
        [
          common,
          rare,
          withStatus(rarer, status: SearchResultStatus.downloaded),
        ],
        [common, withStatus(rare, alreadyDownloaded: true), rarer],
        [withStatus(common, status: SearchResultStatus.queued), rare, rarer],
      ]) {
        expect(
          layoutOf([...after, next]),
          before,
          reason: 'a queued version says «In coda» in its own place',
        );
      }
    });
  });

  test('a multi-episode file is an entry of its own', () {
    final twoEpisodes = video('[GRP] Some Show - S01E05-06 - Pilot.mkv');
    final single = video('Some.Show.S01E05.mkv');
    final episodes = (grouped([twoEpisodes, single]).single as SeriesGroup)
        .seasons
        .single
        .episodes;

    expect(episodes.map((episode) => (episode.first, episode.last)), [
      (5, 5),
      (5, 6),
    ]);
  });

  test(
    'seasons and episodes in ascending order, those without a season last',
    () {
      final entries = grouped([
        video('Some.Show.S02E01.mkv'),
        video('Some Show Ep.07.mkv'),
        video('Some.Show.S01E10.mkv'),
        video('Some.Show.S00E01.mkv'),
        video('Some.Show.S01E02.mkv'),
        video('Some Show Episodio 3.mkv'),
      ]);

      final series = entries.single as SeriesGroup;
      expect(series.seasons.map((season) => season.season), [0, 1, 2, null]);
      expect(series.seasons[1].episodes.map((episode) => episode.first), [
        2,
        10,
      ]);
      expect(series.seasons.last.episodes.map((episode) => episode.first), [
        3,
        7,
      ]);
      expect(
        series.seasons.last.episodes.map((episode) => episode.season),
        everyElement(isNull),
      );
    },
  );

  test('a series takes the place of its best-placed file', () {
    final movie = video('Some.Movie.2019.1080p.mkv');
    final episodeA = video('Some.Show.S01E05.mkv');
    final lone = video('Lone.Show.S01E01.mkv');
    final episodeB = video('Some.Show.S01E06.mkv');
    final archive = video('Some.Archive.zip', fileType: 'archive');
    final entries = grouped([movie, episodeA, lone, episodeB, archive]);

    expect(entries, hasLength(4));
    expect((entries[0] as SingleResult).item, movie);
    expect((entries[1] as SeriesGroup).title, 'Some Show');
    expect((entries[2] as SingleResult).item, lone);
    expect((entries[3] as SingleResult).item, archive);
  });

  test('an empty list stays empty', () {
    expect(grouped([]), isEmpty);
  });

  group('the counts of a series', () {
    SeriesGroup seriesOf(List<SearchResultItem> results) =>
        grouped(results).whereType<SeriesGroup>().single;

    test('a multi-episode file does not count the shared ones twice', () {
      final series = seriesOf([
        video('Some.Show.S01E05.mkv'),
        video('Some.Show.S01E05-06.mkv'),
        video('Some.Show.S01E07.mkv'),
      ]);

      expect(series.episodeCount, 3, reason: 'episodes 5, 6 and 7');
    });

    test('the same number in two seasons is two episodes', () {
      final series = seriesOf([
        video('Some.Show.S01E01.mkv'),
        video('Some.Show.S02E01.mkv'),
      ]);

      expect(series.episodeCount, 2);
    });

    test(
      'neither the specials nor the episodes without a season are a season',
      () {
        // Two numbered seasons: with only one, the episode without a season
        // would belong to it (survey of 2026-11-18).
        final series = seriesOf([
          video('Some Show S00E01.mkv'),
          video('Some Show S01E01.mkv'),
          video('Some Show S02E01.mkv'),
          video('Some Show Ep.07.mkv'),
        ]);

        expect(series.seasons.map((s) => s.season), [0, 1, 2, null]);
        expect(series.seasonCount, 2, reason: 'only seasons 1 and 2');
      },
    );

    test('a series without seasons counts zero', () {
      final series = seriesOf([
        video('Lecture Series Ep.07.mp4'),
        video('Lecture Series Ep.08.mp4'),
      ]);

      expect(series.seasonCount, 0);
    });
  });

  group('the title shown', () {
    test('is the spelling most files use, not the first one\'s', () {
      final entries = grouped([
        video('Il.trono.di.spade.S01E01.ITA.mkv'),
        video('Il.Trono.Di.Spade.S01E02.ITA.mkv'),
        video('Il.Trono.Di.Spade.S01E03.ITA.mkv'),
      ]);

      expect((entries.single as SeriesGroup).title, 'Il Trono Di Spade');
    });

    test('on a tie, the best-placed file\'s spelling counts', () {
      final entries = grouped([
        video('Il.trono.di.spade.S01E01.ITA.mkv'),
        video('Il.Trono.Di.Spade.S01E02.ITA.mkv'),
        video('Il.Trono.Di.Spade.S01E03.ITA.mkv'),
        video('Il.trono.di.spade.S01E04.ITA.mkv'),
      ]);

      expect((entries.single as SeriesGroup).title, 'Il trono di spade');
    });

    test('the year that splits stays at the end of the chosen spelling', () {
      final entries = grouped([
        video('some show (2011) S01E01.mkv'),
        video('Some Show 2011 S01E02.mkv'),
        video('Some Show 2011 S01E03.mkv'),
        video('Some Show 2019 S01E01.mkv'),
        video('Some Show 2019 S01E02.mkv'),
      ]);

      expect(seriesOf(entries).map((series) => series.title), [
        'Some Show 2011',
        'Some Show 2019',
      ]);
    });
  });

  group('v2, extras and brackets', () {
    test('episode 0 is not counted among the episodes', () {
      final series =
          grouped([
                video('Some.Show.S03E00.Recap.mkv'),
                video('Some.Show.S03E01.mkv'),
                video('Some.Show.S03E02.mkv'),
              ]).single
              as SeriesGroup;

      expect(series.episodeCount, 2);
      expect(series.fileCount, 3);
      expect(series.seasons.single.episodes.first.isExtra, isTrue);
    });

    test('unmatched brackets do not keep a file out of the series', () {
      final entries = grouped([
        video('Some.Show.1x01.A.Title.ITA.mkv'),
        video('(DivX - ITA] - Some Show - 01x04 - A Title - by Someone.avi'),
      ]);

      expect(seriesOf(entries).single.fileCount, 2);
    });
  });

  // The title cleanup removes the language tags, and does nothing else: it
  // keeps the same series together, without saying anything about the file.
  test('a language tag before or after the marker is the same series', () {
    final entries = grouped([
      video('Show.SPANISH.1x01.mkv'),
      video('Show.1x02.SPANISH.mkv'),
      video('Show.ITA.1x03.mkv'),
      video('Show.1x04.mkv'),
    ]);

    expect(seriesOf(entries).single.title, 'Show');
    expect(seriesOf(entries).single.fileCount, 4);
  });

  // No language is worth more than another: a French tag is noise too, like
  // the Italian one.
  test('a tag of another language does not split the series', () {
    final entries = grouped([
      video('Show.FRENCH.S01E01.mkv'),
      video('Show.S01E02.mkv'),
      video('Show.S01E03.VOSTFR.mkv'),
      video('Show.GERMAN.S01E04.mkv'),
    ]);

    expect(seriesOf(entries).single.title, 'Show');
    expect(seriesOf(entries).single.fileCount, 4);
  });

  group('v2, the entries missing a word of the search', () {
    // The shape of «dr house»: a series with the searched title, one that
    // has only one of its words and is more widespread, a film with the word
    // inside another.
    final otherShowFirst = video('House.Of.Dragons.S01E01.ITA.mkv');
    final otherShowSecond = video('House.Of.Dragons.S01E02.ITA.mkv');
    final doctorFirst = video('Dr.House.S01E01.mkv', totalSources: 3);
    final doctorSecond = video('Dr.House.S01E02.mkv', totalSources: 3);
    final film = video('A.Film.Clitterhouse.1938.mkv');
    final doctorFilm = video('Dr. House - A Film.avi', totalSources: 1);

    String describe(SearchEntry entry) => switch (entry) {
      SingleResult(:final item) => item.name,
      OtherResultsDivider() => '—',
      SeriesGroup(:final title) => title,
    };

    test('move down below «Altri risultati», each part in its order', () {
      final entries = grouped([
        otherShowFirst,
        film,
        otherShowSecond,
        doctorFirst,
        doctorSecond,
        doctorFilm,
      ], query: 'dr house');

      expect(entries.map(describe), [
        'Dr House',
        doctorFilm.name,
        '—',
        'House Of Dragons',
        film.name,
      ]);
    });

    test('a language or a marker in the search does not move the series '
        'down', () {
      for (final query in [
        'dr house ita',
        'dr house s01',
        'dr house sub ita',
        'dr house eng',
        'dr house french',
        'dr house vostfr',
      ]) {
        final entries = grouped([
          otherShowFirst,
          otherShowSecond,
          doctorFirst,
          doctorSecond,
        ], query: query);

        expect(entries.map(describe), [
          'Dr House',
          '—',
          'House Of Dragons',
        ], reason: query);
      }
    });

    test('words are compared without accents', () {
      final entries = grouped([
        film,
        video('Pokémon.Città.S01E01.mkv'),
        video('Pokémon.Città.S01E02.mkv'),
      ], query: 'pokemon citta');

      expect(entries.map(describe), ['Pokémon Città', '—', film.name]);
    });

    test('without words that count nothing moves', () {
      final entries = grouped([film, doctorFirst], query: 's01 1x05 2019 ita');

      expect(entries.map(describe), [film.name, doctorFirst.name]);
    });

    // No list of articles of this or that language: short words count, and
    // an entry stays on top with two thirds of the words, rounded up. With
    // two words both are needed: it is `dr` that separates the doctor from
    // the dragons (the test above). With four, three are enough:
    // `Trono.di.Spade` lacks only the article.
    test('two thirds of the searched words are enough', () {
      final withArticle = video('Il.Trono.di.Spade.S01E01.mkv');
      final withArticleToo = video('Il.Trono.di.Spade.S01E02.mkv');
      final without = video('Trono.di.Spade.Special.mkv');
      final onlySpade = video('Spade.Sword.Fighting.mkv');
      final results = [without, onlySpade, withArticle, withArticleToo];

      expect(grouped(results, query: 'il trono di spade').map(describe), [
        without.name,
        'Il Trono di Spade',
        '—',
        onlySpade.name,
      ], reason: 'three words out of four are enough, one is not');
      expect(grouped(results, query: 'trono di spade').map(describe), [
        without.name,
        'Il Trono di Spade',
        '—',
        onlySpade.name,
      ], reason: 'two out of three are enough');
    });

    test('no divider if all the entries, or none, have the words', () {
      expect(
        grouped([doctorFirst, doctorSecond], query: 'house').map(describe),
        ['Dr House'],
      );
      expect(grouped([film, doctorFilm], query: 'zebra').map(describe), [
        film.name,
        doctorFilm.name,
      ]);
    });
  });

  test('a season of extras only is not counted, its files are', () {
    final series = seriesOf(
      grouped([
        video('Some.Show.S03E01.mkv'),
        video('Some.Show.S03E02.mkv'),
        video('Some.Show.S04E00.Recap.mkv'),
      ]),
    ).single;

    expect(series.episodeCount, 2);
    expect(series.seasonCount, 1, reason: 'season 4 has only the extra');
    expect(series.fileCount, 3);
  });

  // The survey of 14 real searches (docs/plans/series_grouping_v2.md,
  // *Survey 2026-11-18*): every test uses names found on the network.
  group('survey 2026-11-18', () {
    List<String> titlesOf(List<SearchEntry> entries) =>
        seriesOf(entries).map((series) => series.title).toList();

    test('the key ignores punctuation and accents', () {
      expect(
        titlesOf(
          grouped([
            video(
              'The.Office.(US).3x09.El.preso.(Spanish.English.Subs).WEBRip.'
              '1080p.x264-EAC3.by.mokesky.(hispashare.org).mkv',
            ),
            video(
              'The.Office.US.3x24.Il.Colloquio.(.Prima.Parte).ITA.ENG.1080p.'
              'WEBRip.x264-UBi.mkv',
            ),
            video('The.Office.UK.1x01.I.Tagli.ITA.ENG.WEB-DL.x264-UBi.mkv'),
            video(
              'The.Office.(UK).1x06.La.decision.(Spanish.English.Subs).'
              'WEB-DL.1080p.x264-AAC.mkv',
            ),
          ]),
        ),
        ['The Office (US)', 'The Office UK'],
      );

      final berlin = seriesOf(
        grouped([
          video(
            'La.casa.de.papel.Berlin.1x07.La.última.virgen.de.occidente.'
            '(Spanish.Subs).WEB-DL.1080p.x264-EAC3.by.ivi25.mkv',
          ),
          video(
            'La.casa.de.papel.Berlin.1x02.El.ancla.y.el.lobo.(Spanish.Subs).'
            'WEB-DL.1080p.x264-EAC3.by.ivi25.mkv',
          ),
          video(
            'La Casa de Papel Berlín 1x03 - Póker de embriones '
            '[1080p][x264][Esp].mkv',
          ),
        ]),
      ).single;
      expect(berlin.title, 'La casa de papel Berlin');
      expect(berlin.fileCount, 3);
    });

    test('different years on different episodes are one series, with no '
        'year in the title', () {
      final entries = grouped([
        video(
          'Juego.De.Tronos.(Game.Of.Thrones).(2011).1x03.Lord.Snow.HD.1080p.'
          'HEVC.AC3.Dual.Subs.by.Geot.mkv',
        ),
        video(
          'Juego.De.Tronos.(Game.Of.Thrones).(2012).2x03.What.Is.Dead.May.'
          'Never.Die.HD.1080p.HEVC.AC3.Dual.Subs.by.Geot.mkv',
        ),
        video(
          'Juego.De.Tronos.(Game.Of.Thrones).(2019).8x01.Winterfell.'
          '(Spanish.English.Subs).HD.1080p.HEVC.10b-AC3.by.Geot.mkv',
        ),
        video('Doctor Who (2005) 10x06 In Extremis.avi'),
        video('Doctor.Who.2023.14x03.L.Algoritmo.Della.Morte.ITA.DLMux.mkv'),
        video('Doctor Who - 6x09 - Terrori Notturni.avi'),
        video(
          '(275.0) Doctor Who (2018) 11x01 The Woman Who Fell to Earth] HD '
          '1080p x265 AC3 Castellano English Sub Spanish English.mkv',
        ),
        video('Stranger.Things.(2017).2x04.Will.El.Sabio.mkv'),
        video(
          'Stranger.Things.5x06.Capitolo.Sei.La.Fuga.Da.Camazotz.ITA.NF.'
          'WEB-DLRip.x264-UBi.mkv',
        ),
      ]);

      expect(titlesOf(entries), [
        'Juego De Tronos (Game Of Thrones)',
        'Doctor Who',
        'Stranger Things',
      ]);
      expect(seriesOf(entries)[1].fileCount, 4);
    });

    // Accepted risk: a remake without at least two episodes in common with
    // the original ends up in its card; with two they split.
    test('two years on two episodes split, and the title says the year', () {
      final entries = grouped([
        video('Doctor Who (2005) 10x02 Sonríe.avi'),
        video('Doctor Who (2005) 10x06 In Extremis.avi'),
        video('Doctor.Who.2023.10x02.Altro.mkv'),
        video('Doctor.Who.2023.10x06.Altro.mkv'),
        video('Doctor.Who.2023.14x08.Morte.E.Rinascita.ITA.DLMux.mkv'),
      ]);

      expect(titlesOf(entries), ['Doctor Who 2005', 'Doctor Who 2023']);
    });

    // A file with the wrong year arriving mid-search split the card:
    // «… 2011» with two files and three loose cards.
    test('while the files arrive, a single disagreement on the year does '
        'not split the card', () {
      final arriving = [
        video(
          'Juego.De.Tronos.(Game.Of.Thrones).(2011).1x03.Lord.Snow.HD.1080p.'
          'HEVC.AC3.Dual.Subs.by.Geot.mkv',
        ),
        video('Juego.De.Tronos.(Game.Of.Thrones).(2012).2x01.mkv'),
        video('Juego.De.Tronos.(Game.Of.Thrones).(2011).2x01.mkv'),
        video(
          'Juego.De.Tronos.(Game.Of.Thrones).(2019).8x01.Winterfell.'
          '(Spanish.English.Subs).HD.1080p.HEVC.10b-AC3.by.Geot.mkv',
        ),
        video('Juego.De.Tronos.(Game.Of.Thrones).3x01.avi'),
      ];
      String? key;
      for (var count = 2; count <= arriving.length; count++) {
        final entries = grouped(arriving.take(count).toList());
        final series = entries.single as SeriesGroup;
        expect(series.fileCount, count, reason: '$count file');
        expect(series.title, 'Juego De Tronos (Game Of Thrones)');
        key ??= series.key;
        expect(series.key, key, reason: 'the open card stays open');
      }
    });

    test('a word that is not all uppercase before a tag is the '
        'title', () {
      final entries = grouped([
        video('Dark [ITA] - Stagione 1 - 1x01 - Segreti.mkv'),
        video('Monk [ITA] - Stagione 1 - 1x02.avi'),
      ]);

      expect(seriesOf(entries), isEmpty);
    });

    test(
      'the tag before the square-bracket tag does not make another series',
      () {
        final entries = grouped([
          video('Il.Trono.Di.Spade.1x03.ITA.DLMux.x264-UBi.mkv'),
          video('TF [ITA] Il Trono di Spade 1x04 - Il Giuramento.avi'),
        ]);

        expect(seriesOf(entries).single.fileCount, 2);
      },
    );

    test(
      '`0SEE` and the square bracket holding the marker join the series',
      () {
        final entries = grouped([
          video('Game.of.Thrones.1x08.mkv'),
          video('Game of Thrones - 0103 - Lord Snow.avi'),
          video('Game of Thrones - 0704.mkv'),
          video('Doctor Who 4x14 - El siguiente Doctor.avi'),
          video(
            'Doctor.Who.[2010].[5x10] En Vincent i el Doctor (Cat-Spa-Eng).'
            'BDrip.x264-AC3.by.PIZARRIN.mkv',
          ),
        ]);

        expect(
          seriesOf(entries).map(
            (series) => [
              for (final season in series.seasons)
                for (final episode in season.episodes)
                  (season.season, episode.first),
            ],
          ),
          [
            [(1, 3), (1, 8), (7, 4)],
            [(4, 14), (5, 10)],
          ],
        );
      },
    );

    // Intended: folding depends on the seasons present. When a second one
    // arrives, the folded episode goes back among those without a season.
    test('with a second season, the folded episode goes back to no '
        'season', () {
      final chernobyl = video('Chernobyl.1x05.Memoria.Eterna.ITA.DLMux.mkv');
      final puntata = video(
        'Chernobyl - Puntata 5 di 5 (2019).HDTV.720p.H264.italian.'
        'Ac3-2.0-BaMax71.mkv',
      );
      List<(int?, int)> layout(List<SearchResultItem> items) => [
        for (final season in seriesOf(grouped(items)).single.seasons)
          for (final episode in season.episodes) (season.season, episode.first),
      ];

      expect(layout([chernobyl, puntata]), [(1, 5)]);
      expect(layout([chernobyl, puntata, video('Chernobyl.2x01.mkv')]), [
        (1, 5),
        (2, 1),
        (null, 5),
      ]);
    });

    test('with a single season, the episodes without a season are its own', () {
      final series = seriesOf(
        grouped([
          video('Chernobyl.1x05.Memoria.Eterna.ITA.DLMux.x264-UBi.mkv'),
          video(
            'Chernobyl - Puntata 5 di 5 (2019).HDTV.720p.H264.italian.'
            'Ac3-2.0-BaMax71.mkv',
          ),
          video(
            'Chernobyl - Puntata 4 di 5 (2019).HDTV.720p.H264.italian.'
            'Ac3-2.0-BaMax71.mkv',
          ),
        ]),
      ).single;

      expect(series.seasons.map((season) => season.season), [1]);
      expect(
        series.seasons.single.episodes.map(
          (episode) => (episode.first, episode.variants.length),
        ),
        [(4, 0), (5, 1)],
      );
      expect(series.episodeCount, 2);
    });

    group('absolute numbers', () {
      final naruto = [
        '(Anime-Ita) Naruto Shippuden -699 - Naruto Uzumaki (by Paolo88).mp4',
        '[DVD MUX ITA 1080p] Naruto Shippuden 452 - La storia di Itachi luce '
            'e oscurità - Il genio (by Paolo88).mp4',
        '(Anime-Ita) Naruto Shippuden - 515 - Naruto perde il controllo '
            '(by Paolo88).mp4',
      ];

      test('with three files of the same title they are episodes without a '
          'season, and «Scarica N episodi» takes them', () {
        final series = seriesOf(grouped(naruto.map(video).toList())).single;

        expect(series.title, 'Naruto Shippuden');
        expect(series.seasons.single.season, isNull);
        expect(series.seasons.single.episodes.map((episode) => episode.first), [
          452,
          515,
          699,
        ]);
        expect(
          seasonDownloadsOf(series.seasons.single, const [], const {}),
          hasLength(3),
        );
      });

      // Intended: the thresholds are re-checked at every read, and the third
      // file gathers into one card those that were loose.
      test('with fewer than three files they stay cards, with the third '
          'they become a series', () {
        final files = naruto.map(video).toList();

        expect(
          grouped(files.take(2).toList()).whereType<SingleResult>(),
          hasLength(2),
        );
        expect(seriesOf(grouped(files)).single.fileCount, 3);
      });

      // A film or a series with a number in the title, in three copies, is
      // not episode 451 or 100: two different numbers are needed.
      test('three files with the same number stay cards', () {
        for (final names in [
          [
            'Fahrenheit 451 - 1966 - ITA.avi',
            'Fahrenheit 451 - DVDRip ITA.avi',
            'Fahrenheit 451 - (2018) HBO.mkv',
          ],
          [
            'The 100 - Stagione 1 - ITA.mkv',
            'The 100 - Stagione 1 - ITA.mkv',
            'The 100 - Stagione 1 - ITA.mkv',
          ],
        ]) {
          final entries = grouped(names.map(video).toList());
          expect(seriesOf(entries), isEmpty, reason: names.first);
        }
      });

      test('a film, a resolution or a codec do not join the series', () {
        final entries = grouped([
          ...naruto.map(video),
          video('Naruto Shippuden 1080 - ITA.mp4'),
          video('Room 237 - Documentario.avi'),
          video('Some.Movie.H.264.-.ITA.mkv'),
          video('Inception 1080 - ITA ENG.mkv'),
        ]);

        expect(seriesOf(entries).single.fileCount, 3);
        expect(entries.whereType<SingleResult>(), hasLength(4));
      });

      test('they do not join the only numbered season', () {
        final series = seriesOf(
          grouped([
            video(
              'One.Piece.2x07.Médico.de.renohombre.(Spanish.English.Subs).'
              'WEBRip.1080p.x265-EAC3.Atmos.by.Legan.mkv',
            ),
            video(
              'One.Piece..152..El.barco.directo.hacia.el.cielo.con.la.'
              'corriente.ascendente.(Spanish.Japanese.Subs).WEB-DL.1080p.'
              'x264-AC3.mkv',
            ),
            video(
              "ONE.PIECE.577.-.Saga.dell'.Ambizione.di.Z.-.Un.Grandioso.Piano."
              'di.Fuga.[Special.21].[Baroque.Works].mkv',
            ),
            video(
              'One.Piece.840.-.La.Separazione.tra.Padre.e.Figlio.!.Judge.e.'
              'Sanji.!.[Whole.Cake.Island.Arc].[Baroque.Works].mkv',
            ),
          ]),
        ).single;

        expect(series.seasons.map((season) => season.season), [2, null]);
      });
    });

    test('the leading counter does not make another series', () {
      final series = seriesOf(
        grouped([
          video('The Walking Dead 10x05 Come E\' Sempre.mkv'),
          video('9.12 The walking dead - 9x12 - Guardiani.mkv'),
        ]),
      ).single;

      expect(series.fileCount, 2);
    });
  });
}
