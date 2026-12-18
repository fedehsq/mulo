import 'package:material_ui/material_ui.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../theme/app_metrics.dart';

/// One step of pairing, on the phone as on the computer: a text, possibly
/// with an icon or a spinner above it and a hint below, and the
/// buttons.
class PairMessage extends StatelessWidget {
  const PairMessage({
    required this.text,
    required this.actions,
    this.color,
    this.icon,
    this.hint,
    this.busy = false,
    super.key,
  });

  final String text;
  final List<Widget> actions;
  final Color? color;

  /// Drawn in the success green: it is the only outcome with an icon.
  final IconData? icon;
  final String? hint;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (busy) ...[
          const Center(child: CircularProgressIndicator()),
          const SizedBox(height: AppMetrics.spaceLg),
        ],
        if (icon case final icon?) ...[
          Icon(icon, size: AppMetrics.iconXl, color: AppTokens.success),
          const SizedBox(height: AppMetrics.spaceLg),
        ],
        Text(
          text,
          style: textTheme.bodyMedium?.copyWith(color: color),
          textAlign: TextAlign.center,
        ),
        if (hint case final hint?) ...[
          const SizedBox(height: AppMetrics.spaceMd),
          Text(hint, style: textTheme.bodySmall, textAlign: TextAlign.center),
        ],
        const SizedBox(height: AppMetrics.spaceXl),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: AppMetrics.spaceSm,
          runSpacing: AppMetrics.spaceSm,
          children: actions,
        ),
      ],
    );
  }
}
