import 'package:amule_api/models.dart';

/// An entry of a search's results: a file on its own, or a series gathering the
/// episodes found.
sealed class SearchEntry {
  const SearchEntry();
}

/// Where the results missing a word of the search begin: the UI writes «Altri
/// risultati» there, so «Prima i più facili da scaricare» stays true in each of
/// the two parts. It is there only when both have something.
final class OtherResultsDivider extends SearchEntry {
  const OtherResultsDivider();
}

/// A result that is part of no series: it is shown as always.
final class SingleResult extends SearchEntry {
  const SingleResult(this.item);

  final SearchResultItem item;
}

/// The episodes of a series found in the results: a title, at least two files,
/// all in one card. No rules on languages: the app is for anyone, and the files
/// of every language sit together; each file's name says the rest
/// (docs/plans/series_grouping_v2.md, *Revised 2026-11-18*).
final class SeriesGroup extends SearchEntry {
  const SeriesGroup({
    required this.key,
    required this.title,
    required this.seasons,
    required this.fileCount,
  });

  /// What tells the series apart: the title's words (without capitals, accents
  /// or punctuation) and, only when two different years claim the same
  /// episode, the year. The UI uses it to keep open what the person opened
  /// between two reads of the same search, and it stays the same until that
  /// title is split by year: the arrival of the first file with the year, next
  /// to those without, does not change it.
  final String key;

  /// The title as most files of the series write it (on a tie, the best
  /// placed), with the year only when it splits two series with the same title.
  final String title;

  /// In ascending order; the episodes without a season last.
  final List<SeasonGroup> seasons;

  /// How many files, variants included.
  final int fileCount;

  /// How many episodes, not how many files: a file with episodes 5–6 and one
  /// with 5 make two episodes, not three. Extras are not episodes.
  int get episodeCount => {
    for (final season in seasons)
      for (final episode in season.episodes)
        if (!episode.isExtra)
          for (var number = episode.first; number <= episode.last; number++)
            (season.season, number),
  }.length;

  /// How many seasons: neither the specials (season 0) nor the episodes
  /// without a season count, because they are not a season of the series, nor
  /// does a season of extras only, which has no episodes; their groups are
  /// drawn all the same.
  int get seasonCount => seasons
      .where(
        (s) =>
            s.season != null &&
            s.season != 0 &&
            s.episodes.any((episode) => !episode.isExtra),
      )
      .length;

  /// The best availability among all the files of the series, variants
  /// included.
  ResultAvailability get bestAvailability => [
    for (final season in seasons)
      for (final episode in season.episodes) ...[
        episode.representative,
        ...episode.variants,
      ],
  ].map(availabilityOf).reduce((a, b) => a.index >= b.index ? a : b);
}

/// A season of a series: [season] is `null` for the episodes that do not state
/// it, `0` for the specials.
final class SeasonGroup {
  const SeasonGroup({required this.season, required this.episodes});

  final int? season;

  /// In ascending episode order.
  final List<EpisodeGroup> episodes;
}

/// An episode (or a file with several episodes, from [first] to [last]) and
/// the files that contain it.
final class EpisodeGroup {
  const EpisodeGroup({
    required this.season,
    required this.first,
    required this.last,
    required this.representative,
    required this.variants,
  });

  final int? season;
  final int first;
  final int last;

  /// The file to show for the episode: the most available, whatever the state
  /// of the files (queued, downloaded), so that a tap on «Scarica» does not
  /// move it.
  final SearchResultItem representative;

  /// The other files of the same episode, [representative] excluded, in the
  /// daemon's order.
  final List<SearchResultItem> variants;

  /// An episode 0, or a file starting from 0 (`E00-E01`): a recap, a
  /// behind-the-scenes, not an instalment. It is downloaded with its own
  /// button, never with the season, and it is not counted among the episodes.
  bool get isExtra => first == 0;
}
