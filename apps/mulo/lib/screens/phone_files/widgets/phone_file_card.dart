import 'package:amule_lan/models.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../../l10n/l10n.dart';
import '../../../theme/app_metrics.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/engine/engine_labels.dart';

/// A file on the phone: its type, name and size; a tap opens it in the
/// player.
class PhoneFileCard extends StatelessWidget {
  const PhoneFileCard({required this.file, required this.onTap, super.key});

  final PhoneFile file;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final (icon, kind) = switch (file.kind) {
      PhoneFileKind.video => (Icons.movie_outlined, l10n.phoneFileKindVideo),
      PhoneFileKind.audio => (
        Icons.music_note_outlined,
        l10n.phoneFileKindAudio,
      ),
    };
    return Material(
      color: AppTokens.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppMetrics.radiusCard),
        onTap: onTap,
        child: Ink(
          decoration: AppTheme.cardSurface,
          padding: const EdgeInsets.all(AppMetrics.spaceMd),
          child: Row(
            children: [
              Icon(icon, size: AppMetrics.iconLg, color: AppTokens.primaryDeep),
              const SizedBox(width: AppMetrics.spaceMd),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // It comes from strangers: shown, never interpreted.
                    Text(
                      file.name,
                      style: textTheme.bodyMedium,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      l10n.phoneFileDetails(
                        kind,
                        sizeLabel(l10n, file.sizeBytes),
                      ),
                      style: textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.play_arrow_outlined,
                size: AppMetrics.iconMd,
                color: AppTokens.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
