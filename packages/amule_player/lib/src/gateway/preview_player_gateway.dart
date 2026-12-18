import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../models/preview_format.dart';
import '../models/preview_playback.dart';

/// The preview player, as its users see it.
///
/// An interface because the real player loads libmpv, which a `flutter test`
/// does not have: UI tests use `FakePreviewPlayerGateway`.
abstract interface class PreviewPlayerGateway {
  ValueListenable<PreviewPlayback> get playback;

  /// Opens [url] and starts from [start].
  ///
  /// Never throws: a failed open arrives as [PreviewPlayback.error], which
  /// ends the wait. The caller need not await the result, as the bar does
  /// with [reloadAt].
  ///
  /// [expectsVideo]: whether the file is a video, as its source says. A
  /// player that can be refused a file (`amule_player_media3`'s, which falls
  /// back to mpv) needs it to tell a video track it could not read from an
  /// audio file; mpv plays whatever it finds and ignores it. True by
  /// default, the safe side: a missing video track then counts as a refusal.
  Future<void> open(
    Uri url, {
    required PreviewFormat format,
    Duration start = Duration.zero,
    bool expectsVideo = true,
  });

  /// Reopens the same file from [position], instead of a seek.
  ///
  /// While the server holds a read on a missing stretch, mpv serves no seek,
  /// not even towards data already on disk: reloading the file from another
  /// point shows the first frame in 60-130 ms.
  ///
  /// Like [open], it never throws: the error arrives in [playback].
  Future<void> reloadAt(Duration position);

  Future<void> playOrPause();

  /// Stops reading and playing: the file closes, and the player stays ready
  /// for a new [open]. For when the URL is about to go away.
  Future<void> stop();

  /// The video picture; for audio, an empty area.
  Widget buildVideo(BuildContext context);

  Future<void> dispose();
}
