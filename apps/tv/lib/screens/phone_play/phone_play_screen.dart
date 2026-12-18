import 'package:amule_player/amule_player.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mulo_shared/models/phone_playback_state.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../l10n/l10n.dart';
import '../../providers/tv_providers.dart';
import '../../router/args/phone_play_args.dart';
import '../../theme/tv_metrics.dart';
import 'widgets/player_theme.dart';

// A finished file is all there: the bar jumps anywhere.
const List<PreviewRange> _wholeFile = [PreviewRange(start: 0, end: 1)];

/// A phone's file in the player, full screen.
///
/// It takes the phone's pin and the file's id from the path. The notifier
/// opens the loopback proxy and the player when the screen starts watching
/// it, and closes them when it goes away — with the "back" key.
class PhonePlayScreen extends ConsumerWidget {
  const PhonePlayScreen({required this.args, super.key});

  final PhonePlayArgs args;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final provider = phonePlaybackProvider(args.pin, args.fileId);
    final tv = ref.watch(provider);
    final state = tv.playback;

    Widget message(String text, {bool danger = true}) => Center(
      child: Padding(
        padding: const EdgeInsets.all(TvMetrics.spaceXl),
        child: Text(
          text,
          style: textTheme.bodyLarge?.copyWith(
            color: danger ? AppTokens.dangerSoft : AppTokens.onPlayerMuted,
          ),
          textAlign: TextAlign.center,
        ),
      ),
    );

    // A closed playback that reopens from the start, with «Riprendi».
    Widget resumable(String text) => Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          message(text, danger: false),
          // Focused: OK is enough to restart.
          FilledButton(
            autofocus: true,
            onPressed: ref.read(provider.notifier).reopen,
            child: Text(l10n.phonePlayResume),
          ),
        ],
      ),
    );

    return Scaffold(
      backgroundColor: AppTokens.playerLetterbox,
      body: tv.suspended
          ? resumable(l10n.phonePlaySuspended)
          : switch (state.phase) {
              PhonePlaybackPhase.opening => Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const CircularProgressIndicator(
                    color: AppTokens.accentBright,
                  ),
                  message(l10n.phonePlayOpening, danger: false),
                ],
              ),
              PhonePlaybackPhase.notFound => message(l10n.phonePlayNotFound),
              PhonePlaybackPhase.revoked => message(l10n.phoneFilesRevoked),
              PhonePlaybackPhase.failed => message(l10n.phonePlayFailed),
              PhonePlaybackPhase.fileGone => message(l10n.phonePlayFileGone),
              // Reopening reads the file list again, and so the phone serves the
              // TV again.
              PhonePlaybackPhase.stoppedByPhone => resumable(
                l10n.phonePlayStoppedByPhone,
              ),
              PhonePlaybackPhase.playing => _RemoteControls(
                player: ref.watch(provider.notifier).player,
                child: PreviewPlayerView(
                  gateway: ref.watch(provider.notifier).player,
                  available: _wholeFile,
                  labels: playerLabels(l10n),
                  style: playerStyle(context),
                ),
              ),
            },
    );
  }
}

/// The remote right after the player opens: the focus is on the whole player,
/// and OK or the play/pause key pause and resume; an arrow moves the focus to
/// the controls, where the bar jumps by ten seconds.
///
/// It is needed because at opening no control of the player has the focus,
/// and the player's shortcuts apply only from inside it.
class _RemoteControls extends StatelessWidget {
  const _RemoteControls({required this.player, required this.child});

  final PreviewPlayerGateway player;
  final Widget child;

  @override
  Widget build(BuildContext context) => Shortcuts(
    shortcuts: const {
      SingleActivator(LogicalKeyboardKey.mediaPlayPause): ActivateIntent(),
    },
    child: Actions(
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) => player.playOrPause(),
        ),
      },
      child: FocusScope(autofocus: true, child: child),
    ),
  );
}
