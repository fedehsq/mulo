import 'package:amule_lan/models.dart';
import 'package:meta/meta.dart';

/// How far the playback of a phone's file has got.
enum PhonePlaybackPhase {
  opening,
  playing,
  notFound,
  revoked,
  fileGone,

  /// Someone pressed «Interrompi» on the phone: the player is stopped.
  /// Reopening reads the file list again, and that lifts the phone's block.
  stoppedByPhone,

  /// Something of ours did not start (the proxy, the keychain): retrying is
  /// reopening the screen.
  failed,
}

@immutable
class PhonePlaybackState {
  const PhonePlaybackState({required this.phase, this.file});

  final PhonePlaybackPhase phase;

  /// The file, as soon as the phone's list has returned it.
  final PhoneFile? file;
}
