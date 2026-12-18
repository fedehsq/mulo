import 'package:amule_api/models.dart';

import '../models/search_groups.dart';
import 'episode_names.dart';

/// The results of a search gathered into series → seasons → episodes
/// (docs/plans/series_grouping.md, *Grouping*): one series per title, with the
/// files of every language, without rules on languages
/// (docs/plans/series_grouping_v2.md, *Revised 2026-11-18*).
///
/// [results] are those already past the anti-fake filter, in the daemon's
/// order. Each result appears once in the output, alone or inside a series; a
/// series takes the place of its best-placed file, and the other results stay
/// where they were.
///
/// The entries missing a word of [query] drop below the others, after an
/// [OtherResultsDivider] (docs/plans/series_grouping_v2.md, *Revised
/// 2026-11-18*).
List<SearchEntry> groupSearchResults(
  List<SearchResultItem> results, {
  required String query,
}) {
  final candidates = <SearchResultItem, _Candidate>{};
  for (final item in results) {
    // Videos only: an archive called `…S01E01…` is often the whole season,
    // not episode 1.
    if (item.fileType != SearchResultFileType.video) continue;
    final marker = episodeMarkerOf(item.name);
    if (marker == null) continue;
    candidates[item] = _Candidate(marker);
  }

  // An absolute number (`Naruto Shippuden - 515 - …`) is an episode only if at
  // least three files of the same title write it that way, with at least two
  // different numbers: three copies of `Fahrenheit 451 - …` or of `The 100 - …`
  // are a film or a series with the number in its title, not episode 451.
  // The thresholds are re-checked at every read: with the third file arrived,
  // those that were cards become a series.
  final absoluteByTitle = <String, List<int>>{};
  for (final candidate in candidates.values) {
    if (!candidate.marker.absolute) continue;
    absoluteByTitle
        .putIfAbsent(candidate.normalizedTitle, () => [])
        .add(candidate.marker.first);
  }
  bool absoluteCounts(String title) {
    final numbers = absoluteByTitle[title]!;
    return numbers.length >= 3 && numbers.toSet().length >= 2;
  }

  candidates.removeWhere(
    (_, candidate) =>
        candidate.marker.absolute && !absoluteCounts(candidate.normalizedTitle),
  );

  // The year splits a title only when two different years claim the same
  // episodes, at least two: two different series with the same name. A single
  // episode is not enough, because a file with the wrong year blew a card
  // apart mid-search.
  // Otherwise it does not count, because files write it at random (the first
  // season's year, the file's season's, none): `Juego De Tronos (2011) 1x03`
  // and `(2019) 8x01` are one series. Accepted risk: a remake and the original
  // without an episode in common among the results end up in a single card.
  final splitTitles = _titlesSplitByYear(candidates.values);
  final membersBySeries = <String, List<SearchResultItem>>{};
  final yearOfSeries = <String, int?>{};
  final seriesOf = <SearchResultItem, String>{};
  for (final item in results) {
    final candidate = candidates[item];
    if (candidate == null) continue;
    final title = candidate.normalizedTitle;
    // Split by year, those without a year stay apart, because it is not known
    // which series they belong to. The key without a year stays the same when
    // a title is not split, so a read that brings the first file with the year
    // does not change the key of a series already open.
    final year = splitTitles.contains(title) ? candidate.marker.year : null;
    final key = '$title|${year ?? ''}';
    membersBySeries.putIfAbsent(key, () => []).add(item);
    yearOfSeries[key] = year;
    seriesOf[item] = key;
  }

  final entries = <SearchEntry>[];
  final emitted = <String>{};
  for (final item in results) {
    final key = seriesOf[item];
    final members = key == null ? null : membersBySeries[key]!;
    // A series of a single file goes back to being a card: a group of one is
    // one more tap for nothing.
    if (members == null || members.length < 2) {
      entries.add(SingleResult(item));
    } else if (emitted.add(key!)) {
      entries.add(_series(key, yearOfSeries[key], members, candidates));
    }
  }
  return _relevantFirst(entries, query);
}

/// First the entries that have enough of the words of [query] that count
/// ([meaningfulWordsOf]), then, after an [OtherResultsDivider], the others;
/// each of the two parts in its own order. A series is read from its title, a
/// file from the title its card shows.
///
/// Enough is at least two thirds, rounded up: with one or two words all of
/// them, with three two, with four three. With «dr house» the first card was
/// «House Of The Dragon», more widespread than any episode of the doctor: it
/// lacks `dr`, and out of two words two are needed. With «il trono di spade»
/// `Trono.di.Spade` lacks only the article, and three out of four are enough:
/// without a list of articles of this or that language, it is the threshold
/// that lets them be missing.
List<SearchEntry> _relevantFirst(List<SearchEntry> entries, String query) {
  final wanted = meaningfulWordsOf(query);
  if (wanted.isEmpty) return entries;
  final needed = (2 * wanted.length + 2) ~/ 3;
  bool relevant(SearchEntry entry) {
    final words = wordsOf(switch (entry) {
      SingleResult(:final item) => humanizedTitleOf(item.name),
      SeriesGroup(:final title) => title,
      OtherResultsDivider() => '',
    }).toSet();
    return wanted.where(words.contains).length >= needed;
  }

  final first = entries.where(relevant).toList();
  final others = entries.where((entry) => !relevant(entry)).toList();
  if (first.isEmpty || others.isEmpty) return entries;
  return [...first, const OtherResultsDivider(), ...others];
}

/// The titles in which two different years claim the same episodes (season and
/// number), at least two different episodes; the extras do not count, because
/// specials of different years often all have number 0.
Set<String> _titlesSplitByYear(Iterable<_Candidate> candidates) {
  final yearOfClaim = <(String, int?, int), int>{};
  final clashes = <String, Set<(int?, int)>>{};
  for (final candidate in candidates) {
    final marker = candidate.marker;
    if (marker.year == null || marker.first == 0) continue;
    for (var number = marker.first; number <= marker.last; number++) {
      final title = candidate.normalizedTitle;
      final year = yearOfClaim.putIfAbsent((
        title,
        marker.season,
        number,
      ), () => marker.year!);
      if (year != marker.year) {
        clashes.putIfAbsent(title, () => {}).add((marker.season, number));
      }
    }
  }
  return {
    for (final MapEntry(key: title, value: episodes) in clashes.entries)
      if (episodes.length >= 2) title,
  };
}

class _Candidate {
  _Candidate(this.marker) : normalizedTitle = wordsOf(marker.title).join(' ');

  final EpisodeMarker marker;

  /// The title's words, without capitals, accents or punctuation: the series,
  /// up to the year. `The Office (US)` and `The Office US`, `Night-Owl` and
  /// `Night Owl`, `Berlín` and `Berlin` are the same; the title shown stays as
  /// the files write it.
  final String normalizedTitle;
}

SeriesGroup _series(
  String key,
  int? year,
  List<SearchResultItem> members,
  Map<SearchResultItem, _Candidate> candidates,
) {
  final title = _mostFrequentSpelling([
    for (final item in members) candidates[item]!.marker.title,
  ]);
  // With a single numbered season, the episodes that do not state one are its
  // own: `Chernobyl - Puntata 5 di 5` next to `Chernobyl.1x05` is episode 5,
  // not a second row. Not the extras, which stay where they are, nor absolute
  // numbers, which are not the number of an episode within a season.
  // Intended: when a second season arrives, the folded episodes go back among
  // those without a season. There absolute numbers and relative `Ep.05` can
  // sit together, and «Scarica N episodi» takes them all.
  final numberedSeasons = {
    for (final item in members)
      if (candidates[item]!.marker.season case final season?)
        if (season != 0) season,
  };
  final onlySeason = numberedSeasons.length == 1
      ? numberedSeasons.single
      : null;
  final byEpisode = <(int?, int, int), List<SearchResultItem>>{};
  for (final item in members) {
    final marker = candidates[item]!.marker;
    final season =
        marker.season ??
        (marker.absolute || marker.first == 0 ? null : onlySeason);
    byEpisode
        .putIfAbsent((season, marker.first, marker.last), () => [])
        .add(item);
  }
  final bySeason = <int?, List<EpisodeGroup>>{};
  for (final MapEntry(key: (season, firstEpisode, lastEpisode), value: files)
      in byEpisode.entries) {
    final representative = _representativeOf(files);
    bySeason
        .putIfAbsent(season, () => [])
        .add(
          EpisodeGroup(
            season: season,
            first: firstEpisode,
            last: lastEpisode,
            representative: representative,
            variants: [
              for (final file in files)
                if (!identical(file, representative)) file,
            ],
          ),
        );
  }
  // Seasons and episodes in ascending order; the episodes without a season
  // last.
  final seasons = bySeason.keys.toList()
    ..sort((a, b) => (a ?? 1000).compareTo(b ?? 1000));
  return SeriesGroup(
    key: key,
    title: year == null ? title : '$title $year',
    seasons: [
      for (final season in seasons)
        SeasonGroup(
          season: season,
          episodes: bySeason[season]!
            ..sort(
              (a, b) => a.first != b.first
                  ? a.first.compareTo(b.first)
                  : a.last.compareTo(b.last),
            ),
        ),
    ],
    fileCount: members.length,
  );
}

/// The spelling of the title most files use; on a tie, that of the best-placed
/// file. [spellings] are in the daemon's order. Without this, a series was
/// called «Il trono di spade» next to sister «Il Trono Di Spade» just because
/// its first file wrote it that way.
String _mostFrequentSpelling(List<String> spellings) {
  final counts = <String, int>{};
  for (final spelling in spellings) {
    counts[spelling] = (counts[spelling] ?? 0) + 1;
  }
  // A map's keys keep insertion order: the first with the highest count is the
  // best placed.
  var best = spellings.first;
  for (final MapEntry(key: spelling, value: count) in counts.entries) {
    if (count > counts[best]!) best = spelling;
  }
  return best;
}

/// The most available; on a tie, the order of the results (the sources).
/// No choice of quality nor of language from the name: 1080p is not "better"
/// on a phone with little space, and the right language is the searcher's.
///
/// The file's state (queued, downloaded) does not count, and it used to:
/// «Scarica» on another version made it the representative at the next read,
/// and the episode's row and the version's swapped under the finger (Galaxy,
/// 2026-11-17). A queued version stays in its place and says «In coda» there;
/// «Scarica N episodi» skips the episode all the same (`seasonDownloadsOf`
/// looks at all its files).
SearchResultItem _representativeOf(List<SearchResultItem> files) {
  var best = files.first;
  for (final file in files.skip(1)) {
    if (availabilityOf(file).index > availabilityOf(best).index) best = file;
  }
  return best;
}
