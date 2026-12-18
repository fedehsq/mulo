import 'package:amule_api/models.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../../l10n/l10n.dart';
import '../../../models/download_button_state.dart';
import '../../../models/link_list.dart';
import '../../../providers/amule_providers.dart';
import '../../../theme/app_metrics.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/common/pill.dart';
import '../../../widgets/engine/engine_labels.dart';
import 'download_action_button.dart';
import 'file_type_icon.dart';

/// The card of a search result that is not part of a series.
class SearchResultCard extends StatelessWidget {
  const SearchResultCard({
    required this.item,
    required this.onDownload,
    super.key,
  });

  final SearchResultItem item;
  final Future<void> Function()? onDownload;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      decoration: AppTheme.cardSurface,
      padding: const EdgeInsets.all(AppMetrics.spaceLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FileTypeIcon(fileType: item.fileType),
              const SizedBox(width: AppMetrics.spaceMd),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Pill(
                      color: AppTokens.surfaceHighest,
                      child: Text(
                        resultTypeLabel(l10n, item),
                        style: textTheme.labelSmall?.copyWith(
                          color: AppTokens.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppMetrics.spaceXxs),
                    Text(
                      humanizedTitleOf(item.name),
                      style: textTheme.titleSmall,
                    ),
                    // The full name only if it says something the title does
                    // not: otherwise it is the same row written twice.
                    if (fileNameAddsToTitle(item.name)) ...[
                      const SizedBox(height: AppMetrics.spaceXxs),
                      Text(
                        item.name,
                        style: textTheme.labelSmall?.copyWith(
                          color: AppTokens.textMuted,
                        ),
                      ),
                    ],
                    // It weighs a few KB and has many sources: without this
                    // row it would look like the file to take.
                    if (isLinkList(item.name)) ...[
                      const SizedBox(height: AppMetrics.spaceXxs),
                      Text(
                        l10n.linkListExplanation,
                        style: textTheme.labelSmall?.copyWith(
                          color: AppTokens.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppMetrics.spaceMd),
          AvailabilityStrip(availability: availabilityOf(item)),
          const SizedBox(height: AppMetrics.spaceMd),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                sizeLabel(l10n, item.sizeBytes),
                style: textTheme.titleSmall,
              ),
              ResultDownloadButton(item: item, onDownload: onDownload),
            ],
          ),
        ],
      ),
    );
  }
}

/// A result's Download button, with the state read from the engine.
class ResultDownloadButton extends ConsumerWidget {
  const ResultDownloadButton({
    required this.item,
    required this.onDownload,
    super.key,
  });

  final SearchResultItem item;
  final Future<void> Function()? onDownload;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The button's state, with `select`, card by card: the downloads list
    // changes at every speed read, the button almost never.
    final requested = ref.watch(requestedDownloadsProvider);
    final serverState = ref.watch(
      downloadsControllerProvider.select(
        (downloads) =>
            downloadButtonStateFor(item, downloads.valueOrNull, requested),
      ),
    );
    return DownloadActionButton(
      serverState: serverState,
      onDownload: onDownload,
    );
  }
}

/// How available a file is, in the box under the title.
///
/// A label and nothing more: a percentage here would be a measurement nobody
/// made. The box is the mockup's
/// (`bg-surface-container-low p-2.5 rounded-lg`).
class AvailabilityStrip extends StatelessWidget {
  const AvailabilityStrip({required this.availability, super.key});

  final ResultAvailability availability;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: AppTheme.insetSurface,
      padding: const EdgeInsets.all(AppMetrics.spaceSm),
      child: Row(
        children: [
          AvailabilityDot(availability: availability),
          const SizedBox(width: AppMetrics.spaceXs),
          Expanded(
            child: Text(
              availabilityLabel(context.l10n, availability),
              style: Theme.of(context).textTheme.labelMedium,
            ),
          ),
        ],
      ),
    );
  }
}

/// The availability's coloured dot.
class AvailabilityDot extends StatelessWidget {
  const AvailabilityDot({required this.availability, super.key});

  final ResultAvailability availability;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: AppMetrics.statusDotSize,
      height: AppMetrics.statusDotSize,
      decoration: BoxDecoration(
        color: switch (availability) {
          ResultAvailability.none => AppTokens.danger,
          ResultAvailability.high => AppTokens.successBright,
          ResultAvailability.good => AppTokens.accent,
          ResultAvailability.low => AppTokens.warning,
        },
        borderRadius: BorderRadius.circular(AppMetrics.radiusPill),
      ),
    );
  }
}

String availabilityLabel(
  AppLocalizations l10n,
  ResultAvailability availability,
) => switch (availability) {
  ResultAvailability.none => l10n.availabilityNone,
  ResultAvailability.high => l10n.availabilityHigh,
  ResultAvailability.good => l10n.availabilityGood,
  ResultAvailability.low => l10n.availabilityLow,
};
