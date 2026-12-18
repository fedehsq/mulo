import 'package:amule_player/amule_player.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../../l10n/l10n.dart';
import '../../../theme/tv_metrics.dart';

/// The player's colours and measures, from the TV's tokens and metrics: the
/// player package has no theme of its own. The background is pure black, not
/// the phone's almost black: it paints the bars around a video narrower than
/// the screen.
PreviewPlayerStyle playerStyle(BuildContext context) {
  final textTheme = Theme.of(context).textTheme;
  return PreviewPlayerStyle(
    background: AppTokens.playerLetterbox,
    foreground: AppTokens.onPlayer,
    unavailableTrack: AppTokens.playerTrack,
    availableTrack: AppTokens.accent,
    played: AppTokens.accentBright,
    thumb: AppTokens.onPlayer,
    waitingIndicator: AppTokens.accentBright,
    focusedThumb: AppTokens.accentBright,
    barHeight: TvMetrics.playerBarHeight,
    thumbRadius: TvMetrics.playerThumbSize / 2,
    focusedThumbRadius: TvMetrics.playerFocusedThumbSize / 2,
    controlsPadding: const EdgeInsets.symmetric(
      horizontal: TvMetrics.safeHorizontal,
      vertical: TvMetrics.safeVertical,
    ),
    gap: TvMetrics.spaceMd,
    iconSize: TvMetrics.iconLg,
    minTapTarget: TvMetrics.minTarget,
    timeTextStyle: textTheme.labelLarge!.copyWith(color: AppTokens.onPlayer),
    // The error's light pink: on the dark background full red does not read.
    errorTextStyle: textTheme.bodyLarge!.copyWith(color: AppTokens.dangerSoft),
    // Over the video, which takes the whole screen: on a television every band
    // around the video shows.
    controlsScrim: AppTokens.playerScrim,
  );
}

/// The player's texts, translated.
PreviewPlayerLabels playerLabels(AppLocalizations l10n) => PreviewPlayerLabels(
  play: l10n.playerPlay,
  pause: l10n.playerPause,
  waiting: l10n.playerBuffering,
  seekBar: l10n.playerSeekBar,
  error: l10n.playerError,
  formatTime: (time) => playerTimeText(l10n, time),
);

/// A point in the file: `m:ss` under an hour, `h:mm:ss` from an hour up. The
/// digits written by hand: the language's number format would group them.
String playerTimeText(AppLocalizations l10n, Duration time) {
  String twoDigits(int value) => value.toString().padLeft(2, '0');
  final seconds = twoDigits(time.inSeconds.remainder(60));
  if (time.inHours < 1) return l10n.playerTime('${time.inMinutes}', seconds);
  return l10n.playerTimeHours(
    '${time.inHours}',
    twoDigits(time.inMinutes.remainder(60)),
    seconds,
  );
}
