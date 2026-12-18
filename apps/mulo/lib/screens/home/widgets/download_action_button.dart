import 'package:amule_api/models.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../../l10n/l10n.dart';
import '../../../models/download_button_state.dart';
import '../../../theme/app_metrics.dart';
import '../../../widgets/engine/engine_labels.dart';
import 'tap_area.dart';

/// A search result's Download button, in each of its states.
class DownloadActionButton extends HookWidget {
  const DownloadActionButton({
    required this.serverState,
    required this.onDownload,
    super.key,
  });

  final DownloadButtonState serverState;

  /// `null` if this result can no longer be downloaded.
  final Future<void> Function()? onDownload;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final sending = useState(false);

    Future<void> download(Future<void> Function() start) async {
      sending.value = true;
      try {
        await start();
      } on AmuleException catch (error) {
        if (!context.mounted) return;
        final detail = error is EngineRejectedException
            ? l10n.downloadStartFailed
            : actionErrorMessage(l10n, error);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(detail)));
      } finally {
        if (context.mounted) sending.value = false;
      }
    }

    // What the engine says wins over the tap. A single change, from «Scarica»
    // to «In coda»: while the request goes out the button stays «Scarica»,
    // disabled, and «Richiesto» (accepted, not yet among the downloads) is
    // shown as «In coda». Before, it went through «Un attimo…» with the
    // spinner, then «Richiesto», then «In coda», each as wide as it pleased,
    // and the episode row reflowed at every step (Galaxy, 2026-11-17).
    final (label, icon, foreground, background) = switch (serverState) {
      DownloadButtonState.queued || DownloadButtonState.requested => (
        l10n.actionDownloadQueued,
        Icons.schedule_outlined,
        AppTokens.textSecondary,
        AppTokens.surfaceAlt,
      ),
      DownloadButtonState.alreadyDownloaded => (
        l10n.actionDownloadAlreadyHave,
        Icons.check,
        AppTokens.textSecondary,
        AppTokens.surfaceAlt,
      ),
      DownloadButtonState.available =>
        onDownload == null || sending.value
            ? (
                l10n.actionDownload,
                Icons.download_outlined,
                AppTokens.textSecondary,
                AppTokens.surfaceAlt,
              )
            : (
                l10n.actionDownload,
                Icons.download_outlined,
                AppTokens.primary,
                AppTokens.surfaceHigh,
              ),
    };
    final labelStyle = textTheme.labelMedium?.copyWith(color: foreground);
    // At least as wide as the longest of «Scarica» and «In coda», the two
    // words a tap moves between: the button does not change width, and the
    // text beside it does not wrap at a different point.
    final labelWidth = _widestLabel(context, [
      l10n.actionDownload,
      l10n.actionDownloadQueued,
    ], labelStyle);
    final start = onDownload;
    final canTap =
        start != null &&
        serverState == DownloadButtonState.available &&
        !sending.value;

    return TapArea(
      borderRadius: BorderRadius.circular(AppMetrics.radiusChip),
      onTap: canTap ? () => download(start) : null,
      // The colour changes with the same animation as an `AnimatedContainer`,
      // but the background is an `Ink`: a `DecoratedBox` would cover the ink
      // (see [TapArea]).
      child: TweenAnimationBuilder<Color?>(
        tween: ColorTween(end: background),
        duration: AppMetrics.stateChange,
        builder: (context, color, child) => Ink(
          padding: const EdgeInsets.symmetric(
            horizontal: AppMetrics.spaceMd,
            vertical: AppMetrics.spaceSm,
          ),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(AppMetrics.radiusChip),
          ),
          child: child,
        ),
        // Announced by TalkBack when it turns into «In coda»: the change of
        // word is the tap's only outcome, with no SnackBar.
        child: Semantics(
          liveRegion: true,
          child: AnimatedSwitcher(
            duration: AppMetrics.stateChange,
            child: Row(
              // By word: the colour of a disabled «Scarica» is not a change
              // to fade.
              key: ValueKey(label),
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: AppMetrics.iconSm, color: foreground),
                const SizedBox(width: AppMetrics.spaceXs),
                ConstrainedBox(
                  constraints: BoxConstraints(minWidth: labelWidth),
                  child: Text(label, style: labelStyle),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The width of the longest of [labels] written with [style], at the text
/// size chosen on the phone.
double _widestLabel(
  BuildContext context,
  List<String> labels,
  TextStyle? style,
) {
  var widest = 0.0;
  for (final label in labels) {
    final painter = TextPainter(
      text: TextSpan(text: label, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    if (painter.width > widest) widest = painter.width;
    painter.dispose();
  }
  return widest.ceilToDouble();
}
