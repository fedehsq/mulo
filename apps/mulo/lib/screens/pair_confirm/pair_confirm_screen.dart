import 'package:amule_engine/models.dart';
import 'package:amule_lan/models.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../l10n/l10n.dart';
import '../../providers/amule_providers.dart';
import '../../router/routes.dart';
import '../../theme/app_metrics.dart';
import '../../widgets/lan/pair_message.dart';
import 'widgets/unknown_network_warning.dart';

/// The confirmation the QR's link opens: the link does not pair by itself,
/// because any page or app can fire it
/// (docs/plans/home_streaming_protocol.md, §6.3).
///
/// It takes no parameters: the offer, with its secret, is held by
/// `PairingOfferService`, and the screen reads it from there.
class PairConfirmScreen extends HookConsumerWidget {
  const PairConfirmScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final offerState = ref.watch(pairingOfferProvider);
    final offers = ref.read(pairingOfferProvider.notifier);
    final offer = offerState.offer;
    final status = offerState.status;

    // Leaving the screen, in any way (the back button included), cancels the
    // offer and the pairing in progress.
    useEffect(() => offers.dismiss, const []);

    // The pairing this screen asked for, and how it ended: tied to the
    // offer, because a new QR arrives on the same screen and must not inherit
    // the old one's outcome.
    final pairing = useState<PairingOffer?>(null);
    final result = useState<({PairingOffer offer, PairingOutcome outcome})?>(
      null,
    );

    void close() {
      offers.dismiss();
      context.go(Routes.home);
    }

    Future<void> pair(PairingOffer offer, String host) async {
      pairing.value = offer;
      final outcome = await offers.pair(offer, host);
      if (!context.mounted) return;
      pairing.value = null;
      result.value = (offer: offer, outcome: outcome);
    }

    final done = result.value;
    // A successful pairing stays on screen even when the offer's clock
    // expires afterwards: it is the outcome the person must read, with the
    // request to check the computer. Any other outcome, once the offer has
    // expired, gives way to the expiry.
    final showsOutcome =
        done != null &&
        offer != null &&
        identical(done.offer, offer) &&
        (done.outcome == PairingOutcome.paired ||
            status == PairingOfferStatus.active);
    final busy =
        offer != null &&
        identical(pairing.value, offer) &&
        status == PairingOfferStatus.active;

    final Widget body;
    if (showsOutcome) {
      body = _outcomeView(context, done.outcome, offer.name, close);
    } else if (busy) {
      body = PairMessage(
        text: l10n.pairInProgress,
        busy: true,
        actions: [
          OutlinedButton(onPressed: close, child: Text(l10n.actionCancel)),
        ],
      );
    } else {
      body = switch (status) {
        PairingOfferStatus.none => _closing(l10n.pairNoOffer, l10n, close),
        PairingOfferStatus.invalid => _closing(
          l10n.pairInvalid,
          l10n,
          close,
          color: AppTokens.danger,
        ),
        PairingOfferStatus.expired => _closing(l10n.pairExpired, l10n, close),
        PairingOfferStatus.active => _ActiveOffer(
          offer: offer!,
          onPair: pair,
          onClose: close,
        ),
      };
    }

    return Scaffold(
      appBar: AppBar(title: Text(l10n.pairTitle)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppMetrics.spaceLg),
          children: [body],
        ),
      ),
    );
  }

  static Widget _closing(
    String text,
    AppLocalizations l10n,
    VoidCallback onClose, {
    Color? color,
    IconData? icon,
  }) => PairMessage(
    text: text,
    color: color,
    icon: icon,
    actions: [FilledButton(onPressed: onClose, child: Text(l10n.actionClose))],
  );

  static Widget _outcomeView(
    BuildContext context,
    PairingOutcome outcome,
    String name,
    VoidCallback onClose,
  ) {
    final l10n = context.l10n;
    final text = switch (outcome) {
      PairingOutcome.paired => l10n.pairPaired(name),
      PairingOutcome.unavailable => l10n.pairUnavailable,
      PairingOutcome.sharingOff => l10n.pairSharingOff,
      PairingOutcome.serviceStopped => l10n.pairServiceStopped,
      PairingOutcome.bindFailed => l10n.pairBindFailed,
      PairingOutcome.noWifi => l10n.pairNoWifi,
      PairingOutcome.noIpv4 => l10n.pairNoIpv4,
      PairingOutcome.notSameNetwork => l10n.pairNotSameNetwork,
      PairingOutcome.announceFailed => l10n.pairAnnounceFailed,
      PairingOutcome.expired => l10n.pairExpired,
      PairingOutcome.cancelled => l10n.pairCancelled,
    };
    final paired = outcome == PairingOutcome.paired;
    return _closing(
      text,
      l10n,
      onClose,
      color: paired ? null : AppTokens.danger,
      icon: paired ? Icons.check_circle : null,
    );
  }
}

/// The valid offer, within its 120 s: what can be done with the current
/// sharing.
class _ActiveOffer extends ConsumerWidget {
  const _ActiveOffer({
    required this.offer,
    required this.onPair,
    required this.onClose,
  });

  final PairingOffer offer;
  final Future<void> Function(PairingOffer offer, String host) onPair;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final decision = ref.watch(pairingOfferDecisionProvider);

    final cancel = OutlinedButton(
      onPressed: onClose,
      child: Text(l10n.actionCancel),
    );
    Widget blocked(String text) =>
        PairMessage(text: text, color: AppTokens.danger, actions: [cancel]);

    return switch (decision.outcome) {
      PairingOfferOutcome.ready => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The name the computer gave itself: not translated.
          Text(offer.name, style: textTheme.titleMedium),
          const SizedBox(height: AppMetrics.spaceXs),
          Text(l10n.pairAddress(decision.host!), style: textTheme.bodySmall),
          const SizedBox(height: AppMetrics.spaceMd),
          Text(l10n.pairReadyQuestion, style: textTheme.bodyMedium),
          // Prominent: on a new network pairing makes it known, and a QR the
          // person does not have in front of them is the attack not to let
          // through.
          if (decision.unknownNetworkWarning) ...[
            const SizedBox(height: AppMetrics.spaceLg),
            UnknownNetworkWarning(text: l10n.pairUnknownNetworkWarning),
          ],
          const SizedBox(height: AppMetrics.spaceXl),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: AppMetrics.spaceSm,
            runSpacing: AppMetrics.spaceSm,
            children: [
              cancel,
              FilledButton(
                onPressed: () => onPair(offer, decision.host!),
                child: Text(l10n.pairAction),
              ),
            ],
          ),
        ],
      ),
      // It is turned on from here, and the decision is taken again by itself
      // when the gateway says it is on.
      PairingOfferOutcome.sharingOff => PairMessage(
        text: l10n.pairSharingOff,
        actions: [
          cancel,
          FilledButton(
            onPressed: () =>
                ref.read(lanSharingProvider.notifier).setEnabled(true),
            child: Text(l10n.pairTurnOnSharing),
          ),
        ],
      ),
      PairingOfferOutcome.unavailable => blocked(l10n.pairUnavailable),
      PairingOfferOutcome.serviceStopped => PairMessage(
        text: l10n.pairServiceStopped,
        actions: [cancel],
      ),
      PairingOfferOutcome.bindFailed => blocked(l10n.pairBindFailed),
      PairingOfferOutcome.noWifi => blocked(l10n.pairNoWifi),
      PairingOfferOutcome.notSameNetwork => blocked(l10n.pairNotSameNetwork),
      // With an offer in hand it does not happen: the refusal arrives as the
      // offer's state, not as a decision.
      PairingOfferOutcome.invalid => blocked(l10n.pairInvalid),
    };
  }
}
