import 'package:amule_api/amule_api.dart'
    show bracketedTags, releaseNoise, withoutExtension;

/// What a file's name says about the episode it holds.
class EpisodeMarker {
  const EpisodeMarker({
    required this.title,
    required this.year,
    required this.season,
    required this.first,
    required this.last,
    this.absolute = false,
  });

  /// The series title, the text before the marker, cleaned up; never empty.
  final String title;

  /// The year at the end of the title, removed from the title; `null` if none.
  final int? year;

  /// `null` when the name does not state it (`Ep.05`).
  final int? season;
  final int first;
  final int last;

  /// An absolute number, without a season (`Naruto Shippuden - 515 - …`): it
  /// is an episode only if other files of the same title write it that way,
  /// and whoever groups does the counting ([season] is `null`).
  final bool absolute;
}

/// The episode [fileName] declares, or `null` if the name does not say it
/// unambiguously. Conservative on purpose: a misread name ends up in the wrong
/// series, an unread one stays a card as today (docs/plans/
/// series_grouping.md, *Parsing rules*).
///
/// It does not look at the file type: whoever groups decides it is a video.
EpisodeMarker? episodeMarkerOf(String fileName) {
  final raw = withoutExtension(fileName);
  // `Doctor.Who.[2010].[5x10]`: a square bracket holding only a marker or a
  // year is not a tag, and removing it with the tags left the name without a
  // marker.
  final base = raw
      .replaceAllMapped(_bracketedStructure, (match) => ' ${match[1]} ')
      .replaceAll(bracketedTags, ' ');
  final found = <_Found>[];
  for (final form in _forms) {
    for (final match in form.pattern.allMatches(base)) {
      final numbers = form.read(match);
      if (numbers == null) return null;
      found.add(_Found(match.start, match.end, numbers));
    }
  }
  // `Stagione 1 Episodio 5` contains `Episodio 5`: the longest marker counts,
  // not two markers.
  final markers =
      found
          .where(
            (inner) => !found.any(
              (outer) =>
                  !identical(outer, inner) &&
                  outer.start <= inner.start &&
                  inner.end <= outer.end,
            ),
          )
          .toList()
        ..sort((a, b) => a.start.compareTo(b.start));
  if (markers.isEmpty) return _absoluteMarkerOf(base, raw);

  // Two markers that disagree (`S01E05 … 1x06`) make the name ambiguous. A
  // season stated by only one of the two is not a disagreement.
  final first = markers.first.numbers;
  int? season = first.season;
  for (final other in markers.skip(1).map((found) => found.numbers)) {
    if (other.first != first.first || other.last != first.last) return null;
    if (other.season != null) {
      if (season != null && season != other.season) return null;
      season ??= other.season;
    }
  }

  final (title, year) = _titleAndYearOf(base, raw, markers.first.start);
  // A title ending with a piece of marker (`Some.Show.E05.Ep.05`) is a name
  // that was not read in full.
  if (title.isEmpty || _markerLeftover.hasMatch(title)) return null;
  return EpisodeMarker(
    title: title,
    year: year,
    season: season,
    first: first.first,
    last: first.last,
  );
}

/// The absolute number of an episode, when the name has no other markers:
/// `Naruto Shippuden -699 - …`, `One.Piece..152..…`, `ONE.PIECE.577.-.…`.
/// Three or four digits followed by ` - `, `.-.` or `..`, never a year nor a
/// resolution or a codec (`1080`, `264`): `Apollo 13 - …` and `Area 51 - …`
/// stay films. The first such number in the name, and only if there is no
/// other ` - ` separator between the title and it: `Film - Parte due - 123 -
/// …` is not an episode. Whether it really is an episode is decided by whoever
/// groups, counting the files (`Fahrenheit 451 - …` passes through here).
EpisodeMarker? _absoluteMarkerOf(String base, String raw) {
  final match = _absoluteEpisode.firstMatch(base);
  if (match == null) return null;
  final before = base
      .substring(0, match.start)
      .replaceFirst(_trailingSeparator, '');
  if (_titleSeparator.hasMatch(before)) return null;
  final (title, year) = _titleAndYearOf(base, raw, match.start);
  if (title.isEmpty || _markerLeftover.hasMatch(title)) return null;
  final episode = int.parse(match.namedGroup('e')!);
  return EpisodeMarker(
    title: title,
    year: year,
    season: null,
    first: episode,
    last: episode,
    absolute: true,
  );
}

final _absoluteEpisode = RegExp(
  r'(?<![A-Za-z0-9])'
  r'(?!(?:(?:19|20)\d\d|264|265|480|576|720|1080|2160)(?!\d))'
  r'(?<e>\d{3,4})'
  r'(?=\s-\s|\.-\.|\.\.)',
);

// What separates the title from the number (` -`, ` - `, `.`, `..`, `.-.`).
final _trailingSeparator = RegExp(r'[\s.]*-?[\s.]*$');
final _titleSeparator = RegExp(r'\s-\s|\.-\.');

final _bracketedStructure = RegExp(
  r'\[\s*(\d{1,2}x\d{2,3}|S\d{1,2}E\d{1,3}|(?:19|20)\d\d)\s*\]',
  caseSensitive: false,
);

/// The title and the year in the text of [base] before [end]. A name starting
/// with a short acronym followed by a square-bracket tag
/// (`TF [ITA] Il Trono di Spade 1x04`) belongs to whoever put it online: the
/// acronym is removed, if a title remains. Capitals only: `Dark [ITA] -
/// Stagione 1 - 1x01` and `Monk [ITA] - …` are titles, and removing them left
/// «Stagione 1» as the series. `24 [ITA]` has digits, and stays.
(String, int?) _titleAndYearOf(String base, String raw, int end) {
  final prefix = base.substring(0, end);
  final usesSpaces = base.contains(' ');
  final tag = _leadingGroupTag.firstMatch(raw);
  if (tag != null && tag.end < end) {
    final (title, year) = _titleAndYear(
      prefix.substring(tag.end),
      usesSpaces: usesSpaces,
    );
    if (title.isNotEmpty) return (title, year);
  }
  return _titleAndYear(prefix, usesSpaces: usesSpaces);
}

final _leadingGroupTag = RegExp(
  r'^\p{Lu}{1,4}\s*(?=\[[^\]]*\])',
  unicode: true,
);

typedef _Numbers = ({int? season, int first, int last});

class _Found {
  _Found(this.start, this.end, this.numbers);

  final int start;
  final int end;
  final _Numbers numbers;
}

class _Form {
  const _Form(this.pattern, this.read);

  final RegExp pattern;

  /// `null` when the marker is there but is not accepted (a decreasing or too
  /// long range): then the whole name is not grouped.
  final _Numbers? Function(RegExpMatch match) read;
}

// A marker sits between two boundaries: no letters or digits attached, except
// its chain of episodes. It is what keeps `x264` and `1920x1080` out.
const _before = r'(?<![A-Za-z0-9])';
const _after = r'(?![A-Za-z0-9])';
const _separator = r'[._\s-]';
const _episodeWord = r'(?:episode|episodio|puntata|ep)';

RegExp _marker(String body) =>
    RegExp('$_before$body$_after', caseSensitive: false);

final _forms = [
  // `S01E05`, `S01.E05`, and the chains `S01E05E06`, `S01E05-E06`, `S01E05-06`.
  // A chain wants the `E` or an attached hyphen: `S01E05.1080p` is not a
  // second episode.
  _Form(
    _marker(
      r'S(?<s>\d{1,2})'
      '$_separator?'
      r'E(?<e>\d{1,3})(?<chain>(?:(?:[._\s-]?E|-E?)\d{1,3})*)',
    ),
    (match) => _range(int.parse(match.namedGroup('s')!), [
      int.parse(match.namedGroup('e')!),
      ..._numbersIn(match.namedGroup('chain')!),
    ]),
  ),
  // `1x05`, `01x105`: the season with one or two digits, the episode with two
  // or three, and the chains `1x05-06`, `1x05&06`. `1920x1080`, `2x2019` and
  // `1x1` fail on the widths. A `264` or `265` after the `x` is a codec: it is
  // what remains of the audio attached to the codec (`DD5.1x264`,
  // `AAC2.0x265`). The `5.` before is not looked at: it would also exclude
  // `S01E05.1x06`, which is a disagreement and not a name to read.
  _Form(
    _marker(
      r'(?<s>\d{1,2})x(?!26[45](?!\d))(?<e>\d{2,3})'
      r'(?<chain>(?:[-&]\d{2,3})*)',
    ),
    (match) => _range(int.parse(match.namedGroup('s')!), [
      int.parse(match.namedGroup('e')!),
      ..._numbersIn(match.namedGroup('chain')!),
    ]),
  ),
  // `Season 1 Episode 5`, `Stagione 1 Ep. 5`, `S01.Episode.5`: the `S` wants a
  // separator before the word, because `S01E05` is already the first form.
  _Form(
    _marker(
      r'(?:season|stagione|S(?=\d{1,2}[._\s-]))'
      '$_separator*'
      r'(?<s>\d{1,2})'
      '$_separator*$_episodeWord$_separator*'
      r'(?<e>\d{1,3})',
    ),
    (match) => _range(int.parse(match.namedGroup('s')!), [
      int.parse(match.namedGroup('e')!),
    ]),
  ),
  // `S3 -01-`: the season and the episode between two hyphens, in a series of
  // names from the survey that no other form reads; nothing else has this
  // shape.
  _Form(
    _marker(r'S(?<s>\d{1,2})\s+-(?<e>\d{2,3})-'),
    (match) => _range(int.parse(match.namedGroup('s')!), [
      int.parse(match.namedGroup('e')!),
    ]),
  ),
  // `- 4 x 22 -`: only between two ` - `. A `3 x 50` alone is often a
  // collection (three discs of fifty), not an episode.
  _Form(
    _marker(r'(?<=\s-\s)(?<s>\d{1,2})\sx\s(?<e>\d{2,3})(?=\s-\s)'),
    (match) => _range(int.parse(match.namedGroup('s')!), [
      int.parse(match.namedGroup('e')!),
    ]),
  ),
  // `- 0103 - Lord Snow`, `- 0704` at the end: the zero, the season (1–9) and
  // the two-digit episode, only between two ` - ` or between ` - ` and the end.
  // The leading zero keeps out years and `1080`. Accepted risk: a date written
  // this way (`Talk Show - 0612 - Ospite`) reads as S6E12, and `- 0100 -` as
  // an extra.
  _Form(
    RegExp(r'(?<=\s-\s)0(?<s>[1-9])(?<e>\d\d)(?=\s-\s|\s*$)'),
    (match) => _range(int.parse(match.namedGroup('s')!), [
      int.parse(match.namedGroup('e')!),
    ]),
  ),
  // `Ep.05`, `Episodio 5`: without a season only words written in full count,
  // never an `E05` alone, which looks like too many release tags.
  _Form(
    _marker(
      '$_episodeWord$_separator*'
      r'(?<e>\d{1,3})',
    ),
    (match) => _range(null, [int.parse(match.namedGroup('e')!)]),
  ),
];

Iterable<int> _numbersIn(String chain) =>
    RegExp(r'\d+').allMatches(chain).map((match) => int.parse(match[0]!));

// A file with several episodes covers at most four, in ascending order:
// otherwise it is more likely the name was misread.
_Numbers? _range(int? season, List<int> episodes) {
  for (var i = 1; i < episodes.length; i++) {
    if (episodes[i] <= episodes[i - 1]) return null;
  }
  if (episodes.last - episodes.first >= 4) return null;
  return (season: season, first: episodes.first, last: episodes.last);
}

(String, int?) _titleAndYear(String prefix, {required bool usesSpaces}) {
  // `9.12 The walking dead`, `(275.0) Doctor Who`, `(Anime-Ita) Naruto`: a
  // leading number with a dot or comma, or a round bracket at the start of the
  // name followed by a space that holds a number or a hyphen, belong to whoever
  // put the file online, not to the title; they are removed before the dots
  // become spaces. `(Des)encanto` and `(The Office) 1x01` stay;
  // `(500) Days of Summer` loses the `(500)`, and that is accepted.
  var title = prefix
      .replaceFirst(_leadingCounter, '')
      .replaceAll(releaseNoise, ' ')
      .replaceAll(_languageTags, ' ')
      .replaceAll(RegExp('[._]'), ' ');
  // A leading track number (`11 - I Simpson - 12x01`, `11-I.Simpson.12x01`)
  // makes the title unreadable: the number cannot be removed, because «24» is
  // a series. It is checked before the hyphens become spaces, while they still
  // separate it from the title.
  if (_leadingTrackNumber.hasMatch(title)) return ('', null);
  if (!usesSpaces) title = title.replaceAll('-', ' ');
  // `(DivX - ITA] - Il trono di spade`: brackets without their partner and
  // leading punctuation are not the title.
  title = _trimmed(
    _withoutUnbalancedBrackets(title).replaceAll(_leadingPunctuation, ''),
  );
  final year = _trailingYear.firstMatch(title);
  if (year == null) return (title, null);
  final rest = _trimmed(title.substring(0, year.start));
  // A title that is only a year stays a title.
  if (rest.isEmpty) return (title, null);
  return (rest, int.parse(year.namedGroup('year')!));
}

String _trimmed(String text) => text
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceAll(RegExp(r'^[\s-]+|[\s-]+$'), '');

/// [text] without the round and square brackets that have no partner.
String _withoutUnbalancedBrackets(String text) {
  const closing = {'(': ')', '[': ']'};
  final open = <int>[];
  final unbalanced = <int>{};
  for (var i = 0; i < text.length; i++) {
    final char = text[i];
    if (closing.containsKey(char)) {
      open.add(i);
    } else if (char == ')' || char == ']') {
      if (open.isNotEmpty && closing[text[open.last]] == char) {
        open.removeLast();
      } else {
        unbalanced.add(i);
      }
    }
  }
  unbalanced.addAll(open);
  return [
    for (var i = 0; i < text.length; i++)
      if (!unbalanced.contains(i)) text[i],
  ].join();
}

final _leadingCounter = RegExp(
  r'^\s*(?:\d+[.,]\d+\s|\((?:\d+(?:[.,]\d+)?|[^()]*-[^()]*)\)(?=\s))',
);

final _leadingPunctuation = RegExp(r'^[^\p{L}\p{N}]+', unicode: true);

// A letter after the hyphen: `9-1-1` is a title, not a track.
final _leadingTrackNumber = RegExp(r'^\s*\d{1,3}\s*-\s*\p{L}', unicode: true);

final _trailingYear = RegExp(r'(?:^|\s)\(?(?<year>(?:19|20)\d\d)\)?$');

final _markerLeftover = RegExp(
  r'(?:^|\s)(?:S\d{1,2}|E\d+)$',
  caseSensitive: false,
);

// Language tags are not the title: `Some.Show.ITA.S01E05` and
// `Some.Show.S01E05.ITA` are the same series, and so is `Some.Show.FRENCH`.
// Removing them from the title is all that is done with them: it is noise to
// remove, never a classification. They do not say which card a file goes to,
// nor which file represents it, and no language is worth more than another:
// the list wants the common tags of the most widespread languages, not those
// of whoever wrote the app (docs/plans/series_grouping_v2.md, *Revised
// 2026-11-18*). Whole words only, and no tags that are also common words of a
// title: `es`, `en`, `it`, `nl`, `pt`, `por`, `tur` stay.
final _languageTags = _marker(
  '(?:subs?$_separator?(?:$_languageTagWords)'
  '|(?:$_languageTagWords)subs?'
  '|$_languageTagWords|subs?|multi|dual)',
);

const _languageTagWords =
    'ita|italian|italiano|eng|english|spa|spanish|castellano|esp|español'
    '|espanol|latino|french|truefrench|vostfr|vff|vf|german|deutsch|ger'
    '|portuguese|pt-br|dublado|legendado|russian|rus|japanese|jpn|korean'
    '|kor|chinese|chs|cht|polish|pldub|dutch|turkish|arabic|hindi|swedish'
    '|nordic';

/// The words of [text] in lowercase, split on everything that is not a letter
/// or a digit: `Dr. House` has `dr` and `house`, `Clitterhouse` has no `house`.
///
/// Without accents: whoever searches «pokemon» or «citta» means «Pokémon» and
/// «Città».
List<String> wordsOf(String text) => [
  for (final word in _wordRun.allMatches(_withoutAccents(text.toLowerCase())))
    word[0]!,
];

// Letters and digits of every alphabet: so `Vita` has no `ita`, and
// `Clitterhouse` has no `house`.
final _wordRun = RegExp(r'[\p{L}\p{N}]+', unicode: true);

/// The words of the search [query] that count to keep a result at the top
/// (docs/plans/series_grouping_v2.md, *Revised 2026-11-18*): all of them, short
/// ones included, without a list of articles of this or that language; minus
/// what no title can have, because the parser reads it as structure and removes
/// it: the markers (`s01`, `1x05`, `e05`, `ep`, `stagione`…), bare numbers, the
/// release tags and those the title cleanup removes ([_languageTags]). With
/// «trono di spade ita» every series ended up under «Altri risultati», because
/// its title no longer has `ita`.
///
/// Short words count: with «dr house» it is `dr` that separates the doctor from
/// «House of the Dragon». An article searched for and missing from the name
/// («il trono di spade» against `Trono.di.Spade`) is let miss by the grouping
/// threshold, two thirds of the words.
Set<String> meaningfulWordsOf(String query) => {
  for (final word in wordsOf(query))
    if (!_isStructure(word)) word,
};

bool _isStructure(String word) =>
    _structureWord.hasMatch(word) ||
    releaseNoise.hasMatch(word) ||
    _languageTags.hasMatch(word);

final _structureWord = RegExp(
  r'^(?:\d+|s\d{1,2}(?:e\d{1,3})*|\d{1,2}x\d{1,3}|e\d{1,3}'
  r'|ep\d{0,3}|episode|episodio|puntata|season|stagione)$',
);

String _withoutAccents(String text) => text.replaceAllMapped(
  _accented,
  (match) => _plainLetters[_accentedLetters.indexOf(match[0]!)],
);

// The accented letters of the Latin languages and, at the same position, their
// letter without the accent.
const _accentedLetters = 'àáâäãåèéêëìíîïòóôöõùúûüçñýÿ';
const _plainLetters = 'aaaaaaeeeeiiiiooooouuuucnyy';

final _accented = RegExp('[$_accentedLetters]');
