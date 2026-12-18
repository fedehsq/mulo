import 'package:amule_engine/models.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../../l10n/l10n.dart';
import '../../../providers/amule_providers.dart';
import '../../../theme/app_metrics.dart';
import '../../../widgets/engine/engine_labels.dart';

/// Says why the engine is not there and, when it makes sense, offers to
/// restart it. Not an error surface: waiting for Wi-Fi, nothing is wrong.
class EngineHoldBanner extends ConsumerWidget {
  const EngineHoldBanner({this.onOpenSettings, super.key});

  /// Leads to the «solo Wi-Fi» switch, when it is the only thing that can
  /// change the situation.
  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final lifecycle = ref.watch(engineLifecycleProvider);
    final texts = engineHoldTexts(l10n, lifecycle);
    if (texts == null) return const SizedBox.shrink();
    final (title, body) = texts;
    final failed = lifecycle.phase == EngineRunPhase.failed;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppMetrics.spaceLg),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: failed ? AppTokens.dangerSoft : AppTokens.infoSoft,
          borderRadius: BorderRadius.circular(AppMetrics.radiusCard),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppMetrics.spaceLg),
          child: Column(
            // Stretch: the button is the only thing to do, and must be big.
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                style: textTheme.titleSmall?.copyWith(
                  color: failed ? AppTokens.danger : AppTokens.info,
                ),
              ),
              const SizedBox(height: AppMetrics.spaceXs),
              Text(body, style: textTheme.bodyMedium),
              if (lifecycle.phase != EngineRunPhase.waitingForWifi) ...[
                // Where nobody controls the engine (the desktop), or only a
                // new launch restarts it (a failure on iOS), «Riavvia» would
                // do nothing: the advice to reopen the app is in the text.
                if (lifecycle.canRestart) ...[
                  const SizedBox(height: AppMetrics.spaceMd),
                  FilledButton(
                    onPressed: () =>
                        ref.read(engineLifecycleProvider.notifier).restart(),
                    child: Text(l10n.actionRestartEngine),
                  ),
                ],
              ] else if (lifecycle.onMeteredWifi && onOpenSettings != null) ...[
                const SizedBox(height: AppMetrics.spaceMd),
                OutlinedButton(
                  onPressed: onOpenSettings,
                  child: Text(l10n.actionOpenWifiSwitch),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
