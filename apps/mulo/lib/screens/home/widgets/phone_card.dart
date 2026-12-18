import 'package:amule_lan/models.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../../l10n/l10n.dart';
import '../../../theme/app_metrics.dart';
import '../../../theme/app_theme.dart';
import 'tap_area.dart';

/// A paired phone: the name it gave itself and when; a tap opens its
/// files.
class PhoneCard extends StatelessWidget {
  const PhoneCard({required this.phone, required this.onTap, super.key});

  final PairedPhone phone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    return TapArea(
      borderRadius: BorderRadius.circular(AppMetrics.radiusCard),
      onTap: onTap,
      child: Container(
        decoration: AppTheme.cardSurface,
        padding: const EdgeInsets.all(AppMetrics.spaceMd),
        child: Row(
          children: [
            const Icon(
              Icons.smartphone_outlined,
              size: AppMetrics.iconLg,
              color: AppTokens.primaryDeep,
            ),
            const SizedBox(width: AppMetrics.spaceMd),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // The name the phone gave itself: not translated.
                  Text(phone.name, style: textTheme.bodyMedium),
                  Text(
                    l10n.lanClientPairedOn(
                      DateTime.fromMillisecondsSinceEpoch(phone.pairedAtMs),
                    ),
                    style: textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.chevron_right,
              size: AppMetrics.iconMd,
              color: AppTokens.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}
