import 'package:material_ui/material_ui.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../../theme/app_metrics.dart';

/// Over the video: the player is held at a point of the file that has not
/// arrived yet. Said in words, instead of just a spinning circle.
///
/// The warning's light background and not the solid yellow: over a video,
/// yellow on yellow cannot be read, and the soft background sits over any
/// frame.
class PreviewHeldChip extends StatelessWidget {
  const PreviewHeldChip({required this.text, super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: AppTokens.warningSoft,
        borderRadius: BorderRadius.all(Radius.circular(AppMetrics.radiusChip)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppMetrics.spaceMd,
          vertical: AppMetrics.spaceSm,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.hourglass_top_outlined,
              size: AppMetrics.iconSm,
              color: AppTokens.warning,
            ),
            const SizedBox(width: AppMetrics.spaceSm),
            Flexible(
              child: Text(
                text,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: AppTokens.textPrimary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
