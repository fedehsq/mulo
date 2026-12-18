import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../../l10n/l10n.dart';
import '../../../providers/amule_providers.dart';
import '../../../theme/app_metrics.dart';

/// On the phone, above the tabs: a paired device is playing a shared file.
/// One row per device and file, each with «Interrompi», which closes that
/// device's streams; it stays paired and can reopen. With nobody playing it
/// takes no space.
class LanPlaybackBanner extends ConsumerWidget {
  const LanPlaybackBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playbacks = ref.watch(lanPlaybacksProvider);
    if (playbacks.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppMetrics.spaceLg,
        AppMetrics.spaceSm,
        AppMetrics.spaceLg,
        0,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppTokens.infoSoft,
          borderRadius: BorderRadius.circular(AppMetrics.radiusCard),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppMetrics.spaceMd,
            vertical: AppMetrics.spaceXs,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final playback in playbacks)
                Row(
                  children: [
                    const Icon(
                      Icons.play_circle_outline,
                      size: AppMetrics.iconMd,
                      color: AppTokens.info,
                    ),
                    const SizedBox(width: AppMetrics.spaceSm),
                    Expanded(
                      // Two lines at most: a file name can be very long,
                      // and the box sits above every tab.
                      child: Text(
                        l10n.lanPlaybackPlaying(
                          playback.clientName,
                          playback.fileName,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodyMedium,
                      ),
                    ),
                    const SizedBox(width: AppMetrics.spaceSm),
                    TextButton(
                      onPressed: () => ref
                          .read(lanPlaybacksProvider.notifier)
                          .stop(playback.clientId),
                      child: Text(l10n.lanPlaybackStop),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
