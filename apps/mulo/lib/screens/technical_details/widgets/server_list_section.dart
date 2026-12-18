import 'package:amule_api/models.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../../config/engine_config.dart';
import '../../../l10n/l10n.dart';
import '../../../providers/amule_providers.dart';
import '../../../theme/app_metrics.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/engine/engine_labels.dart';
import 'network_dialogs.dart';
import 'server_tile.dart';

/// The eD2k servers amuled knows, for whoever wants to look inside: connect
/// to one, remove it, add some, update the list from a URL.
class ServerListSection extends HookConsumerWidget {
  const ServerListSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final servers = ref.watch(serverListControllerProvider);
    // Only the address, with `select`: the status changes at every speed
    // read. While connecting it is not yet «the server we are connected to».
    final connectedAddress = ref.watch(
      engineStatusProvider.select((status) {
        final ed2k = status.valueOrNull?.ed2k;
        return ed2k != null && ed2k.isConnected ? ed2k.serverAddress : null;
      }),
    );
    // Actions that end here: local flags, not a notifier. The ecid of the
    // server being worked on, and whether an add or an update is in progress.
    final busyEcid = useState<int?>(null);
    final isWorking = useState(false);
    // Read at the tap, not during build: `ref.read` is for actions.
    ServerListController controller() =>
        ref.read(serverListControllerProvider.notifier);

    Future<void> onServer(
      Ed2kServer server,
      Future<void> Function() action,
      String success,
    ) async {
      busyEcid.value = server.ecid;
      await runNetworkAction(context, action, success: success);
      if (context.mounted) busyEcid.value = null;
    }

    Future<void> connect(Ed2kServer server) => onServer(
      server,
      () => controller().connect(server),
      l10n.serverConnectRequested(_labelOf(server)),
    );

    Future<void> remove(Ed2kServer server) async {
      if (!await _confirmRemoval(context, server)) return;
      if (!context.mounted) return;
      await onServer(
        server,
        () => controller().remove(server),
        l10n.serverRemoved,
      );
    }

    Future<void> work(Future<void> Function() action, String success) async {
      isWorking.value = true;
      await runNetworkAction(context, action, success: success);
      if (context.mounted) isWorking.value = false;
    }

    Future<void> add() async {
      final typed = await showEndpointDialog(
        context,
        title: l10n.actionAddServer,
        confirmLabel: l10n.actionAdd,
        askName: true,
      );
      if (typed == null || !context.mounted) return;
      final (endpoint, name) = typed;
      await work(
        () => controller().add(address: endpoint.address, name: name),
        l10n.serverAdded,
      );
    }

    Future<void> updateFromUrl() async {
      final url = await showUrlDialog(
        context,
        title: l10n.actionUpdateServerList,
        // The same source the engine downloads at its first start.
        initialUrl: engineConfig.serverMetUrls.first,
      );
      if (url == null || !context.mounted) return;
      await work(
        () => controller().updateFromUrl(url),
        l10n.serverListUpdateRequested,
      );
    }

    // `.value` even with an error: Riverpod keeps the previous list, and a
    // failed re-read must not empty the screen.
    final list = servers.value;

    return Container(
      decoration: AppTheme.cardSurface,
      padding: const EdgeInsets.all(AppMetrics.spaceLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.serversTitle, style: textTheme.titleMedium),
          const SizedBox(height: AppMetrics.spaceXxs),
          Text(
            l10n.serversAutoPriorityNote,
            style: textTheme.bodySmall?.copyWith(
              color: AppTokens.textSecondary,
            ),
          ),
          const SizedBox(height: AppMetrics.spaceMd),
          if (list == null && servers.hasError) ...[
            Text(
              engineErrorMessage(l10n, servers.error!),
              style: textTheme.bodyMedium,
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => controller().refresh(),
                child: Text(l10n.actionRetry),
              ),
            ),
          ] else if (list == null)
            const Center(child: CircularProgressIndicator())
          else if (list.isEmpty)
            Text(l10n.serverListEmpty, style: textTheme.bodyMedium)
          else
            for (final (index, server) in list.indexed) ...[
              if (index > 0) const SizedBox(height: AppMetrics.spaceSm),
              _tileFor(
                server,
                isConnected: server.address == connectedAddress,
                busy: busyEcid.value == server.ecid,
                onConnect: () => connect(server),
                onRemove: () => remove(server),
              ),
            ],
          const SizedBox(height: AppMetrics.spaceMd),
          Wrap(
            spacing: AppMetrics.spaceSm,
            runSpacing: AppMetrics.spaceSm,
            children: [
              OutlinedButton.icon(
                onPressed: isWorking.value ? null : add,
                icon: const Icon(Icons.add, size: AppMetrics.iconMd),
                label: Text(l10n.actionAddServer),
              ),
              OutlinedButton.icon(
                onPressed: isWorking.value ? null : updateFromUrl,
                icon: const Icon(
                  Icons.cloud_download_outlined,
                  size: AppMetrics.iconMd,
                ),
                label: Text(l10n.actionUpdateServerList),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // No actions on the server we are connected to: connecting again is
  // pointless, and amuled refuses to remove it while connected.
  Widget _tileFor(
    Ed2kServer server, {
    required bool isConnected,
    required bool busy,
    required VoidCallback onConnect,
    required VoidCallback onRemove,
  }) => ServerTile(
    server: server,
    isConnected: isConnected,
    busy: busy,
    onConnect: isConnected ? null : onConnect,
    onRemove: isConnected ? null : onRemove,
  );

  Future<bool> _confirmRemoval(BuildContext context, Ed2kServer server) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.removeServerTitle),
        content: Text(l10n.removeServerBody(_labelOf(server))),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.removeServerKeep),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.removeServerConfirm),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }
}

String _labelOf(Ed2kServer server) =>
    server.name.trim().isEmpty ? server.address : server.name;
