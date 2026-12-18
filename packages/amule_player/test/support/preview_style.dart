import 'package:amule_player/amule_player.dart';
import 'package:material_ui/material_ui.dart';

/// Test style and texts: arbitrary values, distinct from one another.
const testStyle = PreviewPlayerStyle(
  background: Color(0xFF000000),
  foreground: Color(0xFFFFFFFF),
  unavailableTrack: Color(0xFF444444),
  availableTrack: Color(0xFF888888),
  played: Color(0xFF00BCD4),
  thumb: Color(0xFFFFFFFF),
  waitingIndicator: Color(0xFF00BCD4),
  focusedThumb: Color(0xFFFF9800),
  barHeight: 4,
  thumbRadius: 8,
  focusedThumbRadius: 12,
  controlsPadding: EdgeInsets.zero,
  gap: 8,
  iconSize: 24,
  minTapTarget: 48,
  timeTextStyle: TextStyle(),
  errorTextStyle: TextStyle(),
);

/// The same, with the controls over the video.
const testOverlayStyle = PreviewPlayerStyle(
  background: Color(0xFF000000),
  foreground: Color(0xFFFFFFFF),
  unavailableTrack: Color(0xFF444444),
  availableTrack: Color(0xFF888888),
  played: Color(0xFF00BCD4),
  thumb: Color(0xFFFFFFFF),
  waitingIndicator: Color(0xFF00BCD4),
  focusedThumb: Color(0xFFFF9800),
  barHeight: 4,
  thumbRadius: 8,
  focusedThumbRadius: 12,
  controlsPadding: EdgeInsets.zero,
  gap: 8,
  iconSize: 24,
  minTapTarget: 48,
  timeTextStyle: TextStyle(),
  errorTextStyle: TextStyle(),
  controlsScrim: Color(0xCC000000),
);

final testLabels = PreviewPlayerLabels(
  play: 'PLAY-LABEL',
  pause: 'PAUSE-LABEL',
  waiting: 'WAITING-LABEL',
  seekBar: 'SEEK-LABEL',
  error: 'ERROR-LABEL',
  formatTime: (value) => 'T${value.inSeconds}',
);
