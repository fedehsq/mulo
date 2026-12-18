import 'package:meta/meta.dart';
import 'package:mulo_shared/models/phone_playback_state.dart';

/// A phone's file in the player, as the TV shows it: the playback state, and
/// whether it stopped because the app went to the background.
@immutable
class TvPlayback {
  const TvPlayback(this.playback, {this.suspended = false});

  final PhonePlaybackState playback;

  /// Closed by `PhonePlaybacks.suspend`: the player is gone, and the screen
  /// offers «Riprendi».
  final bool suspended;
}
