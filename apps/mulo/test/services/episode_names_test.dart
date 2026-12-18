import 'package:flutter_test/flutter_test.dart';
import 'package:mule/services/episode_names.dart';

void main() {
  // Name → (title, year, season, first, last). Made-up names.
  const parsed = <String, (String, int?, int?, int, int)>{
    // The marker's forms.
    'Some.Show.S01E05.720p.HDTV.x264-GRP.mkv': ('Some Show', null, 1, 5, 5),
    'some_show_1x05_ITA.avi': ('some show', null, 1, 5, 5),
    'Some.Show.s1e5.mkv': ('Some Show', null, 1, 5, 5),
    'Some.Show.S01.E05.mkv': ('Some Show', null, 1, 5, 5),
    'Some Show S01 E05.mkv': ('Some Show', null, 1, 5, 5),
    'Some.Show.01x05.mkv': ('Some Show', null, 1, 5, 5),
    'Some.Show.1x105.mkv': ('Some Show', null, 1, 105, 105),
    'Some.Show.1X05.mkv': ('Some Show', null, 1, 5, 5),
    'Some.Show.S00E01.mkv': ('Some Show', null, 0, 1, 1),
    'Some.Show.S99E999.mkv': ('Some Show', null, 99, 999, 999),
    // Several episodes in one file.
    'Some.Show.S01E05E06.mkv': ('Some Show', null, 1, 5, 6),
    'Some.Show.S01E05-E06.mkv': ('Some Show', null, 1, 5, 6),
    'Some.Show.S01E05-06.mkv': ('Some Show', null, 1, 5, 6),
    'Some.Show.S01E05E06E07E08.mkv': ('Some Show', null, 1, 5, 8),
    '[GRP] Some Show - S01E05-06 - Pilot.mkv': ('Some Show', null, 1, 5, 6),
    // The long form.
    'Some Show Season 1 Episode 5.mp4': ('Some Show', null, 1, 5, 5),
    'Some Show Stagione 2 Episodio 3 ITA.mp4': ('Some Show', null, 2, 3, 3),
    'Some Show Stagione 1 Ep. 5.mp4': ('Some Show', null, 1, 5, 5),
    'Some Show Stagione 1 Puntata 5.mp4': ('Some Show', null, 1, 5, 5),
    // Without a season.
    'Lecture Series Ep.07.mp4': ('Lecture Series', null, null, 7, 7),
    'Lecture Series Ep 5.mp4': ('Lecture Series', null, null, 5, 5),
    'Lecture Series Episode 5.mp4': ('Lecture Series', null, null, 5, 5),
    'Lecture Series Episodio 5.mp4': ('Lecture Series', null, null, 5, 5),
    'Lecture Series Puntata 5.mp4': ('Lecture Series', null, null, 5, 5),
    // The title: tags, languages and year removed.
    'Some.Show.ITA.S01E05.mkv': ('Some Show', null, 1, 5, 5),
    'Some.Show.SUB.ITA.S01E05.mkv': ('Some Show', null, 1, 5, 5),
    'Some.Show.720p.S01E05.mkv': ('Some Show', null, 1, 5, 5),
    'Some-Show-S01E05.mkv': ('Some Show', null, 1, 5, 5),
    'Some Show - Part-Two S01E05.mkv': ('Some Show - Part-Two', null, 1, 5, 5),
    'Other.Show.2019.S01E02.mkv': ('Other Show', 2019, 1, 2, 2),
    'Other Show (2019) S01E02.mkv': ('Other Show', 2019, 1, 2, 2),
    '2019.S01E02.mkv': ('2019', null, 1, 2, 2),
    // Repeated markers that agree.
    'Some.Show.S01E05.Episode.5.mkv': ('Some Show', null, 1, 5, 5),
    'Lecture Series Ep.05 S02E05.mkv': ('Lecture Series', null, 2, 5, 5),
    // The codec after the marker is not an episode.
    'Some.Show.S01E05.x264.mkv': ('Some Show', null, 1, 5, 5),
    'Some.Show.S01E05.1080p.mkv': ('Some Show', null, 1, 5, 5),
    'Some.Show.S01E05.1920x1080.mkv': ('Some Show', null, 1, 5, 5),
    // Audio stuck to the codec is not a disagreeing `<s>x<e>`.
    'Show.DD5.1x264.S01E01.mkv': ('Show DD5 1x264', null, 1, 1, 1),
    // The chain in the `<s>x<e>` form too.
    'Some.Show.1x05-06.mkv': ('Some Show', null, 1, 5, 6),
    'Some.Show.1x05&06.mkv': ('Some Show', null, 1, 5, 6),
    // `S01` followed by the whole word.
    'Some.Show.S01.Episode.5.mkv': ('Some Show', null, 1, 5, 5),
    'Some Show S01 Ep 05.mkv': ('Some Show', null, 1, 5, 5),
    // v2: the season and the episode between two dashes.
    'Some Show S3 -01- A Title.avi': ('Some Show', null, 3, 1, 1),
    'Some Show s1 -10- A Title.mkv': ('Some Show', null, 1, 10, 10),
    // v2: `<s> x <ee>` only between two ` - `.
    'Some Show - 4 x 22 - A Title.avi': ('Some Show', null, 4, 22, 22),
    // v2: unmatched brackets and leading punctuation.
    '(DivX - ITA] - Some Show - 01x04 - A Title.avi': (
      'Some Show',
      null,
      1,
      4,
      4,
    ),
    // v2: Spanish is removed from the title like Italian.
    'Some.Show.SPANISH.1x01.mkv': ('Some Show', null, 1, 1, 1),
    'Some.Show.Castellano.Subs.1x01.mkv': ('Some Show', null, 1, 1, 1),
    // A number followed by a dash and another number is a title.
    '9-1-1.S01E01.mkv': ('9 1 1', null, 1, 1, 1),
    // v2: episode 0, an extra.
    'Some.Show.-.S03.EP00.-.Recap.mkv': ('Some Show', null, 3, 0, 0),
    // Survey of 2026-11-18, real names. A short tag before a tag in square
    // brackets belongs to whoever put the file on the network; with digits
    // it is a title, and a tag that is the whole title stays.
    'TF [ITA] Il Trono di Spade 1x04 - Il Giuramento.avi': (
      'Il Trono di Spade',
      null,
      1,
      4,
      4,
    ),
    '24 [ITA] 1x01 - Mezzanotte.avi': ('24', null, 1, 1, 1),
    'Lost [ITA] 1x01.avi': ('Lost', null, 1, 1, 1),
    // Only an all-uppercase tag: `Dark` and `Monk` are titles, and removing
    // them left «Stagione 1» as the series.
    'Dark [ITA] - Stagione 1 - 1x01 - Segreti.mkv': (
      'Dark - Stagione 1',
      null,
      1,
      1,
      1,
    ),
    'Monk [ITA] - Stagione 1 - 1x02.avi': ('Monk - Stagione 1', null, 1, 2, 2),
    // `0SEE` between two ` - `, or between ` - ` and the end.
    'Game of Thrones - 0103 - Lord Snow.avi': (
      'Game of Thrones',
      null,
      1,
      3,
      3,
    ),
    'Game of Thrones - 0704.mkv': ('Game of Thrones', null, 7, 4, 4),
    'Some Show - 0105.mkv': ('Some Show', null, 1, 5, 5),
    // Accepted risk: a date written like this is an episode, and `0100` an
    // extra.
    'Talk Show - 0612 - Ospite.mkv': ('Talk Show', null, 6, 12, 12),
    'Talk Show - 0100 - Ospite.mkv': ('Talk Show', null, 1, 0, 0),
    // A square bracket holding only a year or a marker is not a tag.
    'Doctor.Who.[2010].[5x10] En Vincent i el Doctor (Cat-Spa-Eng).BDrip.'
        'x264-AC3.by.PIZARRIN.mkv': (
      'Doctor Who',
      2010,
      5,
      10,
      10,
    ),
    // A leading counter, with a decimal point or in round brackets, is not
    // the title.
    '9.12 The walking dead - 9x12 - Guardiani.mkv': (
      'The walking dead',
      null,
      9,
      12,
      12,
    ),
    '(275.0) Doctor Who (2018) 11x01 The Woman Who Fell to Earth] HD 1080p '
        'x265 AC3 Castellano English Sub Spanish English.mkv': (
      'Doctor Who',
      2018,
      11,
      1,
      1,
    ),
    // A leading round bracket stays if it is not a number and has no dash,
    // or if no space follows it: the leftover bracket is the earlier
    // cleanup's. `(500)` instead is removed: a known, accepted loss.
    '(Des)encanto 1x01.mkv': ('Des)encanto', null, 1, 1, 1),
    '(The Office) 1x01.mkv': ('The Office)', null, 1, 1, 1),
    '(500) Days of Summer - 1x01.mkv': ('Days of Summer', null, 1, 1, 1),
    // The absolute number, without a season: the grouping decides whether
    // it counts.
    '(Anime-Ita) Naruto Shippuden -699 - Naruto Uzumaki (by Paolo88).mp4': (
      'Naruto Shippuden',
      null,
      null,
      699,
      699,
    ),
    '[DVD MUX ITA 1080p] Naruto Shippuden 452 - La storia di Itachi luce e '
        'oscurità - Il genio (by Paolo88).mp4': (
      'Naruto Shippuden',
      null,
      null,
      452,
      452,
    ),
    'One.Piece..152..El.barco.directo.hacia.el.cielo.con.la.corriente.'
        'ascendente.(Spanish.Japanese.Subs).WEB-DL.1080p.x264-AC3.mkv': (
      'One Piece',
      null,
      null,
      152,
      152,
    ),
    "ONE.PIECE.577.-.Saga.dell'.Ambizione.di.Z.-.Un.Grandioso.Piano.di.Fuga."
        '[Special.21].[Baroque.Works].mkv': (
      'ONE PIECE',
      null,
      null,
      577,
      577,
    ),
  };

  const notParsed = <String>[
    // Bare digits: a resolution, a year, an absolute number.
    'Some.Movie.2019.1080p.mkv',
    'Some.Movie.720.mkv',
    'Some Show 105.mkv',
    // `<s>x<e>` with the wrong widths, and the codecs.
    'Some.Movie.1920x1080.mkv',
    'Some.Show.2x2019.mkv',
    'Some.Show.1x1.mkv',
    'Some.Movie.x264.mkv',
    'Some.Movie.x265-GRP.mkv',
    // An `E05` without `S`.
    'Some.Show.E05.mkv',
    // Disagreeing markers.
    'Some.Show.S01E05.1x06.mkv',
    'Some.Show.S01E05.S02E05.mkv',
    // Whole seasons, parts, CDs.
    'Some.Show.S01.Complete.mkv',
    'Some Show Season 1 Complete.mkv',
    'Some Show Stagione 1 Completa.mkv',
    'Some Movie Part 1.mkv',
    'Some Movie Parte 1.mkv',
    'Some.Movie.CD1.avi',
    // Decreasing or too long ranges.
    'Some.Show.S01E06-05.mkv',
    'Some.Show.S01E05-E09.mkv',
    // Empty title.
    'S01E05.mkv',
    '[GRP] S01E05.mkv',
    '720p.S01E05.mkv',
    // Numbers out of bounds, or stuck to a word.
    'Some.Show.S100E05.mkv',
    'Some.Show.S01E1000.mkv',
    'Some.ShowS01E05.mkv',
    'Some.Show.S01E05x.mkv',
    // Audio channels and codec stuck together: `5.1` + `x264`, `2.0` +
    // `x265`.
    'Some.Movie.2019.DD5.1x264-GRP.mkv',
    'Some.Movie.AAC2.0x265.mkv',
    'Some.Show.1x264.mkv',
    // A piece of marker left in the title.
    'Some.Show.E05.Ep.05.mkv',
    'Some.Show.S01.Ep.mkv',
    // v2: refused forms. `3.05` is also a version, a date, an audio
    // channel; a marker before the title leaves the title empty; a leading
    // track number is not removed, because «24» is a series; `3 x 50` alone
    // is a collection.
    'Some show 3.05 - A Title.mp4',
    '08x18 Some Show - A Title.avi',
    '11 - Some Show - 12x01 - A Title.avi',
    '11-Some.Show.12x01.avi',
    'Some Show 3 x 50.avi',
    'Some Show - 3 x 50.avi',
    // Survey of 2026-11-18: two digits after the title are a film, and a
    // year or `1080` are neither a `0SEE` nor an absolute number.
    'Apollo 13 - Houston abbiamo un problema.avi',
    'Area 51 - Il segreto.mkv',
    'Some Movie - 2019.mkv',
    'Some Movie - 2019 - A Title.mkv',
    'Some Movie 2019 - A Title.mkv',
    'Some Movie - 1080.mkv',
    'Some Show 0103.mkv',
    // A resolution or a codec is not an absolute number, nor is a number
    // after another ` - ` of the title.
    'Some.Movie.H.264.-.ITA.mkv',
    'Inception 1080 - ITA ENG.mkv',
    'Naruto Shippuden 1080 - ITA.mp4',
    'Some Film - Parte due - 123 - Un titolo.avi',
  ];

  group('episodeMarkerOf', () {
    test('reads the markers the plan lists', () {
      for (final MapEntry(key: name, value: expected) in parsed.entries) {
        final marker = episodeMarkerOf(name);
        expect(marker, isNotNull, reason: name);
        expect(
          (
            marker!.title,
            marker.year,
            marker.season,
            marker.first,
            marker.last,
          ),
          expected,
          reason: name,
        );
      }
    });

    test('marks as absolute only the numbers with no other marker', () {
      expect(
        episodeMarkerOf(
          '(Anime-Ita) Naruto Shippuden - 515 - Naruto perde il controllo '
          '(by Paolo88).mp4',
        )?.absolute,
        isTrue,
      );
      expect(
        episodeMarkerOf('Game of Thrones - 0103 - Lord Snow.avi')?.absolute,
        isFalse,
      );
      expect(
        episodeMarkerOf('Some.Show.S01E05.720p.HDTV.x264-GRP.mkv')?.absolute,
        isFalse,
      );
    });

    // Every line is a false positive: a name read as an episode would end up
    // in a series that is not its own.
    test('does not read as an episode what does not say so unambiguously', () {
      for (final name in notParsed) {
        expect(episodeMarkerOf(name), isNull, reason: name);
      }
    });
  });

  group('meaningfulWordsOf', () {
    // No list of articles of this or that language: the app is for anyone
    // (docs/plans/series_grouping_v2.md, *Revised 2026-11-18*).
    test('keeps every word, short ones included', () {
      expect(meaningfulWordsOf('Il trono di spade'), {
        'il',
        'trono',
        'di',
        'spade',
      });
      expect(meaningfulWordsOf('dr house'), {'dr', 'house'});
      expect(meaningfulWordsOf('The Office'), {'the', 'office'});
    });

    test('removes lone numbers', () {
      expect(meaningfulWordsOf('24'), isEmpty);
      expect(meaningfulWordsOf('trono di spade 2011'), {
        'trono',
        'di',
        'spade',
      });
    });

    // A series title no longer has languages or markers: such a word in the
    // search sent every series below «Altri risultati».
    test('removes what the parser reads as structure', () {
      for (final query in [
        'trono di spade ita',
        'trono di spade s01',
        'trono di spade sub ita',
        'trono di spade subita',
        'trono di spade eng',
        'trono di spade spanish',
        'trono di spade 1x05',
        'trono di spade stagione 1 episodio 5',
        'trono di spade 720p',
        'trono di spade multi',
        'trono di spade french',
        'trono di spade german',
      ]) {
        expect(meaningfulWordsOf(query), {
          'trono',
          'di',
          'spade',
        }, reason: query);
      }
    });

    test('without accents, on both sides', () {
      expect(wordsOf('Pokémon Città'), ['pokemon', 'citta']);
      expect(meaningfulWordsOf('Città'), {'citta'});
    });

    test('splits words on everything that is not a letter or digit', () {
      expect(wordsOf('Dr. House - S01'), ['dr', 'house', 's01']);
      expect(wordsOf('Clitterhouse'), ['clitterhouse']);
    });
  });
}
