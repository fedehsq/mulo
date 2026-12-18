import 'package:amule_api/models.dart';

import 'search_groups.dart';

/// What is known about a result, regardless of the tap on the button.
enum DownloadButtonState { available, requested, queued, alreadyDownloaded }

/// The state of the Scarica button, from what the engine says.
///
/// The downloads list counts more than the result's `status`: it is fresher,
/// because the result is re-read only when the search changes. A result that
/// says `queued` with the list read and without that file is a cancelled
/// download: it must go back to «Scarica», not stay «In coda» until the next
/// read.
DownloadButtonState downloadButtonStateFor(
  SearchResultItem item,
  List<DownloadItem>? downloads,
  Set<String> requested,
) {
  final hash = item.hash.toLowerCase();
  for (final download in downloads ?? const <DownloadItem>[]) {
    if (download.hash.toLowerCase() == hash) {
      return download.isCompleted
          ? DownloadButtonState.alreadyDownloaded
          : DownloadButtonState.queued;
    }
  }
  if (requested.contains(hash)) return DownloadButtonState.requested;
  return switch (item.status) {
    SearchResultStatus.queued || SearchResultStatus.queuedCanceled =>
      downloads == null
          ? DownloadButtonState.queued
          : DownloadButtonState.available,
    // `already_downloaded` also holds for a file removed from the list long
    // ago: with the list in hand (`/downloads` plus `/shared`) and without that
    // file, it can be downloaded again, and the engine accepts it
    // (`IsFileExisting` looks only at the shared ones).
    SearchResultStatus.downloaded =>
      downloads == null
          ? DownloadButtonState.alreadyDownloaded
          : DownloadButtonState.available,
    SearchResultStatus.fresh || SearchResultStatus.canceled =>
      item.alreadyDownloaded && downloads == null
          ? DownloadButtonState.alreadyDownloaded
          : DownloadButtonState.available,
  };
}

/// Whether another version of [episode], not the one representing it, is
/// already queued, requested or downloaded: with the same rule as the button
/// ([downloadButtonStateFor]). The state does not pick the representative, so
/// that a tap does not move the rows; the episode's row says so with a note,
/// and «Scarica N episodi» skips the episode.
bool otherVersionTaken(
  EpisodeGroup episode,
  List<DownloadItem>? downloads,
  Set<String> requested,
) => episode.variants.any(
  (file) =>
      downloadButtonStateFor(file, downloads, requested) !=
      DownloadButtonState.available,
);
