import 'package:material_ui/material_ui.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../../theme/app_metrics.dart';

/// The prominent warning on the confirmation, when pairing would make a new
/// network known: a QR the person does not have in front of them is the
/// attack not to let through (protocol, §6.3).
class UnknownNetworkWarning extends StatelessWidget {
  const UnknownNetworkWarning({required this.text, super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppTokens.warningSoft,
        borderRadius: BorderRadius.circular(AppMetrics.radiusCard),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppMetrics.spaceMd),
        child: Row(
          children: [
            const Icon(
              Icons.warning_amber_outlined,
              size: AppMetrics.iconMd,
              color: AppTokens.warning,
            ),
            const SizedBox(width: AppMetrics.spaceSm),
            Expanded(
              child: Text(
                text,
                style: textTheme.bodyMedium?.copyWith(color: AppTokens.warning),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
