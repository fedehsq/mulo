import 'package:amule_api/models.dart';
import 'package:amule_engine/models.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../l10n/l10n.dart';
import '../../models/download_controls.dart';
import '../../models/download_order.dart';
import '../../models/download_phrase.dart';
import '../../providers/amule_providers.dart';
import '../../router/routes.dart';
import '../../theme/app_metrics.dart';
import '../../theme/app_theme.dart';
import 'widgets/engine_hold_banner.dart';
import 'widgets/download_progress_bar.dart';
import 'widgets/file_type_icon.dart';
import '../../widgets/engine/engine_labels.dart';
import '../../widgets/common/pill.dart';
import 'widgets/round_icon_button.dart';
import 'widgets/tap_area.dart';

/// Tab 2 ("Download e Trasferimenti"): a speed summary, measured free space,
/// the In corso / Finiti selector, transfer cards each with a true sentence,
/// an expandable section of what is being sent to others and the "La rete
/// nel mondo" statistics (files and users reported by the daemon).
class DownloadsTabView extends HookConsumerWidget {
  const DownloadsTabView({this.onOpenSettings, super.key});

  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    // With `select`: speeds change at every read, and only the widgets that
    // write them read them.
    final freeBytes = ref.watch(
      engineStatusProvider.select(
        (status) => status.valueOrNull?.tempFreeBytes,
      ),
    );
    final downloads = ref.watch(downloadsControllerProvider);
    final lifecycle = ref.watch(engineLifecycleProvider);
    final exports = ref.watch(fileExportsProvider);
    final prefsAsync = ref.watch(enginePreferencesControllerProvider);
    final previewable = ref.watch(previewableDownloadsProvider);
    final showCompleted = useState(false);
    final uploadsExpanded = useState(true);

    // `.value` even inside an error, as in Settings: the preferences are
    // re-read at every entry into that tab, and a failed re-read removed the
    // space threshold from here. The previous value was really read; with
    // none it stays null, and the threshold is not mentioned.
    final prefs = prefsAsync.value;

    // Without a list read there is no count: «0» next to the error would say
    // there are no downloads, right when it cannot be known.
    final listKnown = downloads is SyncedData<List<DownloadItem>>;
    final allDownloads = downloads.valueOrNull ?? const <DownloadItem>[];
    final activeItems = downloadsInProgressOrder(
      allDownloads.where((item) => !item.isCompleted),
    );
    final completedItems = allDownloads
        .where((item) => item.isCompleted)
        .toList();
    final visibleItems = showCompleted.value ? completedItems : activeItems;

    // A failed action changes nothing on the row: if nobody says so, whoever
    // tapped the button believes it worked.
    Future<void> runAction(Future<void> Function() action) async {
      try {
        await action();
      } on AmuleException catch (error) {
        if (!context.mounted) return;
        // A `409` we can explain says what to do; the rest gets the action's
        // generic sentence.
        final message = switch (error) {
          ExportNotConfirmedException() => engineErrorMessage(l10n, error),
          ConflictException(:final code) =>
            conflictMessage(l10n, code) ?? l10n.downloadActionFailed,
          _ => l10n.downloadActionFailed,
        };
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
    }

    Future<void> remove(DownloadItem item) async {
      final notifier = ref.read(downloadsControllerProvider.notifier);
      // On the desktop the copy is checked before asking: without a copy,
      // removing deletes the only file, and the question must say so. The
      // rest is checked again by whoever removes, as on Android.
      final onlyCopy =
          item.isCompleted &&
          !item.canClearFromList &&
          exports.inPlace &&
          (await ref.read(fileExportsProvider.notifier).checkCopy(item))
                  .status ==
              ExportCheckStatus.noCopy;
      if (!context.mounted) return;
      // Cancelling throws away what was downloaded. Removing a finished file
      // deletes only the internal copy, but it must be said: from outside it
      // looks like «delete the file».
      final confirmed = item.isCompleted
          ? item.canClearFromList ||
                await _confirmRemoveCompleted(context, onlyCopy: onlyCopy)
          : await _confirmCancel(context, item.name);
      if (!confirmed) return;
      await runAction(
        () => notifier.removeDownload(item, deletesOnlyCopy: onlyCopy),
      );
    }

    // «Apri» and, on the desktop, «Mostra nella cartella»: the same outcome,
    // the same sentences.
    Future<void> launch(Future<OpenFileResult> Function() action) async {
      final result = await action();
      if (!context.mounted) return;
      final message = switch (result) {
        OpenFileResult.opened => null,
        OpenFileResult.noApp => l10n.openNoApp,
        OpenFileResult.notAllowed => l10n.openNotAllowed,
        OpenFileResult.missing => l10n.openMissing,
        OpenFileResult.recopying => l10n.openRecopying,
      };
      if (message == null) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }

    Widget card(DownloadItem item) => _DownloadTransferCard(
      key: ValueKey(item.hash),
      item: item,
      canOpen: exports.canOpen(item.name, item.sizeBytes),
      opensInPlace: exports.inPlace,
      exportPhase: exports.phaseOf(item.name, item.sizeBytes),
      lifecycle: lifecycle,
      minFreeLabel: prefs != null && prefs.stopsOnLowDiskSpace
          ? freeSpaceLabel(l10n, prefs.minFreeSpaceMib)
          : null,
      onOpen: () =>
          launch(() => ref.read(fileExportsProvider.notifier).open(item)),
      onShowInFolder: () => launch(
        () => ref.read(fileExportsProvider.notifier).showInFolder(item),
      ),
      onTogglePause: () => runAction(
        () => ref.read(downloadsControllerProvider.notifier).togglePause(item),
      ),
      onRemove: () => remove(item),
      onRefresh: () => ref.read(downloadsControllerProvider.notifier).refresh(),
      // Only when the parts needed are already on disk: a button that opens a
      // player stuck on «waiting» would disappoint.
      onPreview: previewable.contains(item.hash) && !item.isCompleted
          ? () => context.push(Routes.previewOf(item.hash))
          : null,
    );

    return ListView(
      padding: const EdgeInsets.all(AppMetrics.spaceLg),
      children: [
        EngineHoldBanner(onOpenSettings: onOpenSettings),
        // Transfer activity card
        Container(
          decoration: AppTheme.cardSurface,
          padding: const EdgeInsets.all(AppMetrics.spaceLg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.swap_vert,
                    size: AppMetrics.iconMd,
                    color: AppTokens.primary,
                  ),
                  const SizedBox(width: AppMetrics.spaceSm),
                  Expanded(
                    child: Text(
                      l10n.transfersActivityTitle,
                      style: textTheme.titleSmall,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppMetrics.spaceMd),
              Row(
                children: [
                  Expanded(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: AppTokens.successSoft,
                        borderRadius: BorderRadius.circular(
                          AppMetrics.radiusCard,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(AppMetrics.spaceMd),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l10n.totalDownloadSpeedLabel,
                              style: textTheme.labelSmall?.copyWith(
                                color: AppTokens.textSecondary,
                              ),
                            ),
                            const SizedBox(height: AppMetrics.spaceXs),
                            const _TotalSpeed(
                              upload: false,
                              color: AppTokens.success,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppMetrics.spaceSm),
                  Expanded(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: AppTokens.primarySoft,
                        borderRadius: BorderRadius.circular(
                          AppMetrics.radiusCard,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(AppMetrics.spaceMd),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l10n.totalUploadSpeedLabel,
                              style: textTheme.labelSmall?.copyWith(
                                color: AppTokens.textSecondary,
                              ),
                            ),
                            const SizedBox(height: AppMetrics.spaceXs),
                            const _TotalSpeed(
                              upload: true,
                              color: AppTokens.primaryDeep,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (freeBytes != null) ...[
                const SizedBox(height: AppMetrics.spaceMd),
                Row(
                  children: [
                    const Icon(
                      Icons.sd_storage_outlined,
                      size: AppMetrics.iconSm,
                      color: AppTokens.textSecondary,
                    ),
                    const SizedBox(width: AppMetrics.spaceXs),
                    Expanded(
                      child: Text(
                        prefs != null && prefs.stopsOnLowDiskSpace
                            ? l10n.storageFreeStopsBelow(
                                sizeLabel(l10n, freeBytes),
                                freeSpaceLabel(l10n, prefs.minFreeSpaceMib),
                              )
                            : l10n.storageFreeLabel(sizeLabel(l10n, freeBytes)),
                        style: textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppMetrics.spaceLg),

        // In corso / Finiti selector
        DecoratedBox(
          decoration: BoxDecoration(
            color: AppTokens.primarySoft,
            borderRadius: BorderRadius.circular(AppMetrics.radiusCard),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppMetrics.spaceXs),
            child: Row(
              children: [
                Expanded(
                  child: _SegmentButton(
                    label: l10n.downloadsTabActive,
                    count: listKnown
                        ? l10n.itemCount(activeItems.length)
                        : l10n.valueUnknown,
                    selected: !showCompleted.value,
                    onTap: () => showCompleted.value = false,
                  ),
                ),
                const SizedBox(width: AppMetrics.spaceXs),
                Expanded(
                  child: _SegmentButton(
                    label: l10n.downloadsTabCompleted,
                    count: listKnown
                        ? l10n.itemCount(completedItems.length)
                        : l10n.valueUnknown,
                    selected: showCompleted.value,
                    onTap: () => showCompleted.value = true,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppMetrics.spaceLg),

        // Transfer list. With the engine stopped and no list read there is
        // nothing to wait for, nor to say: the box at the top says why.
        if (downloads is SyncedLoading<List<DownloadItem>> && lifecycle.isHeld)
          const SizedBox.shrink()
        else if (downloads is SyncedLoading<List<DownloadItem>>)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: AppMetrics.spaceXl),
            child: Center(
              child: CircularProgressIndicator(
                strokeWidth: AppMetrics.borderWidthStrong,
              ),
            ),
          )
        else if (downloads case SyncedFailure(:final error))
          // Not an empty list: «no downloads» would be false information
          // right when it cannot be known which ones there are.
          Container(
            decoration: AppTheme.cardSurface,
            padding: const EdgeInsets.all(AppMetrics.spaceXl),
            child: Column(
              children: [
                const Icon(
                  Icons.cloud_off_outlined,
                  size: AppMetrics.iconXl,
                  color: AppTokens.danger,
                ),
                const SizedBox(height: AppMetrics.spaceSm),
                Text(
                  l10n.downloadsLoadFailed,
                  style: textTheme.titleSmall,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppMetrics.spaceXs),
                Text(
                  engineErrorMessage(l10n, error),
                  style: textTheme.bodyMedium?.copyWith(
                    color: AppTokens.textSecondary,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppMetrics.spaceMd),
                OutlinedButton(
                  onPressed: () =>
                      ref.read(downloadsControllerProvider.notifier).refresh(),
                  child: Text(l10n.actionRetry),
                ),
              ],
            ),
          )
        else if (visibleItems.isEmpty)
          Container(
            decoration: AppTheme.cardSurface,
            padding: const EdgeInsets.all(AppMetrics.spaceXl),
            child: Column(
              children: [
                const Icon(
                  Icons.download_done_outlined,
                  size: AppMetrics.iconXl,
                  color: AppTokens.textSecondary,
                ),
                const SizedBox(height: AppMetrics.spaceSm),
                Text(
                  showCompleted.value
                      ? l10n.downloadsEmptyCompleted
                      : l10n.downloadsEmptyActive,
                  style: textTheme.bodyMedium?.copyWith(
                    color: AppTokens.textSecondary,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          )
        else if (showCompleted.value)
          // The finished files by type, in the order of the types: whoever
          // looks for a film does not scroll through books and programs. An
          // empty group does not appear.
          for (final (index, group) in _groupsByType(
            completedItems,
          ).indexed) ...[
            if (index > 0) const SizedBox(height: AppMetrics.spaceLg),
            _CompletedGroupHeader(fileType: group.$1, count: group.$2.length),
            for (final item in group.$2) ...[
              const SizedBox(height: AppMetrics.spaceMd),
              card(item),
            ],
          ]
        else
          for (var i = 0; i < visibleItems.length; i++) ...[
            if (i > 0) const SizedBox(height: AppMetrics.spaceMd),
            card(visibleItems[i]),
          ],

        // Between sections the Settings spacing, twice the one between
        // download cards: with the same one, the uploads card looked like one
        // more download at the bottom of the list.
        const SizedBox(height: AppMetrics.spaceXl),

        // Collapsible card with what is being sent to others. `Ink` and not a
        // `Container`: the solid background would cover the header's ink.
        Ink(
          decoration: AppTheme.cardSurface,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(AppMetrics.radiusCard),
                onTap: () => uploadsExpanded.value = !uploadsExpanded.value,
                child: Padding(
                  padding: const EdgeInsets.all(AppMetrics.spaceLg),
                  child: Row(
                    children: [
                      Container(
                        width: AppMetrics.iconBoxSize,
                        height: AppMetrics.iconBoxSize,
                        decoration: BoxDecoration(
                          color: AppTokens.primarySoft,
                          borderRadius: BorderRadius.circular(
                            AppMetrics.radiusPill,
                          ),
                        ),
                        child: const Icon(
                          Icons.volunteer_activism_outlined,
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
                              l10n.uploadsCardTitle,
                              style: textTheme.titleSmall,
                            ),
                            const _UploadsSubtitle(),
                          ],
                        ),
                      ),
                      Icon(
                        uploadsExpanded.value
                            ? Icons.expand_less
                            : Icons.expand_more,
                        size: AppMetrics.iconLg,
                        color: AppTokens.textSecondary,
                      ),
                    ],
                  ),
                ),
              ),
              if (uploadsExpanded.value)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppMetrics.spaceLg,
                    0,
                    AppMetrics.spaceLg,
                    AppMetrics.spaceLg,
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: AppTokens.successSoft,
                      borderRadius: BorderRadius.circular(
                        AppMetrics.radiusCard,
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(AppMetrics.spaceMd),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.favorite_outline,
                            size: AppMetrics.iconLg,
                            color: AppTokens.success,
                          ),
                          const SizedBox(width: AppMetrics.spaceMd),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  l10n.uploadsThankYouTitle,
                                  style: textTheme.labelLarge?.copyWith(
                                    color: AppTokens.success,
                                  ),
                                ),
                                const SizedBox(height: AppMetrics.spaceXxs),
                                Text(
                                  l10n.uploadsThankYouBody,
                                  style: textTheme.bodySmall?.copyWith(
                                    color: AppTokens.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppMetrics.spaceXl),

        const _WorldNetworkCard(),
      ],
    );
  }

  // [onlyCopy]: there is no copy in the save folder, and removing the file
  // from the list deletes it from the disk.
  Future<bool> _confirmRemoveCompleted(
    BuildContext context, {
    required bool onlyCopy,
  }) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          onlyCopy ? l10n.removeOnlyCopyTitle : l10n.removeCompletedTitle,
        ),
        content: Text(
          onlyCopy ? l10n.removeOnlyCopyBody : l10n.removeCompletedBody,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.removeCompletedKeep),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              onlyCopy
                  ? l10n.removeOnlyCopyConfirm
                  : l10n.removeCompletedConfirm,
            ),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Future<bool> _confirmCancel(BuildContext context, String fileName) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.cancelDownloadTitle),
        content: Text(l10n.cancelDownloadBody(fileName)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancelDownloadKeep),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.cancelDownloadConfirm),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }
}

/// The finished files split by type, in the order of [SearchResultFileType];
/// only the types that have at least one file.
List<(SearchResultFileType, List<DownloadItem>)> _groupsByType(
  List<DownloadItem> items,
) => [
  for (final type in SearchResultFileType.values)
    if (items.where((item) => fileTypeOfName(item.name) == type).toList()
        case final group when group.isNotEmpty)
      (type, group),
];

String _completedGroupLabel(AppLocalizations l10n, SearchResultFileType type) =>
    switch (type) {
      SearchResultFileType.video => l10n.completedGroupVideo,
      SearchResultFileType.audio => l10n.completedGroupAudio,
      SearchResultFileType.picture => l10n.completedGroupPicture,
      SearchResultFileType.document => l10n.completedGroupText,
      SearchResultFileType.program => l10n.completedGroupProgram,
      SearchResultFileType.archive => l10n.completedGroupArchive,
      SearchResultFileType.discImage => l10n.completedGroupDiscImage,
      SearchResultFileType.other => l10n.completedGroupOther,
    };

class _CompletedGroupHeader extends StatelessWidget {
  const _CompletedGroupHeader({required this.fileType, required this.count});

  final SearchResultFileType fileType;
  final int count;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      children: [
        FileTypeIcon(fileType: fileType),
        const SizedBox(width: AppMetrics.spaceMd),
        Expanded(
          child: Text(
            _completedGroupLabel(context.l10n, fileType),
            style: textTheme.titleSmall,
          ),
        ),
        const SizedBox(width: AppMetrics.spaceXs),
        Pill(
          color: AppTokens.surfaceAlt,
          child: Text(
            context.l10n.itemCount(count),
            style: textTheme.labelSmall?.copyWith(
              color: AppTokens.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}

class _SegmentButton extends StatelessWidget {
  const _SegmentButton({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return TapArea(
      borderRadius: BorderRadius.circular(AppMetrics.radiusChip),
      onTap: onTap,
      // `Ink`: a `DecoratedBox` would cover the ink (see [TapArea]).
      child: Ink(
        decoration: BoxDecoration(
          color: selected ? AppTokens.surface : AppTokens.transparent,
          borderRadius: BorderRadius.circular(AppMetrics.radiusChip),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            vertical: AppMetrics.spaceSm,
            horizontal: AppMetrics.spaceMd,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelLarge?.copyWith(
                    color: selected
                        ? AppTokens.primaryDeep
                        : AppTokens.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: AppMetrics.spaceXs),
              Pill(
                color: selected ? AppTokens.primary : AppTokens.surfaceAlt,
                child: Text(
                  count,
                  style: textTheme.labelSmall?.copyWith(
                    color: selected
                        ? AppTokens.onPrimary
                        : AppTokens.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DownloadTransferCard extends HookWidget {
  const _DownloadTransferCard({
    required this.item,
    required this.canOpen,
    required this.opensInPlace,
    required this.exportPhase,
    required this.lifecycle,
    required this.minFreeLabel,
    required this.onOpen,
    required this.onShowInFolder,
    required this.onTogglePause,
    required this.onRemove,
    required this.onRefresh,
    this.onPreview,
    super.key,
  });

  final DownloadItem item;
  final bool canOpen;

  /// The desktop: no copies, the finished file is opened and shown where it
  /// is.
  final bool opensInPlace;
  final FileExportPhase exportPhase;
  final EngineLifecycle lifecycle;
  final String? minFreeLabel;
  final VoidCallback onOpen;
  final VoidCallback onShowInFolder;
  final VoidCallback onTogglePause;
  final Future<void> Function() onRemove;
  final VoidCallback onRefresh;

  /// Opens the preview; `null` when the file cannot be watched yet.
  final VoidCallback? onPreview;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    // With the engine stopped the last read is old: «arriving» would be
    // false, and pause and cancel would be talking to nobody.
    final engineHeld = lifecycle.isHeld;
    final isReceiving = isReceivingNow(item, lifecycle);
    // An action that ends here. Disabled during the wait: the second tap
    // found the row already removed, and the `404` became an on-screen error.
    final removing = useState(false);
    Future<void> remove() async {
      removing.value = true;
      try {
        await onRemove();
      } finally {
        if (context.mounted) removing.value = false;
      }
    }

    final showsRemove = offersRemove(
      item,
      lifecycle,
      exportPhase,
      inPlace: opensInPlace,
    );

    return Container(
      decoration: AppTheme.cardSurface,
      padding: const EdgeInsets.all(AppMetrics.spaceLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FileTypeIcon(fileType: fileTypeOfName(item.name)),
              const SizedBox(width: AppMetrics.spaceMd),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      style: textTheme.titleSmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: AppMetrics.spaceXxs),
                    Text(
                      l10n.downloadProgressLine(
                        sizeLabel(l10n, item.completedBytes),
                        sizeLabel(l10n, item.sizeBytes),
                        item.progressPercent / 100,
                      ),
                      style: textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              // The mockup's round buttons (`w-9 h-9 rounded-full
              // bg-surface-container`), in the 48 tap area.
              if (offersTogglePause(item, lifecycle))
                RoundIconButton(
                  tooltip: item.canResume
                      ? l10n.actionResume
                      : l10n.actionPause,
                  icon: item.canResume ? Icons.play_arrow : Icons.pause,
                  // While cancelling, a resume would reopen the data flow
                  // right before the DELETE: see cancelWriteDrainWait.
                  onPressed: removing.value ? null : onTogglePause,
                ),
              if (showsRemove)
                RoundIconButton(
                  tooltip: item.isCompleted
                      ? l10n.actionRemoveFromList
                      : l10n.actionCancelDownload,
                  icon: Icons.close,
                  foreground: AppTokens.textSecondary,
                  // The copy check reads the whole file: on a big one it
                  // takes a while.
                  busy: removing.value,
                  onPressed: remove,
                ),
            ],
          ),
          const SizedBox(height: AppMetrics.spaceSm),
          if (isReceiving)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  l10n.speedDown(speedLabel(l10n, item.speedBytesPerSecond)),
                  style: textTheme.labelMedium?.copyWith(
                    color: AppTokens.success,
                  ),
                ),
                // Without a measured time the row says only the speed.
                if (downloadPhraseOf(item) case final phrase?)
                  Flexible(
                    child: Text(
                      downloadPhraseText(l10n, phrase),
                      style: textTheme.bodySmall,
                      textAlign: TextAlign.end,
                    ),
                  ),
              ],
            )
          else if (engineHeld && !item.isCompleted)
            Text(
              lifecycle.phase == EngineRunPhase.waitingForWifi
                  ? l10n.downloadWaitingWifi
                  : l10n.downloadEngineStopped,
              style: textTheme.bodySmall,
            )
          else ...[
            ?_statusLine(context),
            if (item.status == DownloadStatus.erroneous)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: removing.value ? null : remove,
                  child: Text(l10n.actionCancelDownload),
                ),
              ),
            if (item.status == DownloadStatus.insufficientDisk)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: onTogglePause,
                  child: Text(l10n.actionResume),
                ),
              ),
            if (item.status == DownloadStatus.unknown)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: onRefresh,
                  child: Text(l10n.actionRefresh),
                ),
              ),
          ],
          if (onPreview case final preview? when !engineHeld)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: preview,
                icon: const Icon(
                  Icons.play_circle_outline,
                  size: AppMetrics.iconMd,
                ),
                label: Text(l10n.actionPreview),
              ),
            ),
          if (item.isCompleted &&
              (opensInPlace || exportPhase == FileExportPhase.exported)) ...[
            const SizedBox(height: AppMetrics.spaceSm),
            // As wide as their text, left-aligned and side by side: stretched
            // across the card they were huge in a wide window. The `Wrap`
            // moves the second to the next line where both do not fit, so
            // there is no need to ask which screen this is.
            Wrap(
              spacing: AppMetrics.spaceSm,
              runSpacing: AppMetrics.spaceXs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (canOpen)
                  FilledButton.icon(
                    onPressed: onOpen,
                    icon: const Icon(
                      Icons.open_in_new,
                      size: AppMetrics.iconMd,
                    ),
                    label: Text(l10n.actionOpenFile),
                  )
                else
                  // No button on a program or an installer: fake films too
                  // arrive from a P2P network, and a tap must not be enough.
                  Text(l10n.openNotAllowed, style: textTheme.bodySmall),
                if (opensInPlace)
                  TextButton.icon(
                    onPressed: onShowInFolder,
                    icon: const Icon(
                      Icons.folder_open_outlined,
                      size: AppMetrics.iconMd,
                    ),
                    label: Text(l10n.actionShowInFolder),
                  ),
              ],
            ),
          ],
          const SizedBox(height: AppMetrics.spaceSm),
          DownloadProgressBar(
            value: item.progressPercent / 100,
            fill: item.isCompleted
                ? DownloadProgressFill.done
                : isReceiving
                ? DownloadProgressFill.receiving
                : DownloadProgressFill.idle,
          ),
        ],
      ),
    );
  }

  // `downloadPhraseOf` decides the sentence; here only the colour, and the
  // `switch` without `default` forces a choice for a case added tomorrow too.
  // `null`: an active download without a remaining time says nothing.
  Widget? _statusLine(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final phrase = downloadPhraseOf(item, export: exportPhase);
    if (phrase == null) return null;
    final waitsForEngine = exportWaitsForEngine(phrase.kind, lifecycle);
    final color = switch (phrase.kind) {
      DownloadPhraseKind.finished ||
      DownloadPhraseKind.exportReady ||
      DownloadPhraseKind.saving => AppTokens.success,
      DownloadPhraseKind.paused ||
      DownloadPhraseKind.unreadable => AppTokens.warning,
      DownloadPhraseKind.broken ||
      DownloadPhraseKind.exportNoSpace ||
      DownloadPhraseKind.exportFailed ||
      DownloadPhraseKind.noSpace => AppTokens.danger,
      DownloadPhraseKind.exportPreparing ||
      DownloadPhraseKind.checking ||
      DownloadPhraseKind.preparing ||
      DownloadPhraseKind.remaining => AppTokens.textSecondary,
    };
    return Text(
      waitsForEngine
          ? context.l10n.exportWaitingEngine
          : downloadPhraseText(
              context.l10n,
              phrase,
              minFreeLabel: minFreeLabel,
            ),
      style: textTheme.bodySmall?.copyWith(color: color),
    );
  }
}

/// The total incoming or outgoing speed, with the arrow: the only part of the
/// card that changes at every read.
class _TotalSpeed extends ConsumerWidget {
  const _TotalSpeed({required this.upload, required this.color});

  final bool upload;
  final Color color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final status = ref.watch(engineStatusProvider).valueOrNull;
    // With no measurement a dash, not «0 KB/s».
    final speed = status == null
        ? l10n.valueUnknown
        : speedLabel(
            l10n,
            upload
                ? status.uploadSpeedBytesPerSecond
                : status.downloadSpeedBytesPerSecond,
          );
    return Text(
      upload ? l10n.speedUp(speed) : l10n.speedDown(speed),
      style: Theme.of(context).textTheme.titleMedium?.copyWith(color: color),
    );
  }
}

/// What is being sent to others, under the uploads card's title.
class _UploadsSubtitle extends ConsumerWidget {
  const _UploadsSubtitle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final speed = ref.watch(
      engineStatusProvider.select(
        (status) => status.valueOrNull?.uploadSpeedBytesPerSecond,
      ),
    );
    return Text(switch (speed) {
      null => l10n.valueUnknown,
      0 => l10n.uploadsIdle,
      final speed => l10n.uploadsSending(speedLabel(l10n, speed)),
    }, style: Theme.of(context).textTheme.bodySmall);
  }
}

/// The network statistics: files and people the daemon reports.
class _WorldNetworkCard extends ConsumerWidget {
  const _WorldNetworkCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    // With `select`: the whole state changes at every speed read.
    final (totalFiles, totalUsers) = ref.watch(
      engineStatusProvider.select(
        (status) =>
            (status.valueOrNull?.totalFiles, status.valueOrNull?.totalUsers),
      ),
    );
    final totalFilesLabel = _counterLabel(l10n, totalFiles);
    final totalUsersLabel = _counterLabel(l10n, totalUsers);

    return Container(
      decoration: AppTheme.cardSurface,
      padding: const EdgeInsets.all(AppMetrics.spaceLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.public_outlined,
                size: AppMetrics.iconLg,
                color: AppTokens.primary,
              ),
              const SizedBox(width: AppMetrics.spaceSm),
              Expanded(
                child: Text(
                  l10n.worldNetworkTitle,
                  style: textTheme.titleMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppMetrics.spaceMd),
          // The two boxes equally tall even when a label wraps: in a narrow
          // column «Persone collegate alla rete» takes two lines and «File
          // disponibili» one. The labels are not truncated: with the ellipsis
          // the longest could not be read.
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: DecoratedBox(
                    // Mockup: `p-3 rounded-lg bg-surface-container-low`.
                    decoration: AppTheme.insetSurface,
                    child: Padding(
                      padding: const EdgeInsets.all(AppMetrics.spaceMd),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.folder_open_outlined,
                                size: AppMetrics.iconSm,
                                color: AppTokens.primary,
                              ),
                              const SizedBox(width: AppMetrics.spaceXs),
                              Expanded(
                                child: Text(
                                  l10n.worldIndexedFilesLabel,
                                  style: textTheme.labelSmall,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppMetrics.spaceXs),
                          Text(
                            totalFilesLabel,
                            style: textTheme.headlineSmall?.copyWith(
                              color: AppTokens.primaryDeep,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: AppMetrics.spaceSm),
                Expanded(
                  child: DecoratedBox(
                    // Mockup: `p-3 rounded-lg bg-surface-container-low`.
                    decoration: AppTheme.insetSurface,
                    child: Padding(
                      padding: const EdgeInsets.all(AppMetrics.spaceMd),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.group_outlined,
                                size: AppMetrics.iconSm,
                                color: AppTokens.primary,
                              ),
                              const SizedBox(width: AppMetrics.spaceXs),
                              Expanded(
                                child: Text(
                                  l10n.worldConnectedUsersLabel,
                                  style: textTheme.labelSmall,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppMetrics.spaceXs),
                          Text(
                            totalUsersLabel,
                            style: textTheme.headlineSmall?.copyWith(
                              color: AppTokens.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // An absent counter is not zero: the network is down and there is no
  // measurement.
  String _counterLabel(AppLocalizations l10n, int? value) =>
      value == null ? l10n.valueUnknown : l10n.worldCounter(value);
}
