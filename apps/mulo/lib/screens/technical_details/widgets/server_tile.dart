import 'package:amule_api/models.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../../l10n/l10n.dart';
import '../../../theme/app_metrics.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/common/pill.dart';

/// A priority's name in the app's language.
String serverPriorityLabel(AppLocalizations l10n, ServerPriority priority) =>
    switch (priority) {
      ServerPriority.high => l10n.serverPriorityHigh,
      ServerPriority.normal => l10n.serverPriorityNormal,
      ServerPriority.low => l10n.serverPriorityLow,
    };

/// A server of the eD2k list: name, address, its numbers, the priority
/// (read-only: the app chooses it) and, when there are any, the actions.
class ServerTile extends StatelessWidget {
  const ServerTile({
    required this.server,
    required this.isConnected,
    this.busy = false,
    this.onConnect,
    this.onRemove,
    super.key,
  });

  final Ed2kServer server;

  /// The engine is connected to this server.
  final bool isConnected;

  /// An action on this server is in progress: the buttons wait.
  final bool busy;

  /// Without it, the button is not there.
  final VoidCallback? onConnect;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final hasName = server.name.trim().isNotEmpty;
    final onConnect = this.onConnect;
    final onRemove = this.onRemove;

    // A number the server has not reported yet is not zero: a dash.
    String count(int? value) =>
        value == null ? l10n.valueUnknown : l10n.worldCounter(value);
    final ping = server.pingMs > 0
        ? l10n.serverPingValue(server.pingMs)
        : l10n.valueUnknown;

    return DecoratedBox(
      decoration: AppTheme.insetSurface,
      child: Padding(
        padding: const EdgeInsets.all(AppMetrics.spaceMd),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    hasName ? server.name : server.address,
                    style: textTheme.titleSmall,
                  ),
                ),
                if (isConnected) ...[
                  const SizedBox(width: AppMetrics.spaceSm),
                  Pill(
                    color: AppTokens.successSoft,
                    child: Text(
                      l10n.serverConnectedBadge,
                      style: textTheme.labelMedium?.copyWith(
                        color: AppTokens.success,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            if (hasName)
              Text(
                server.address,
                style: textTheme.bodySmall?.copyWith(
                  color: AppTokens.textSecondary,
                ),
              ),
            const SizedBox(height: AppMetrics.spaceXs),
            Text(
              l10n.serverStatsLine(
                count(server.userCount),
                count(server.fileCount),
                ping,
              ),
              style: textTheme.bodySmall,
            ),
            const SizedBox(height: AppMetrics.spaceSm),
            _PriorityBadge(priority: server.priority),
            if (onConnect != null || onRemove != null) ...[
              const SizedBox(height: AppMetrics.spaceXs),
              // Wrap and not Row: with enlarged text the two buttons wrap
              // instead of overflowing the card.
              Wrap(
                spacing: AppMetrics.spaceSm,
                children: [
                  if (onConnect != null)
                    TextButton.icon(
                      onPressed: busy ? null : onConnect,
                      icon: const Icon(Icons.link, size: AppMetrics.iconSm),
                      label: Text(l10n.actionConnectToServer),
                    ),
                  if (onRemove != null)
                    TextButton.icon(
                      onPressed: busy ? null : onRemove,
                      icon: const Icon(
                        Icons.delete_outline,
                        size: AppMetrics.iconSm,
                      ),
                      label: Text(l10n.actionRemoveServer),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PriorityBadge extends StatelessWidget {
  const _PriorityBadge({required this.priority});

  final ServerPriority priority;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final (foreground, background) = switch (priority) {
      ServerPriority.high => (AppTokens.accent, AppTokens.accentSoft),
      ServerPriority.normal => (AppTokens.textSecondary, AppTokens.primarySoft),
      ServerPriority.low => (AppTokens.textMuted, AppTokens.surfaceAlt),
    };

    return Pill(
      color: background,
      child: Text(
        serverPriorityLabel(context.l10n, priority),
        style: textTheme.labelSmall?.copyWith(color: foreground),
      ),
    );
  }
}
