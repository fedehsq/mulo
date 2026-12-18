import 'package:amule_player/amule_player.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../l10n/l10n.dart';
import '../../theme/app_metrics.dart';

/// Colours and measures of the preview's player, from the tokens and the
/// metrics: the player package has no theme of its own.
///
/// The background is the player's near-black, not the app's light background
/// nor the brand blue: a video on a light background has glaring edges, and
/// on solid blue the screen looked like a test page (see
/// [AppTokens.playerSurface]).
PreviewPlayerStyle previewPlayerStyle(BuildContext context) =>
    PreviewPlayerStyle(
      background: AppTokens.playerSurface,
      foreground: AppTokens.onPlayer,
      unavailableTrack: AppTokens.playerTrack,
      availableTrack: AppTokens.accent,
      played: AppTokens.accentBright,
      thumb: AppTokens.onPlayer,
      waitingIndicator: AppTokens.accentBright,
      focusedThumb: AppTokens.accentBright,
      barHeight: AppMetrics.progressBarHeight,
      thumbRadius: AppMetrics.seekThumbSize / 2,
      focusedThumbRadius: AppMetrics.seekFocusedThumbSize / 2,
      controlsPadding: const EdgeInsets.symmetric(
        horizontal: AppMetrics.spaceLg,
        vertical: AppMetrics.spaceSm,
      ),
      gap: AppMetrics.spaceSm,
      iconSize: AppMetrics.iconLg,
      minTapTarget: AppMetrics.minTapTarget,
      timeTextStyle: Theme.of(
        context,
      ).textTheme.labelMedium!.copyWith(color: AppTokens.onPlayer),
      // The error's light pink and not red: on the dark background solid red
      // cannot be read.
      errorTextStyle: Theme.of(
        context,
      ).textTheme.bodyMedium!.copyWith(color: AppTokens.dangerSoft),
    );

/// The player's texts, translated.
PreviewPlayerLabels previewPlayerLabels(AppLocalizations l10n) =>
    PreviewPlayerLabels(
      play: l10n.previewPlay,
      pause: l10n.previewPause,
      waiting: l10n.previewBuffering,
      seekBar: l10n.previewSeekBar,
      error: l10n.previewPlayerError,
      formatTime: (time) => previewTimeText(l10n, time),
    );

/// An instant of the file as a viewer reads it: `m:ss` under an hour,
/// `h:mm:ss` from an hour up — nobody reads «162:22» for a film of almost
/// three hours.
///
/// The digits written by hand: the language's number format would group
/// them, and a preview over a thousand minutes would become «1.234:05».
String previewTimeText(AppLocalizations l10n, Duration time) {
  String twoDigits(int value) => value.toString().padLeft(2, '0');
  final seconds = twoDigits(time.inSeconds.remainder(60));
  if (time.inHours < 1) return l10n.previewTime('${time.inMinutes}', seconds);
  return l10n.previewTimeHours(
    '${time.inHours}',
    twoDigits(time.inMinutes.remainder(60)),
    seconds,
  );
}
