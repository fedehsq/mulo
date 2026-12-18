import 'package:amule_lan/models.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../providers/tv_providers.dart';
import '../../router/routes.dart';
import '../../theme/tv_metrics.dart';
import '../../widgets/common/tv_frame.dart';
import '../../widgets/common/tv_message.dart';
import 'widgets/pairing_qr.dart';

/// The QR a phone pairs with this TV through
/// (docs/plans/home_streaming_protocol.md, §6): large, because it is framed
/// from the sofa, with the instructions beside it.
///
/// The LAN listener exists only while this screen is there: the notifier
/// opens it when the screen starts watching it, and closes it when the screen
/// goes away.
class PairingScreen extends ConsumerWidget {
  const PairingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final state = ref.watch(phonePairingProvider);
    final pairing = ref.read(phonePairingProvider.notifier);

    final newCode = (l10n.pairingNewCode, () => pairing.showNewCode());

    final body = switch (state.listener) {
      PairingIdle() => TvMessage(text: l10n.pairingPreparing, busy: true),
      PairingWaiting(:final link) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PairingQr(link: link),
          const SizedBox(width: TvMetrics.spaceXl),
          // Scrolls if it does not fit: an enlarged system font lengthens the
          // instructions, and the focused button must stay reachable.
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l10n.pairingInstructions, style: textTheme.bodyLarge),
                  const SizedBox(height: TvMetrics.spaceLg),
                  Text(
                    l10n.pairingCountdown(_countdown(l10n, state.secondsLeft)),
                    style: textTheme.titleMedium,
                  ),
                  const SizedBox(height: TvMetrics.spaceSm),
                  Text(l10n.pairingPrivacyNote, style: textTheme.bodySmall),
                  const SizedBox(height: TvMetrics.spaceXl),
                  // The only control, focused: OK or "back" close it.
                  OutlinedButton(
                    autofocus: true,
                    onPressed: () => context.pop(),
                    child: Text(l10n.actionCancel),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      PairingClaiming(:final phoneName) => TvMessage(
        text: l10n.pairingClaiming(phoneName),
        busy: true,
      ),
      PairingSucceeded(:final phone) => TvMessage(
        text: l10n.pairingSucceeded(phone.name),
        icon: Icons.check_circle,
        actions: [
          // In place of the QR, not on top of it: going back reaches the
          // phones list, not a code already used.
          (
            l10n.pairingOpenFiles,
            () => context.pushReplacement(Routes.phoneFilesOf(phone.pin)),
          ),
        ],
      ),
      PairingExpired() => TvMessage(
        text: l10n.pairingExpired,
        actions: [newCode],
      ),
      PairingFailed(:final failure) => TvMessage(
        text: switch (failure) {
          PairingFailure.noAddress => l10n.pairingNoAddress,
          PairingFailure.claimRejected => l10n.pairingClaimRejected,
          PairingFailure.wrongCertificate => l10n.pairingWrongCertificate,
          PairingFailure.unreachable => l10n.pairingUnreachable,
          PairingFailure.badResponse => l10n.pairingBadResponse,
          PairingFailure.notSaved => l10n.pairingNotSaved,
        },
        danger: true,
        actions: [newCode],
      ),
    };

    return TvFrame(title: l10n.phonesPairAction, child: body);
  }

  /// The seconds left, as `m:ss`.
  static String _countdown(AppLocalizations l10n, int seconds) =>
      l10n.playerTime('${seconds ~/ 60}', '${seconds % 60}'.padLeft(2, '0'));
}
