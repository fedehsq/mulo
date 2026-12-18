import 'package:amule_api/models.dart';

import '../models/download_button_state.dart';
import '../models/search_groups.dart';

/// The files «Scarica N episodi» would start, in episode order
/// (docs/plans/series_grouping.md, *«Download the season»*).
///
/// One per episode, the one that represents it, and only if the button of
/// each of its files would say «Scarica»: an episode one of whose files, the
/// representative or another version, is already queued, requested or
/// downloaded is skipped, with the same rule as the button
/// ([downloadButtonStateFor], [otherVersionTaken]). All the files and not just
/// the representative: the state no longer picks the representative, and
/// another version taken by hand must not start this one too. A file with
/// several episodes is skipped when each of its episodes has a file of its
/// own: they would be the same episodes twice. No rule on languages: the
/// season may mix them, and each file's name says so. The extras (episode 0,
/// `E00-E01`) stay with their own button: «Scarica N episodi» promises
/// episodes, not recaps.
List<SearchResultItem> seasonDownloadsOf(
  SeasonGroup season,
  List<DownloadItem>? downloads,
  Set<String> requested,
) {
  final singles = {
    for (final episode in season.episodes)
      if (episode.first == episode.last) episode.first,
  };
  return [
    for (final episode in season.episodes)
      if (!episode.isExtra &&
          !_coveredBySingles(episode, singles) &&
          downloadButtonStateFor(
                episode.representative,
                downloads,
                requested,
              ) ==
              DownloadButtonState.available &&
          !otherVersionTaken(episode, downloads, requested))
        episode.representative,
  ];
}

bool _coveredBySingles(EpisodeGroup episode, Set<int> singles) =>
    episode.first != episode.last &&
    [
      for (var number = episode.first; number <= episode.last; number++) number,
    ].every(singles.contains);
