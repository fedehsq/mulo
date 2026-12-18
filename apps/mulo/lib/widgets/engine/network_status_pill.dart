import 'package:material_ui/material_ui.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../l10n/l10n.dart';
import '../../models/network_status.dart';
import '../../theme/app_metrics.dart';
import '../common/pill.dart';

/// Label and colours of the network status, for the header pill and for the
/// technical details box: the two must say the same thing.
({String label, Color foreground, Color dot, Color background})
networkStatusLook(AppLocalizations l10n, NetworkStatus status) =>
    switch (status) {
      NetworkStatus.waitingForWifi => (
        label: l10n.statusPillWaitingWifi,
        foreground: AppTokens.info,
        dot: AppTokens.info,
        background: AppTokens.infoSoft,
      ),
      NetworkStatus.stopped => (
        label: l10n.statusPillStopped,
        foreground: AppTokens.warning,
        dot: AppTokens.warning,
        background: AppTokens.warningSoft,
      ),
      NetworkStatus.failed => (
        label: l10n.statusPillFailed,
        foreground: AppTokens.danger,
        dot: AppTokens.danger,
        background: AppTokens.dangerSoft,
      ),
      NetworkStatus.starting => (
        label: l10n.statusPillStarting,
        foreground: AppTokens.info,
        dot: AppTokens.info,
        background: AppTokens.infoSoft,
      ),
      NetworkStatus.unavailable => (
        label: l10n.statusPillUnavailable,
        foreground: AppTokens.danger,
        dot: AppTokens.danger,
        background: AppTokens.dangerSoft,
      ),
      NetworkStatus.notReady => (
        label: l10n.statusPillNotReady,
        foreground: AppTokens.warning,
        dot: AppTokens.warning,
        background: AppTokens.warningSoft,
      ),
      NetworkStatus.optimal => (
        label: l10n.statusPillOptimal,
        foreground: AppTokens.success,
        dot: AppTokens.successBright,
        background: AppTokens.successSoft,
      ),
      NetworkStatus.connecting => (
        label: l10n.statusPillConnecting,
        foreground: AppTokens.info,
        dot: AppTokens.info,
        background: AppTokens.infoSoft,
      ),
      NetworkStatus.disconnected => (
        label: l10n.statusPillDisconnected,
        foreground: AppTokens.danger,
        dot: AppTokens.danger,
        background: AppTokens.dangerSoft,
      ),
    };

/// The network status pill: a dot and a word.
///
/// [compact] is the header: smaller text, a single line and a dot that
/// pulses while the engine is alive. In the technical details the pill sits
/// above the title that says the same thing, and does not pulse.
class NetworkStatusPill extends StatelessWidget {
  const NetworkStatusPill({
    required this.status,
    this.compact = false,
    this.tappable = false,
    super.key,
  });

  final NetworkStatus status;
  final bool compact;

  /// See [Pill.tappable].
  final bool tappable;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final look = networkStatusLook(context.l10n, status);
    final style = (compact ? textTheme.labelSmall : textTheme.labelMedium)
        ?.copyWith(color: look.foreground);

    return Pill(
      color: look.background,
      padding: Pill.statusPadding,
      tappable: tappable,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _PulsingDot(color: look.dot, pulse: compact && status.isAlive),
          const SizedBox(width: AppMetrics.spaceXs),
          Flexible(
            child: compact
                ? Text(
                    look.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  )
                : Text(look.label, style: style),
          ),
        ],
      ),
    );
  }
}

/// The pulsing traffic-light dot, like the mockup's `animate-pulse`:
/// opacity from 1 to 0.5 and back, in two seconds.
class _PulsingDot extends HookWidget {
  const _PulsingDot({required this.color, required this.pulse});

  final Color color;
  final bool pulse;

  @override
  Widget build(BuildContext context) {
    final controller = useAnimationController(
      duration: AppMetrics.pulseHalfPeriod,
      lowerBound: 0.5,
    );
    useEffect(() {
      if (pulse) {
        controller.repeat(reverse: true);
      } else {
        controller.value = 1;
      }
      return null;
    }, [pulse]);

    return FadeTransition(
      opacity: controller,
      child: Container(
        width: AppMetrics.statusDotSize,
        height: AppMetrics.statusDotSize,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(AppMetrics.radiusPill),
        ),
      ),
    );
  }
}
