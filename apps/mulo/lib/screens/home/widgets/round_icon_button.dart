import 'package:material_ui/material_ui.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../../theme/app_metrics.dart';
import 'tap_area.dart';

/// A download's round button — pause, resume, cancel — as in the mockup: a
/// filled circle of [AppMetrics.roundButtonSize] inside a tap area of
/// [AppMetrics.minTapTarget].
class RoundIconButton extends StatelessWidget {
  const RoundIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.foreground = AppTokens.textPrimary,
    this.busy = false,
    super.key,
  });

  final IconData icon;
  final String tooltip;

  /// `null`: it cannot be tapped right now.
  final VoidCallback? onPressed;
  final Color foreground;

  /// An action started and not yet finished: the spinner instead of the icon.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy;

    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: tooltip,
        excludeSemantics: true,
        child: TapArea(
          customBorder: const CircleBorder(),
          onTap: enabled ? onPressed : null,
          // `Ink`: a `Container` would cover the ink (see [TapArea]).
          child: Ink(
            width: AppMetrics.roundButtonSize,
            height: AppMetrics.roundButtonSize,
            decoration: const BoxDecoration(
              color: AppTokens.surfaceAlt,
              shape: BoxShape.circle,
            ),
            child: Center(
              child: busy
                  ? const SizedBox(
                      width: AppMetrics.iconMd,
                      height: AppMetrics.iconMd,
                      child: CircularProgressIndicator(
                        strokeWidth: AppMetrics.borderWidthStrong,
                      ),
                    )
                  : Icon(icon, size: AppMetrics.iconMd, color: foreground),
            ),
          ),
        ),
      ),
    );
  }
}
