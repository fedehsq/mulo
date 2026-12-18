import 'package:amule_lan/models.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../l10n/l10n.dart';
import '../../providers/amule_providers.dart';
import '../../router/routes.dart';
import '../../theme/app_metrics.dart';
import '../../widgets/lan/pair_message.dart';
import 'widgets/pairing_qr.dart';

/// The QR with which a phone pairs with this computer
/// (docs/plans/home_streaming_protocol.md, §6).
///
/// The LAN listener exists only while this screen does: the notifier opens
/// it when the screen starts watching it, and closes it when the screen
/// goes.
class PhonePairingScreen extends ConsumerWidget {
  const PhonePairingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final state = ref.watch(phonePairingProvider);
    final pairing = ref.read(phonePairingProvider.notifier);

    final newCode = FilledButton(
      onPressed: pairing.showNewCode,
      child: Text(l10n.phonePairingNewCode),
    );

    final body = switch (state.listener) {
      PairingIdle() => PairMessage(
        text: l10n.phonePairingPreparing,
        busy: true,
        actions: const [],
      ),
      PairingWaiting(:final link) => Column(
        children: [
          Text(
            l10n.phonePairingInstructions,
            style: textTheme.bodyMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppMetrics.spaceLg),
          PairingQr(link: link),
          const SizedBox(height: AppMetrics.spaceMd),
          Text(
            l10n.phonePairingCountdown(_countdown(l10n, state.secondsLeft)),
            style: textTheme.labelLarge,
          ),
          const SizedBox(height: AppMetrics.spaceSm),
          Text(
            l10n.phonePairingPrivacyNote,
            style: textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
        ],
      ),
      PairingClaiming(:final phoneName) => PairMessage(
        text: l10n.phonePairingClaiming(phoneName),
        busy: true,
        actions: const [],
      ),
      PairingSucceeded(:final phone) => PairMessage(
        text: l10n.phonePairingSucceeded(phone.name),
        icon: Icons.check_circle,
        actions: [
          FilledButton(
            // Instead of the QR, not over it: going back leads to the list
            // of phones, not to a code already used.
            onPressed: () =>
                context.pushReplacement(Routes.phoneFilesOf(phone.pin)),
            child: Text(l10n.phonePairingOpenFiles),
          ),
        ],
      ),
      PairingExpired() => PairMessage(
        text: l10n.phonePairingExpired,
        hint: l10n.phonePairingFirewallHint,
        actions: [newCode],
      ),
      PairingFailed(:final failure) => PairMessage(
        text: switch (failure) {
          PairingFailure.noAddress => l10n.phonePairingNoAddress,
          PairingFailure.claimRejected => l10n.phonePairingClaimRejected,
          PairingFailure.wrongCertificate => l10n.phonePairingWrongCertificate,
          PairingFailure.unreachable => l10n.phonePairingUnreachable,
          PairingFailure.badResponse => l10n.phonePairingBadResponse,
          PairingFailure.notSaved => l10n.phonePairingNotSaved,
        },
        color: AppTokens.danger,
        actions: [newCode],
      ),
    };

    return Scaffold(
      appBar: AppBar(title: Text(l10n.phonesPairAction)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppMetrics.spaceLg),
          children: [body],
        ),
      ),
    );
  }

  /// The seconds left, as `m:ss`.
  static String _countdown(AppLocalizations l10n, int seconds) =>
      l10n.previewTime('${seconds ~/ 60}', '${seconds % 60}'.padLeft(2, '0'));
}
