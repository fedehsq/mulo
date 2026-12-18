import 'package:amule_player/amule_player.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mulo_shared/models/phone_playback_state.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../l10n/l10n.dart';
import '../../providers/amule_providers.dart';
import '../../router/args/phone_play_args.dart';
import '../../theme/app_metrics.dart';
import '../../widgets/player/preview_player_theme.dart';

// A finished file is all there: the bar can be dragged anywhere.
const List<PreviewRange> _wholeFile = [PreviewRange(start: 0, end: 1)];

/// A file of the phone in the preview's player.
///
/// It takes the phone's pin and the file's id from the path. The notifier
/// opens the loopback proxy and the player when the screen starts watching
/// it, and closes them when the screen goes.
class PhonePlayScreen extends ConsumerWidget {
  const PhonePlayScreen({required this.args, super.key});

  final PhonePlayArgs args;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final provider = phonePlaybackProvider(args.pin, args.fileId);
    final state = ref.watch(provider);

    Widget message(String text, {Color color = AppTokens.onPlayerMuted}) =>
        Center(
          child: Padding(
            padding: const EdgeInsets.all(AppMetrics.spaceXl),
            child: Text(
              text,
              style: textTheme.bodyMedium?.copyWith(color: color),
              textAlign: TextAlign.center,
            ),
          ),
        );

    // On the player's background in every phase, like the preview.
    return Scaffold(
      backgroundColor: AppTokens.playerSurface,
      appBar: AppBar(
        backgroundColor: AppTokens.playerSurface,
        foregroundColor: AppTokens.onPlayer,
        // The name comes from strangers: shown, never interpreted.
        title: Text(
          state.file?.name ?? '',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: SafeArea(
        child: switch (state.phase) {
          PhonePlaybackPhase.opening => Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const CircularProgressIndicator(color: AppTokens.accentBright),
              message(l10n.phonePlayOpening),
            ],
          ),
          PhonePlaybackPhase.notFound => message(
            l10n.phonePlayNotFound,
            color: AppTokens.dangerSoft,
          ),
          PhonePlaybackPhase.revoked => message(
            l10n.phoneFilesRevoked,
            color: AppTokens.dangerSoft,
          ),
          PhonePlaybackPhase.failed => message(
            l10n.phonePlayFailed,
            color: AppTokens.dangerSoft,
          ),
          PhonePlaybackPhase.fileGone => message(
            l10n.phonePlayFileGone,
            color: AppTokens.dangerSoft,
          ),
          // Reopening is a new playback: it reads the file list again, and
          // so the phone serves this computer again.
          PhonePlaybackPhase.stoppedByPhone => Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                message(l10n.phonePlayStoppedByPhone),
                FilledButton(
                  onPressed: () => ref.invalidate(provider),
                  child: Text(l10n.phonePlayResume),
                ),
              ],
            ),
          ),
          PhonePlaybackPhase.playing => PreviewPlayerView(
            gateway: ref.watch(provider.notifier).player,
            available: _wholeFile,
            labels: previewPlayerLabels(l10n),
            style: previewPlayerStyle(context),
          ),
        },
      ),
    );
  }
}
