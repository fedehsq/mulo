import 'package:amule_api/models.dart';
import 'package:amule_engine/models.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../l10n/l10n.dart';
import '../../models/network_status.dart';
import '../../providers/amule_providers.dart';
import '../../router/args/technical_details_result.dart';
import '../../theme/app_metrics.dart';
import '../../theme/app_theme.dart';
import '../../widgets/engine/engine_labels.dart';
import '../../widgets/engine/network_status_pill.dart';
import 'widgets/kad_section.dart';
import 'widgets/quality_badge.dart';
import 'widgets/server_list_section.dart';

/// Technical details: the network status in plain words, reconnecting when
/// needed and, for whoever wants to understand, eD2k and Kad in full, with
/// the server list.
///
/// It is reached from the header pill and from the last item in Settings.
/// With the engine on, restarting is not here but in Settings; with the
/// engine stopped, the status card offers what its text promises.
class TechnicalDetailsScreen extends ConsumerWidget {
  const TechnicalDetailsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final isHeld = ref.watch(
      engineLifecycleProvider.select((lifecycle) => lifecycle.isHeld),
    );
    // With `select`, only what decides which cards there are: the whole
    // state changes at every speed read, and speeds do not appear here.
    final reported = ref.watch(
      engineStatusProvider.select(reportedNetworkStatusOf),
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.advancedOptionsTitle),
        actions: [
          IconButton(
            tooltip: l10n.actionRefresh,
            icon: const Icon(Icons.refresh, size: AppMetrics.iconMd),
            // The server list too: a «Aggiorna» that refreshes half the
            // screen would lie.
            onPressed: () {
              ref.read(engineStatusProvider.notifier).refreshDetails();
              ref.read(serverListControllerProvider.notifier).refresh();
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppMetrics.spaceLg),
        children: [
          const _NetworkStatusCard(),
          const SizedBox(height: AppMetrics.spaceLg),

          // Only if there is something to do: with the networks up, or the
          // daemon down, a «Riprova» button would promise help it cannot give.
          if (reported == NetworkStatus.disconnected) ...[
            const _ReconnectCard(),
            const SizedBox(height: AppMetrics.spaceLg),
          ],

          // With the engine stopped on purpose the status card already says
          // why: this one would say «wait a moment» forever, and nobody can
          // read or touch servers and nodes.
          if (!isHeld) ...[
            const ServerListSection(),
            const SizedBox(height: AppMetrics.spaceLg),
            const KadSection(),
            const SizedBox(height: AppMetrics.spaceLg),
            const _EngineDetailsCard(),
          ],
        ],
      ),
    );
  }
}

/// The network status in plain words: the same pill as the header, with a
/// title and a sentence.
class _NetworkStatusCard extends ConsumerWidget {
  const _NetworkStatusCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final lifecycle = ref.watch(engineLifecycleProvider);
    // Not `value ?? ...`: with the engine dead the screen must say this, not
    // stay on the last good state.
    final reported = ref.watch(
      engineStatusProvider.select(reportedNetworkStatusOf),
    );

    final (title, body) =
        engineHoldTexts(l10n, lifecycle) ??
        switch (reported) {
          NetworkStatus.starting => (
            l10n.networkStartingTitle,
            l10n.networkStartingBody,
          ),
          NetworkStatus.unavailable => (
            l10n.networkUnavailableTitle,
            l10n.networkUnavailableBody,
          ),
          // It is not an Internet problem: the guide for networks down would
          // lie here.
          NetworkStatus.notReady => (
            l10n.networkNotReadyTitle,
            l10n.networkNotReadyBody,
          ),
          NetworkStatus.optimal => (
            l10n.networkOptimalTitle,
            l10n.networkOptimalBody,
          ),
          NetworkStatus.connecting => (
            l10n.networkConnectingTitle,
            l10n.networkConnectingBody,
          ),
          NetworkStatus.disconnected => (
            l10n.networkDisconnectedTitle,
            l10n.networkDisconnectedBody,
          ),
          // `engineHoldTexts` already told the engine's phases; `/status`
          // alone never produces them.
          NetworkStatus.waitingForWifi ||
          NetworkStatus.stopped ||
          NetworkStatus.failed => (
            l10n.networkUnavailableTitle,
            l10n.networkUnavailableBody,
          ),
        };

    return Container(
      decoration: AppTheme.cardSurface,
      padding: const EdgeInsets.all(AppMetrics.spaceLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: NetworkStatusPill(
              status: heldNetworkStatusOf(lifecycle) ?? reported,
            ),
          ),
          const SizedBox(height: AppMetrics.spaceMd),
          Text(
            title,
            style: textTheme.headlineMedium?.copyWith(
              color: AppTokens.primaryDeep,
            ),
          ),
          const SizedBox(height: AppMetrics.spaceSm),
          Text(
            body,
            style: textTheme.bodyMedium?.copyWith(
              color: AppTokens.textSecondary,
            ),
          ),
          // The same actions as the box in Cerca and Download: the texts
          // above name them («tocca Riavvia», «spegni Scarica solo con
          // Wi-Fi»), and without the button they would be instructions with
          // nothing to hold on to. On the desktop the button would do nothing,
          // and the texts do not name it.
          if (lifecycle.canRestart &&
              (lifecycle.phase == EngineRunPhase.stopped ||
                  lifecycle.phase == EngineRunPhase.failed)) ...[
            const SizedBox(height: AppMetrics.spaceMd),
            FilledButton(
              onPressed: () =>
                  ref.read(engineLifecycleProvider.notifier).restart(),
              child: Text(l10n.actionRestartEngine),
            ),
          ],
          // The switch is in a home tab: go back there, and whoever opened
          // the details changes tab.
          if (lifecycle.phase == EngineRunPhase.waitingForWifi &&
              lifecycle.onMeteredWifi) ...[
            const SizedBox(height: AppMetrics.spaceMd),
            OutlinedButton(
              onPressed: () => Navigator.of(
                context,
              ).pop(TechnicalDetailsResult.openWifiSwitch),
              child: Text(l10n.actionOpenWifiSwitch),
            ),
          ],
        ],
      ),
    );
  }
}

/// «Verifica e aggiorna»: asks the engine to reconnect to the networks.
class _ReconnectCard extends HookConsumerWidget {
  const _ReconnectCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final isReconnecting = useState(false);

    // An action that ends here: a local flag is enough, and it reads in order.
    Future<void> reconnect() async {
      isReconnecting.value = true;
      // `finally`: an error that is not an AmuleException still propagates,
      // but must not leave the button disabled forever.
      try {
        String message;
        try {
          final outcome = await ref
              .read(engineStatusProvider.notifier)
              .reconnect();
          message = switch (outcome) {
            ReconnectOutcome.requested => l10n.reconnectRequested,
            ReconnectOutcome.alreadyConnected => l10n.reconnectNotNeeded,
            ReconnectOutcome.alreadyConnecting =>
              l10n.reconnectAlreadyConnecting,
          };
        } on AmuleException {
          message = l10n.reconnectFailed;
        }
        if (!context.mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      } finally {
        if (context.mounted) isReconnecting.value = false;
      }
    }

    return Container(
      decoration: AppTheme.cardSurface,
      padding: const EdgeInsets.all(AppMetrics.spaceLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: AppMetrics.iconBoxSize,
                height: AppMetrics.iconBoxSize,
                decoration: BoxDecoration(
                  color: AppTokens.primarySoft,
                  borderRadius: BorderRadius.circular(AppMetrics.radiusPill),
                ),
                child: const Icon(
                  Icons.sync,
                  size: AppMetrics.iconMd,
                  color: AppTokens.primary,
                ),
              ),
              const SizedBox(width: AppMetrics.spaceMd),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.verifyAndUpdateTitle,
                      style: textTheme.titleSmall,
                    ),
                    const SizedBox(height: AppMetrics.spaceXxs),
                    Text(
                      l10n.verifyAndUpdateSubtitle,
                      style: textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppMetrics.spaceMd),
          FilledButton.icon(
            onPressed: isReconnecting.value ? null : reconnect,
            icon: isReconnecting.value
                ? const SizedBox(
                    width: AppMetrics.iconMd,
                    height: AppMetrics.iconMd,
                    child: CircularProgressIndicator(
                      strokeWidth: AppMetrics.borderWidthStrong,
                    ),
                  )
                : const Icon(Icons.sync, size: AppMetrics.iconMd),
            label: Text(l10n.actionReconnectNetwork),
          ),
        ],
      ),
    );
  }
}

/// eD2k and Kad in full, with the quality and the anti-fake filter.
class _EngineDetailsCard extends ConsumerWidget {
  const _EngineDetailsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    // With `select`, like the screen: the whole state changes at every speed
    // read, which this card does not write.
    final network = ref.watch(engineStatusProvider.select(_networkFactsOf));
    final filteredFakeCount = switch (ref.watch(searchControllerProvider)) {
      SearchShowing(:final session) => session.filteredFakeCount,
      SearchIdle() || SearchStarting() || SearchFailed() => 0,
    };

    return Container(
      decoration: AppTheme.cardSurface,
      padding: const EdgeInsets.all(AppMetrics.spaceLg),
      child: switch (network) {
        SyncedFailure(:final error) => Text(
          engineErrorMessage(l10n, error),
          style: textTheme.bodyMedium,
        ),
        final _NetworkFacts facts => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            QualityBadge(quality: facts.quality),
            const SizedBox(height: AppMetrics.spaceSm),
            Text(_ed2kSummary(l10n, facts), style: textTheme.bodyMedium),
            const SizedBox(height: AppMetrics.spaceXs),
            Text(_kadSummary(l10n, facts), style: textTheme.bodyMedium),
            const SizedBox(height: AppMetrics.spaceSm),
            Text(
              l10n.advancedAntiFakeHint(filteredFakeCount),
              style: textTheme.bodySmall?.copyWith(
                color: AppTokens.textSecondary,
              ),
            ),
          ],
        ),
        _ => Text(l10n.errorDaemonStarting, style: textTheme.bodyMedium),
      },
    );
  }

  String _ed2kSummary(AppLocalizations l10n, _NetworkFacts facts) {
    if (!facts.ed2kConnected) {
      return l10n.networkEd2kDisconnected;
    }
    final serverLabel = facts.ed2kServer ?? 'eD2k';
    final idLabel = facts.highId ? l10n.idHigh : l10n.idLow;
    return l10n.networkEd2kConnected(serverLabel, idLabel);
  }

  String _kadSummary(AppLocalizations l10n, _NetworkFacts facts) {
    if (!facts.kadConnected) {
      return l10n.networkKadDisconnected;
    }
    // A firewall the engine does not report is not written: the quality
    // counts it as open, and «dietro firewall» here would contradict it.
    final firewalled = facts.kadFirewalledTcp;
    if (firewalled == null) return l10n.networkKadConnectedUnknownMode;
    return l10n.networkKadConnected(
      firewalled ? l10n.kadFirewalled : l10n.kadOpen,
    );
  }
}

/// What the card writes about the two networks.
typedef _NetworkFacts = ({
  ConnectionQuality quality,
  bool ed2kConnected,
  String? ed2kServer,
  bool highId,
  bool kadConnected,
  bool? kadFirewalledTcp,
});

/// The data becomes a record, compared by value: `EngineStatus` and its two
/// networks have no `==`, and are new objects at every read.
/// Loading and error pass through as they are.
Object _networkFactsOf(SyncedValue<EngineStatus> status) => switch (status) {
  SyncedData(value: final engine) => (
    quality: engine.quality,
    ed2kConnected: engine.ed2k.isConnected,
    ed2kServer: engine.ed2k.serverName ?? engine.ed2k.serverAddress,
    highId: engine.ed2k.highId,
    kadConnected: engine.kad.isConnected,
    kadFirewalledTcp: engine.kad.firewalledTcp,
  ),
  SyncedLoading() || SyncedFailure() => status,
};
