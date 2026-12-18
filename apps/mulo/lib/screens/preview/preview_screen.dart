import 'package:amule_engine/models.dart';
import 'package:amule_player/amule_player.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../l10n/l10n.dart';
import '../../models/preview_view.dart';
import '../../providers/amule_providers.dart';
import '../../theme/app_metrics.dart';
import '../../widgets/player/preview_player_theme.dart';
import 'widgets/preview_held_chip.dart';

/// The preview of a download while it arrives: to tell whether the file is
/// the right one, by watching the part already there.
///
/// It takes only the hash from the path. The notifier opens the session when
/// the screen starts watching it, and closes it when the screen goes.
class PreviewScreen extends ConsumerWidget {
  const PreviewScreen({required this.hash, super.key});

  final String hash;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final state = ref.watch(previewProvider(hash));
    final player = ref.watch(previewProvider(hash).notifier).player;
    // The name from the list already there: the session tells bytes, not
    // the name.
    final name = ref.watch(
      downloadsControllerProvider.select(
        (downloads) => downloads.valueOrNull
            ?.where((item) => item.hash == hash)
            .firstOrNull
            ?.name,
      ),
    );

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

    // The whole screen on the player's background, in every phase: the video
    // takes the space there is, with dark bands around it, and nothing stays
    // white below. The same on a phone in portrait and on a wide window: the
    // space decides, not the platform.
    return Scaffold(
      backgroundColor: AppTokens.playerSurface,
      appBar: AppBar(
        backgroundColor: AppTokens.playerSurface,
        foregroundColor: AppTokens.onPlayer,
        title: Text(
          name ?? l10n.previewTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: SafeArea(
        child: switch (state.phase) {
          PreviewPhase.opening => Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const CircularProgressIndicator(color: AppTokens.accentBright),
              message(l10n.previewOpening),
            ],
          ),
          PreviewPhase.waiting => message(l10n.previewWaitingParts),
          // It does not restart by itself on returning to the app: audio that
          // starts again without anyone asking is worse than one more tap.
          PreviewPhase.suspended => Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              message(l10n.previewSuspended),
              FilledButton.icon(
                onPressed: ref.read(previewProvider(hash).notifier).resume,
                // The app's navy button would vanish on the dark background.
                style: FilledButton.styleFrom(
                  backgroundColor: AppTokens.onPlayer,
                  foregroundColor: AppTokens.primary,
                ),
                icon: const Icon(
                  Icons.play_arrow_outlined,
                  size: AppMetrics.iconMd,
                ),
                label: Text(l10n.previewResume),
              ),
            ],
          ),
          PreviewPhase.failed => message(switch (state.failure) {
            PreviewFailure.unsupportedFormat => l10n.previewFailedUnsupported,
            PreviewFailure.notFound => l10n.previewFailedNotFound,
            PreviewFailure.unavailable || null => l10n.previewFailedUnavailable,
          }, color: AppTokens.dangerSoft),
          PreviewPhase.ready => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    PreviewPlayerView(
                      gateway: player,
                      available: previewRangesOf(state),
                      labels: previewPlayerLabels(l10n),
                      style: previewPlayerStyle(context),
                      durationHint: state.duration,
                    ),
                    // At the top of the video, only while the player is
                    // really held on a missing stretch: see
                    // [showsMissingPartHint].
                    ValueListenableBuilder<PreviewPlayback>(
                      valueListenable: player.playback,
                      builder: (context, playback, _) =>
                          showsMissingPartHint(state, playback)
                          ? Align(
                              alignment: Alignment.topCenter,
                              child: Padding(
                                padding: const EdgeInsets.all(
                                  AppMetrics.spaceMd,
                                ),
                                child: PreviewHeldChip(text: l10n.previewHeld),
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
              ),
              // A caption under the controls, not a paragraph on white.
              // The height cap and the scrolling are for large text on a
              // short phone: the video must not vanish because of the note.
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height / 4,
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(
                    AppMetrics.spaceLg,
                    0,
                    AppMetrics.spaceLg,
                    AppMetrics.spaceMd,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.info_outline,
                        size: AppMetrics.iconSm,
                        color: AppTokens.onPlayerMuted,
                      ),
                      const SizedBox(width: AppMetrics.spaceSm),
                      Expanded(
                        child: Text(
                          l10n.previewNote,
                          style: textTheme.bodySmall?.copyWith(
                            color: AppTokens.onPlayerMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        },
      ),
    );
  }
}
