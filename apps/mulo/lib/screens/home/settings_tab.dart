import 'package:amule_api/models.dart';
import 'package:amule_engine/models.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../l10n/l10n.dart';
import '../../providers/amule_providers.dart';
import '../../theme/app_metrics.dart';
import '../../theme/app_theme.dart';
import '../../widgets/engine/engine_labels.dart';
import '../../widgets/common/pill.dart';
import 'widgets/brand_wordmark.dart';

/// Tab 3 ("Impostazioni"): the Download and space section (automatic folder
/// + measured free space), speed profiles, the mobile data switch, the item
/// that opens the technical details and, at the bottom, the brand's name and
/// motto.
class SettingsTabView extends ConsumerWidget {
  const SettingsTabView({required this.onOpenTechnicalDetails, super.key});

  final VoidCallback onOpenTechnicalDetails;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final prefsAsync = ref.watch(enginePreferencesControllerProvider);
    // `.value` even inside an error: the tab re-reads at every entry, and a
    // failed re-read briefly hid the limits and the switch at every visit.
    // The previous value was really read; with none, it stays null and the
    // tab says it cannot read.
    final prefs = prefsAsync.value;
    // With `select`: the whole state changes at every speed read.
    final freeBytes = ref.watch(
      engineStatusProvider.select(
        (status) => status.valueOrNull?.tempFreeBytes,
      ),
    );
    final freeLabel = freeBytes == null
        ? l10n.valueUnknown
        : sizeLabel(l10n, freeBytes);

    final lifecycle = ref.watch(engineLifecycleProvider);
    final saveFolder = ref.watch(saveFolderProvider);
    // By capability, never by platform: where sharing does not exist the
    // gateway says it is unavailable, like `SaveFolder.canChoose`.
    final lanAvailable = ref.watch(
      lanSharingProvider.select((sharing) => sharing.available),
    );
    final lanEnabled = ref.watch(
      lanSharingProvider.select((sharing) => sharing.enabled),
    );

    final selectedProfile = prefs?.speedProfile;

    Future<void> changeWifiOnly(bool wifiOnly) async {
      final accepted = await ref
          .read(engineLifecycleProvider.notifier)
          .setWifiOnly(wifiOnly);
      if (!context.mounted) return;
      // A refusal from the native side leaves the switch as it was: «you can
      // now use mobile data» would be false, and so would silence.
      final message = !accepted
          ? l10n.wifiOnlyRefused
          : wifiOnly
          ? null
          : l10n.wifiOnlyOffWarning;
      if (message == null) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }

    Future<void> changeKeepAlive(bool enabled) async {
      final accepted = await ref
          .read(engineLifecycleProvider.notifier)
          .setBackgroundKeepAlive(enabled);
      if (accepted || !context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.wifiOnlyRefused)));
    }

    // A failed save leaves the true value on screen: it is the message that
    // explains why the profile went back.
    Future<void> save(Future<void> Function() write) async {
      try {
        await write();
      } on AmuleException {
        if (!context.mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.settingsSaveFailed)));
      }
    }

    Future<void> chooseFolder() async {
      final usable = await ref.read(saveFolderProvider.notifier).choose();
      if (usable || !context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.saveFolderChooseFailed)));
    }

    // Turning it off is the only direction with a risk: say so first, and
    // let the person choose.
    Future<void> changeDiskStop(bool stops) async {
      if (!stops) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(l10n.diskStopOffTitle),
            content: Text(l10n.diskStopOffBody),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text(l10n.diskStopOffKeep),
              ),
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text(l10n.diskStopOffConfirm),
              ),
            ],
          ),
        );
        if (confirmed != true) return;
      }
      await save(
        () => ref
            .read(enginePreferencesControllerProvider.notifier)
            .setStopsOnLowDiskSpace(stops),
      );
    }

    Future<void> selectProfile(SpeedProfilePreset preset) => save(
      () => ref
          .read(enginePreferencesControllerProvider.notifier)
          .selectSpeedProfile(preset),
    );

    return ListView(
      padding: const EdgeInsets.all(AppMetrics.spaceLg),
      children: [
        // With the engine stopped the settings cannot be read, and that is
        // not news: the other tabs already say so. It is not a read error.
        if (prefsAsync.hasError && prefs == null && !lifecycle.isHeld) ...[
          DecoratedBox(
            decoration: BoxDecoration(
              color: AppTokens.dangerSoft,
              borderRadius: BorderRadius.circular(AppMetrics.radiusCard),
            ),
            child: Padding(
              padding: const EdgeInsets.all(AppMetrics.spaceMd),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.preferencesLoadFailed,
                      style: textTheme.bodyMedium?.copyWith(
                        color: AppTokens.danger,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => ref
                        .read(enginePreferencesControllerProvider.notifier)
                        .retry(),
                    child: Text(l10n.actionRetry),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppMetrics.spaceLg),
        ],

        // Download and space section
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                l10n.settingsStorageSectionTitle,
                style: textTheme.titleSmall,
              ),
            ),
            const SizedBox(width: AppMetrics.spaceSm),
            Flexible(
              child: Text(
                l10n.settingsStorageSectionHint,
                textAlign: TextAlign.end,
                style: textTheme.labelSmall?.copyWith(
                  color: AppTokens.textSecondary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppMetrics.spaceSm),
        Container(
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
                      borderRadius: BorderRadius.circular(
                        AppMetrics.radiusChip,
                      ),
                    ),
                    child: const Icon(
                      Icons.folder_outlined,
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
                          l10n.settingsSaveFolderTitle,
                          style: textTheme.labelLarge,
                        ),
                        const SizedBox(height: AppMetrics.spaceXxs),
                        // On the desktop the real path: Android's sentence
                        // («Memoria interna > …») means nothing there. On iOS
                        // the app's folder, as Files shows it.
                        Text(
                          saveFolder.path ??
                              switch (saveFolder.kind) {
                                SaveFolderKind.downloads =>
                                  l10n.settingsSaveFolderPath,
                                SaveFolderKind.appDocuments =>
                                  saveFolder.onIpad
                                      ? l10n.settingsSaveFolderAppDocumentsIpad
                                      : l10n.settingsSaveFolderAppDocuments,
                                _ =>
                                  saveFolder.name ??
                                      l10n.settingsSaveFolderPath,
                              },
                          style: textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  // «Automatico» is only the folder the app chooses.
                  if (saveFolder.kind == SaveFolderKind.downloads) ...[
                    const SizedBox(width: AppMetrics.spaceSm),
                    // Flexible: with enlarged text «Automatico» alone was
                    // wider than the space left, and the row overflowed.
                    // Hidden while the «Nessuna configurazione» banner pushed
                    // it down. The Align brings it to the right edge, where
                    // the switch of the rows below sits: the Flexible left it
                    // mid-row.
                    Flexible(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Pill(
                          color: AppTokens.primarySoft,
                          padding: Pill.badgePadding,
                          child: Text(
                            l10n.badgeAutomatic,
                            style: textTheme.labelSmall?.copyWith(
                              color: AppTokens.primary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              // The fallback is not silent: whoever looks for the files in
              // the chosen folder would not find them, and would not know why.
              if (saveFolder.kind == SaveFolderKind.unavailable) ...[
                const SizedBox(height: AppMetrics.spaceSm),
                Text(
                  l10n.saveFolderUnavailable,
                  style: textTheme.bodySmall?.copyWith(color: AppTokens.danger),
                ),
              ],
              // Desktop: the folder under Downloads is denied, and the path
              // shown is the one hidden in the engine's data.
              if (saveFolder.kind == SaveFolderKind.fallback) ...[
                const SizedBox(height: AppMetrics.spaceSm),
                Text(
                  l10n.saveFolderDownloadsUnavailable,
                  style: textTheme.bodySmall?.copyWith(color: AppTokens.danger),
                ),
              ],
              // Desktop: copies halted by a ledger that cannot be read.
              // Whoever looks for the files in the folder above would not
              // find them.
              if (saveFolder.copiesHalted) ...[
                const SizedBox(height: AppMetrics.spaceSm),
                Text(
                  l10n.saveFolderCopiesHalted,
                  style: textTheme.bodySmall?.copyWith(color: AppTokens.danger),
                ),
              ],
              if (saveFolder.canChoose)
                Wrap(
                  alignment: WrapAlignment.end,
                  children: [
                    // Only with a choice to forget: in the desktop fallback
                    // with no choice the tap did nothing.
                    if (saveFolder.canReset)
                      TextButton(
                        onPressed: () =>
                            ref.read(saveFolderProvider.notifier).reset(),
                        child: Text(l10n.actionResetFolder),
                      ),
                    TextButton(
                      onPressed: chooseFolder,
                      child: Text(l10n.actionChangeFolder),
                    ),
                  ],
                ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: AppMetrics.spaceMd),
                child: Divider(),
              ),
              // A single row: the free space and the stop that protects it.
              // The threshold is read-only: the engine sets it in the first
              // amule.conf (MinFreeDiskSpace, on Android and on the desktop),
              // and the sentence states it only when the stop is on.
              // Here and not next to «solo Wi-Fi»: it is an amuleapi
              // PATCH /preferences, and it exists on the desktop too, where
              // «solo Wi-Fi» does not.
              // The switch only with the settings read: on a value that is
              // not known it would show an invented state.
              _ToggleSettingRow(
                icon: Icons.sd_storage_outlined,
                // Without a switch (settings not read) a neutral title:
                // «Mi fermo se…» would promise a state that is not
                // known.
                title: prefs == null
                    ? l10n.settingsDiskSpaceTitle
                    : l10n.settingsDiskStopTitle,
                subtitle: switch (prefs) {
                  EnginePreferences(
                    stopsOnLowDiskSpace: true,
                    :final minFreeSpaceMib,
                  ) =>
                    l10n.settingsDiskStopSubtitle(
                      freeLabel,
                      freeSpaceLabel(l10n, minFreeSpaceMib),
                    ),
                  _ => l10n.storageFreeLabel(freeLabel),
                },
                value: prefs?.stopsOnLowDiskSpace,
                onChanged: changeDiskStop,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppMetrics.spaceXl),

        // Download speed and network section
        // Flexible as in the Space section: with enlarged text the two
        // sentences do not fit on one row, and the section moved up since
        // the «Nessuna configurazione» banner is gone.
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                l10n.settingsSpeedSectionTitle,
                style: textTheme.titleSmall,
              ),
            ),
            const SizedBox(width: AppMetrics.spaceSm),
            Flexible(
              child: Text(
                l10n.settingsSpeedTapHint,
                textAlign: TextAlign.end,
                style: textTheme.labelSmall?.copyWith(color: AppTokens.primary),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppMetrics.spaceSm),
        // Limits written from outside (`amuleapi`'s web interface, another
        // app) that match no profile: they are stated with their values,
        // instead of leaving three profiles all off with no explanation.
        if (prefs != null && selectedProfile == null) ...[
          _SpeedProfileCard(
            icon: Icons.tune,
            title: l10n.speedProfileCustomTitle,
            description: l10n.speedProfileCustomBody(
              _limitLabel(l10n, prefs.maxDownloadKibps),
              _limitLabel(l10n, prefs.maxUploadKibps),
            ),
            selected: true,
            onTap: null,
          ),
          const SizedBox(height: AppMetrics.spaceSm),
        ],
        _SpeedProfileCard(
          icon: Icons.rocket_launch_outlined,
          title: l10n.speedProfileMaxTitle,
          badge: l10n.speedProfileMaxBadge,
          description: l10n.speedProfileMaxBody,
          selected: selectedProfile == SpeedProfilePreset.maximum,
          onTap: () => selectProfile(SpeedProfilePreset.maximum),
        ),
        const SizedBox(height: AppMetrics.spaceSm),
        _SpeedProfileCard(
          icon: Icons.balance_outlined,
          title: l10n.speedProfileBalancedTitle,
          description: l10n.speedProfileBalancedBody,
          selected: selectedProfile == SpeedProfilePreset.balanced,
          onTap: () => selectProfile(SpeedProfilePreset.balanced),
        ),
        const SizedBox(height: AppMetrics.spaceSm),
        _SpeedProfileCard(
          icon: Icons.nightlight_outlined,
          title: l10n.speedProfileNightTitle,
          description: l10n.speedProfileNightBody,
          selected: selectedProfile == SpeedProfilePreset.night,
          onTap: () => selectProfile(SpeedProfilePreset.night),
        ),
        const SizedBox(height: AppMetrics.spaceXl),

        // Mobile data section. Where there is nothing to decide it is not
        // shown: a switch that does nothing is worse than no switch.
        if (lifecycle.nativeControlAvailable) ...[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Flexible like the other two headers: with enlarged text the
              // title alone is wider than the row.
              Flexible(
                child: Text(
                  l10n.settingsMobileDataSectionTitle,
                  style: textTheme.titleSmall,
                ),
              ),
              const Icon(
                Icons.verified_user_outlined,
                size: AppMetrics.iconSm,
                color: AppTokens.success,
              ),
            ],
          ),
          const SizedBox(height: AppMetrics.spaceSm),
          Container(
            decoration: AppTheme.cardSurface,
            padding: const EdgeInsets.all(AppMetrics.spaceLg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ToggleSettingRow(
                  icon: Icons.wifi,
                  title: l10n.settingsWifiOnlyTitle,
                  subtitle: l10n.settingsWifiOnlySubtitle,
                  value: lifecycle.wifiOnly,
                  onChanged: changeWifiOnly,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppMetrics.spaceXl),
        ],

        if (lifecycle.nativeControlAvailable) ...[
          Text(l10n.settingsEngineSectionTitle, style: textTheme.titleSmall),
          const SizedBox(height: AppMetrics.spaceSm),
          Container(
            decoration: AppTheme.cardSurface,
            padding: const EdgeInsets.all(AppMetrics.spaceLg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // By capability, never by platform: the gateway says whether
                // the engine can be kept running in the background (iOS).
                if (lifecycle.backgroundKeepAliveAvailable) ...[
                  _ToggleSettingRow(
                    icon: Icons.battery_alert_outlined,
                    title: l10n.settingsKeepAliveTitle,
                    subtitle: l10n.settingsKeepAliveSubtitle,
                    value: lifecycle.backgroundKeepAlive,
                    onChanged: changeKeepAlive,
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: AppMetrics.spaceMd),
                    child: Divider(),
                  ),
                ],
                Text(l10n.settingsSharingNote, style: textTheme.bodySmall),
                const SizedBox(height: AppMetrics.spaceMd),
                if (lifecycle.phase == EngineRunPhase.stopped ||
                    lifecycle.phase == EngineRunPhase.failed) ...[
                  // Not for a failure only a new launch undoes (iOS): the
                  // failure's text says to reopen the app.
                  if (lifecycle.canRestart)
                    FilledButton(
                      onPressed: () =>
                          ref.read(engineLifecycleProvider.notifier).restart(),
                      child: Text(l10n.actionRestartEngine),
                    ),
                ] else ...[
                  OutlinedButton(
                    onPressed: () =>
                        ref.read(engineLifecycleProvider.notifier).stop(),
                    child: Text(l10n.actionStopEngine),
                  ),
                  // «Ferma» turns sharing off too, and «Riavvia» does not turn
                  // it back on: whoever uses it must know before tapping.
                  if (lanEnabled) ...[
                    const SizedBox(height: AppMetrics.spaceSm),
                    Text(
                      l10n.settingsStopAlsoStopsSharing,
                      style: textTheme.bodySmall,
                    ),
                  ],
                ],
                if (lifecycle.notifications == NotificationAccess.denied) ...[
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: AppMetrics.spaceMd),
                    child: Divider(),
                  ),
                  Text(l10n.notificationsOffNote, style: textTheme.bodySmall),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => ref
                          .read(engineLifecycleProvider.notifier)
                          .openNotificationSettings(),
                      child: Text(l10n.actionOpenSystemSettings),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppMetrics.spaceXl),
        ],

        if (lanAvailable) ...[
          const _LanSharingSection(),
          const SizedBox(height: AppMetrics.spaceXl),
        ],

        // Technical details, the last item before the signature. No version:
        // it cannot be read from the pubspec without one more package, and a
        // number written by hand silently goes stale.
        InkWell(
          borderRadius: BorderRadius.circular(AppMetrics.radiusCard),
          onTap: onOpenTechnicalDetails,
          child: Ink(
            decoration: AppTheme.cardSurface,
            padding: const EdgeInsets.all(AppMetrics.spaceLg),
            child: Row(
              children: [
                Container(
                  width: AppMetrics.iconBoxSize,
                  height: AppMetrics.iconBoxSize,
                  decoration: BoxDecoration(
                    color: AppTokens.primarySoft,
                    borderRadius: BorderRadius.circular(AppMetrics.radiusChip),
                  ),
                  child: const Icon(
                    Icons.info_outline,
                    size: AppMetrics.iconMd,
                    color: AppTokens.primary,
                  ),
                ),
                const SizedBox(width: AppMetrics.spaceMd),
                Expanded(
                  child: Text(
                    l10n.advancedTechnicalLink,
                    style: textTheme.labelLarge,
                  ),
                ),
                const Icon(
                  Icons.chevron_right,
                  size: AppMetrics.iconLg,
                  color: AppTokens.textSecondary,
                ),
              ],
            ),
          ),
        ),
        const _BrandFooter(),
      ],
    );
  }

  /// A limit in KiB/s as the app writes it; `0` is «no limit», not zero.
  String _limitLabel(AppLocalizations l10n, int kibps) =>
      kibps == 0 ? l10n.speedLimitNone : l10n.speedKilobytes(kibps);
}

/// «Condividi in casa»: the switch, why it is not sharing right now, and the
/// paired devices, to remove one by one. Pairing is done from the computer,
/// which shows the QR: here, how to do it, and the camera to frame it.
class _LanSharingSection extends HookConsumerWidget {
  const _LanSharingSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final sharing = ref.watch(lanSharingProvider);
    final clients = ref.watch(lanClientsProvider);
    // An outcome that matters only to whoever tapped the button: local state.
    final cameraMissing = useState(false);
    final engineStopped = ref.watch(
      engineLifecycleProvider.select(
        (lifecycle) =>
            lifecycle.phase == EngineRunPhase.stopped ||
            lifecycle.phase == EngineRunPhase.failed,
      ),
    );

    // Removing it is irreversible for whoever is on the other side: to get it
    // back it must be paired again with the QR. Ask first.
    Future<void> revoke(LanClient client) async {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(l10n.lanRevokeTitle(client.name)),
          content: Text(l10n.lanRevokeBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.actionCancel),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.lanRevokeConfirm),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
      await ref.read(lanClientsProvider.notifier).revoke(client.id);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.lanSectionTitle, style: textTheme.titleSmall),
        const SizedBox(height: AppMetrics.spaceSm),
        Container(
          decoration: AppTheme.cardSurface,
          padding: const EdgeInsets.all(AppMetrics.spaceLg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _ToggleSettingRow(
                icon: Icons.devices_outlined,
                title: l10n.lanToggleTitle,
                subtitle: _lanStateLine(l10n, sharing),
                value: sharing.enabled,
                onChanged: ref.read(lanSharingProvider.notifier).setEnabled,
              ),
              // «Ferma» turns it off: if it is on with the engine stopped,
              // the person turned it back on, and the note says the phone is
              // only sharing.
              if (sharing.enabled && engineStopped) ...[
                const SizedBox(height: AppMetrics.spaceSm),
                Text(l10n.lanEngineStoppedNote, style: textTheme.bodySmall),
              ],
              // Explains the speed profile that, meanwhile, is none of the
              // usual ones.
              if (sharing.uploadLowered) ...[
                const SizedBox(height: AppMetrics.spaceSm),
                Text(l10n.lanUploadLoweredNote, style: textTheme.bodySmall),
              ],
              const SizedBox(height: AppMetrics.spaceMd),
              Text(l10n.lanPairHint, style: textTheme.bodySmall),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () async {
                    final result = await ref
                        .read(lanSharingProvider.notifier)
                        .openPairingCamera();
                    if (!context.mounted) return;
                    cameraMissing.value = result == PairingCameraResult.noApp;
                  },
                  child: Text(l10n.lanOpenCamera),
                ),
              ),
              if (cameraMissing.value)
                Text(l10n.lanCameraMissing, style: textTheme.bodySmall),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: AppMetrics.spaceMd),
                child: Divider(),
              ),
              Text(l10n.lanClientsTitle, style: textTheme.labelLarge),
              if (clients.isEmpty) ...[
                const SizedBox(height: AppMetrics.spaceXxs),
                Text(l10n.lanClientsEmpty, style: textTheme.bodySmall),
              ],
              for (final client in clients)
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // The name the device gave itself: not
                          // translated.
                          Text(client.name, style: textTheme.bodyMedium),
                          Text(
                            l10n.lanClientPairedOn(
                              DateTime.fromMillisecondsSinceEpoch(
                                client.pairedAtMs,
                              ),
                            ),
                            style: textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: l10n.lanRevokeTooltip,
                      onPressed: () => revoke(client),
                      icon: const Icon(
                        Icons.link_off_outlined,
                        size: AppMetrics.iconMd,
                        color: AppTokens.textSecondary,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// Why the phone is sharing or not, right now.
  static String _lanStateLine(AppLocalizations l10n, LanSharing sharing) {
    if (!sharing.enabled) return l10n.lanStateOff;
    return switch (sharing.reason) {
      null => l10n.lanStateListening,
      LanSharingReason.off => l10n.lanStateOff,
      LanSharingReason.serviceStopped => l10n.lanStateStarting,
      LanSharingReason.noWifi => l10n.lanStateNoWifi,
      LanSharingReason.noIpv4 => l10n.lanStateNoIpv4,
      LanSharingReason.unknownNetwork => l10n.lanStateUnknownNetwork,
      LanSharingReason.bindFailed => l10n.lanStateBindFailed,
    };
  }
}

/// The signature at the bottom of the settings: the brand's name and motto.
class _BrandFooter extends StatelessWidget {
  const _BrandFooter();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: AppMetrics.spaceXl),
      child: Column(
        children: [
          BrandWordmark(style: textTheme.titleSmall),
          const SizedBox(height: AppMetrics.spaceXxs),
          Text(
            context.l10n.brandTagline,
            style: textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
          // Flutter's page: the Dart packages, plus what `bootstrap()` adds
          // (the engine, libmpv and FFmpeg, the font).
          TextButton(
            onPressed: () => showLicensePage(
              context: context,
              applicationName: context.l10n.brandName,
            ),
            child: Text(context.l10n.openSourceLicenses),
          ),
        ],
      ),
    );
  }
}

class _SpeedProfileCard extends StatelessWidget {
  const _SpeedProfileCard({
    required this.icon,
    required this.title,
    required this.description,
    required this.selected,
    required this.onTap,
    this.badge,
  });

  final IconData icon;
  final String title;
  final String? badge;
  final String description;
  final bool selected;

  /// `null`: the card only states the status, nothing is chosen.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    // The background is the InkWell's Material: a `DecoratedBox` under the
    // InkWell covered the ink, and an `Ink` would shift the content by the
    // border's thickness, which changes with the selection. No animation, as
    // before.
    return Material(
      color: AppTokens.surface,
      animationDuration: Duration.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppMetrics.radiusCard),
        side: BorderSide(
          color: selected ? AppTokens.primaryDeep : AppTokens.border,
          width: selected
              ? AppMetrics.borderWidthStrong
              : AppMetrics.borderWidth,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppMetrics.radiusCard),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppMetrics.spaceLg),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                icon,
                size: AppMetrics.iconLg,
                color: selected
                    ? AppTokens.primaryDeep
                    : AppTokens.textSecondary,
              ),
              const SizedBox(width: AppMetrics.spaceMd),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: AppMetrics.spaceXs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(title, style: textTheme.titleSmall),
                        if (badge case final badgeText?)
                          Pill(
                            color: AppTokens.primaryDeep,
                            child: Text(
                              badgeText,
                              style: textTheme.labelSmall?.copyWith(
                                color: AppTokens.onPrimary,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: AppMetrics.spaceXs),
                    Text(description, style: textTheme.bodySmall),
                  ],
                ),
              ),
              const SizedBox(width: AppMetrics.spaceSm),
              Icon(
                selected ? Icons.check_circle : Icons.radio_button_unchecked,
                size: AppMetrics.iconMd,
                color: selected ? AppTokens.primaryDeep : AppTokens.border,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ToggleSettingRow extends StatelessWidget {
  const _ToggleSettingRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  /// `null`: the value is not read yet, and the switch is not there.
  final bool? value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      children: [
        Container(
          width: AppMetrics.iconBoxSize,
          height: AppMetrics.iconBoxSize,
          decoration: BoxDecoration(
            color: AppTokens.primarySoft,
            borderRadius: BorderRadius.circular(AppMetrics.radiusChip),
          ),
          child: Icon(icon, size: AppMetrics.iconMd, color: AppTokens.primary),
        ),
        const SizedBox(width: AppMetrics.spaceMd),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: textTheme.labelLarge),
              const SizedBox(height: AppMetrics.spaceXxs),
              Text(subtitle, style: textTheme.bodySmall),
            ],
          ),
        ),
        if (value case final value?) Switch(value: value, onChanged: onChanged),
      ],
    );
  }
}
