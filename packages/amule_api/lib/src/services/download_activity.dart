import '../models/download_item.dart';

/// A downloads read compared with the earlier ones: the (lowercase) hashes
/// still to finish, and the files that have just finished.
typedef DownloadCompletions = ({
  Set<String> unfinished,
  List<DownloadItem> finished,
});

/// Which downloads have just finished, between the earlier reads and
/// [downloads].
///
/// [unfinished] is what this function returned for the previous read, empty
/// for the first one, which therefore announces nothing: a file already
/// finished when the app opens is not news, and announcing it at every start
/// would turn it into noise.
///
/// Finished means seen incomplete in one read and complete in a later one, not
/// necessarily the next: a file that disappears for one read while the engine
/// moves it to the shared files stays among those to finish, and is announced
/// all the same when it comes back complete. A cancelled one stays in the set
/// harmlessly: it will never come back complete.
DownloadCompletions downloadCompletions({
  required Set<String> unfinished,
  required List<DownloadItem> downloads,
}) {
  final pending = {...unfinished};
  final finished = <DownloadItem>[];
  for (final item in downloads) {
    final hash = item.hash.toLowerCase();
    if (!item.isCompleted) {
      pending.add(hash);
    } else if (pending.remove(hash)) {
      finished.add(item);
    }
  }
  return (unfinished: pending, finished: finished);
}

/// True when the engine is really downloading, or has someone to download
/// from: what is worth keeping the computer awake for.
///
/// The status alone is not enough: amuled says `downloading` even of a file
/// nobody has (zero sources, zero bytes), and a computer kept awake for days by
/// a file that cannot be found is worse than one that sleeps. Paused, stopped
/// or finished does not download; while hashing, allocating or completing it
/// works on the disk, and must be left to finish.
bool downloadsInProgress(List<DownloadItem> downloads) => downloads.any(
  (item) => switch (item.status) {
    DownloadStatus.downloading || DownloadStatus.waiting =>
      item.speedBytesPerSecond > 0 ||
          item.transferringSources > 0 ||
          item.totalSources - item.unavailableSources > 0,
    DownloadStatus.hashing ||
    DownloadStatus.allocating ||
    DownloadStatus.completing => true,
    DownloadStatus.paused ||
    DownloadStatus.stopped ||
    DownloadStatus.completed ||
    DownloadStatus.erroneous ||
    DownloadStatus.insufficientDisk ||
    DownloadStatus.unknown => false,
  },
);
