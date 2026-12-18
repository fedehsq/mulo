import 'package:amule_api/models.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../../l10n/l10n.dart';
import '../../../widgets/common/pill.dart';

/// The connection quality, on the technical details screen.
///
/// Here, and not in the header pill, a limited connection gets its own
/// name: yellow says «it works, but could be better».
class QualityBadge extends StatelessWidget {
  const QualityBadge({required this.quality, super.key});

  final ConnectionQuality quality;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;

    final (label, foreground, background) = switch (quality) {
      ConnectionQuality.optimal => (
        l10n.connectionOptimal,
        AppTokens.success,
        AppTokens.successSoft,
      ),
      ConnectionQuality.limited => (
        l10n.connectionLimited,
        AppTokens.warning,
        AppTokens.warningSoft,
      ),
      ConnectionQuality.connecting => (
        l10n.connectionConnecting,
        AppTokens.info,
        AppTokens.infoSoft,
      ),
      ConnectionQuality.disconnected => (
        l10n.connectionDisconnected,
        AppTokens.danger,
        AppTokens.dangerSoft,
      ),
    };

    return Pill(
      color: background,
      child: Text(
        label,
        style: textTheme.labelMedium?.copyWith(color: foreground),
      ),
    );
  }
}
