import 'package:material_ui/material_ui.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../config/engine_config.dart';
import '../../../l10n/l10n.dart';
import '../../../providers/amule_providers.dart';
import '../../../theme/app_metrics.dart';
import '../../../theme/app_theme.dart';
import 'network_dialogs.dart';

/// Kad for whoever wants to tinker with it: update the nodes from a URL, or
/// bootstrap from a known node. Kad's state is already in the details card.
class KadSection extends HookConsumerWidget {
  const KadSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    // An action that ends here: a local flag is enough.
    final isWorking = useState(false);
    // Read at the tap, not during build: `ref.read` is for actions.
    EngineStatusNotifier status() => ref.read(engineStatusProvider.notifier);

    Future<void> work(Future<void> Function() action, String success) async {
      isWorking.value = true;
      await runNetworkAction(context, action, success: success);
      if (context.mounted) isWorking.value = false;
    }

    Future<void> updateNodes() async {
      final url = await showUrlDialog(
        context,
        title: l10n.actionUpdateKadNodes,
        // The same source the engine downloads at its first start.
        initialUrl: engineConfig.nodesDatUrls.first,
        // amuled stops and restarts Kad without asking (upstream): say so
        // first.
        note: l10n.updateKadNodesNote,
      );
      if (url == null || !context.mounted) return;
      await work(
        () => status().updateKadNodes(url),
        l10n.kadNodesUpdateRequested,
      );
    }

    Future<void> bootstrap() async {
      final typed = await showEndpointDialog(
        context,
        title: l10n.actionBootstrapKad,
        confirmLabel: l10n.actionBootstrapKad,
      );
      if (typed == null || !context.mounted) return;
      final (endpoint, _) = typed;
      await work(
        () => status().bootstrapKad(endpoint.ip, endpoint.port),
        l10n.kadBootstrapRequested,
      );
    }

    return Container(
      decoration: AppTheme.cardSurface,
      padding: const EdgeInsets.all(AppMetrics.spaceLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.kadTitle, style: textTheme.titleMedium),
          const SizedBox(height: AppMetrics.spaceMd),
          Wrap(
            spacing: AppMetrics.spaceSm,
            runSpacing: AppMetrics.spaceSm,
            children: [
              OutlinedButton.icon(
                onPressed: isWorking.value ? null : updateNodes,
                icon: const Icon(
                  Icons.cloud_download_outlined,
                  size: AppMetrics.iconMd,
                ),
                label: Text(l10n.actionUpdateKadNodes),
              ),
              OutlinedButton.icon(
                onPressed: isWorking.value ? null : bootstrap,
                icon: const Icon(Icons.hub_outlined, size: AppMetrics.iconMd),
                label: Text(l10n.actionBootstrapKad),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
