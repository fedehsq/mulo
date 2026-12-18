import 'package:amule_api/models.dart';

/// The downloads in progress in the order they are shown: the furthest along
/// first.
///
/// The percentage is compared as an integer, as the model gives it and the
/// card writes it: compared with decimals, two files arriving together would
/// swap places at every read, and a list that jumps under the finger is worse
/// than an unsorted one. This way one overtakes the other only when the figure
/// on screen says so; on a tie the name decides, then the hash, which never
/// change.
///
/// Paused files go after those the engine is working on: the person stopped
/// them, and at the top they would cover the ones that move. A file stopped by
/// a problem (disk full, corrupted) stays among the others: it asks for an
/// action, and at the bottom nobody would see it.
///
/// The API (`GET /downloads?sort=progress.percent`) can sort by itself, but
/// with decimals and without the pause: the order is a presentation choice, and
/// it lives here.
List<DownloadItem> downloadsInProgressOrder(Iterable<DownloadItem> items) =>
    [...items]..sort(_compare);

int _compare(DownloadItem a, DownloadItem b) {
  final byPause = (a.isPaused ? 1 : 0).compareTo(b.isPaused ? 1 : 0);
  if (byPause != 0) return byPause;
  final byProgress = b.progressPercent.compareTo(a.progressPercent);
  if (byProgress != 0) return byProgress;
  final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
  if (byName != 0) return byName;
  return a.hash.compareTo(b.hash);
}
