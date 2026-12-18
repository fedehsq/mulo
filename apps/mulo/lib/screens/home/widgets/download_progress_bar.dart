import 'package:material_ui/material_ui.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../../theme/app_metrics.dart';
import '../../../theme/app_theme.dart';

/// How a download's bar fills.
enum DownloadProgressFill {
  /// Finished: solid green.
  done,

  /// Arriving right now: the mockup's gradient.
  receiving,

  /// Stopped, queued or waiting: grey, because it does not move.
  idle,
}

/// A download's progress bar. Mockup: a `surface-container-high` track, a
/// rounded fill and, while the file arrives, the
/// `from-primary-container to-secondary-container` gradient.
///
/// Not a `LinearProgressIndicator`: it cannot draw a gradient.
class DownloadProgressBar extends StatelessWidget {
  const DownloadProgressBar({
    required this.value,
    required this.fill,
    super.key,
  });

  /// Between 0 and 1; outside it is clamped.
  final double value;
  final DownloadProgressFill fill;

  @override
  Widget build(BuildContext context) {
    const radius = BorderRadius.all(Radius.circular(AppMetrics.radiusPill));
    final decoration = switch (fill) {
      DownloadProgressFill.done => const BoxDecoration(
        color: AppTokens.success,
        borderRadius: radius,
      ),
      DownloadProgressFill.receiving => const BoxDecoration(
        gradient: AppTheme.progressGradient,
        borderRadius: radius,
      ),
      DownloadProgressFill.idle => const BoxDecoration(
        color: AppTokens.primarySoftBorder,
        borderRadius: radius,
      ),
    };

    return ClipRRect(
      borderRadius: radius,
      child: SizedBox(
        height: AppMetrics.progressBarHeight,
        child: ColoredBox(
          color: AppTokens.surfaceHigh,
          child: Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: value.clamp(0.0, 1.0),
              heightFactor: 1,
              child: DecoratedBox(decoration: decoration),
            ),
          ),
        ),
      ),
    );
  }
}
