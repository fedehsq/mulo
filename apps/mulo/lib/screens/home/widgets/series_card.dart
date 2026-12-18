import 'package:amule_api/models.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../../l10n/l10n.dart';
import '../../../models/download_button_state.dart';
import '../../../models/search_groups.dart';
import '../../../providers/amule_providers.dart';
import '../../../theme/app_metrics.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/engine/engine_labels.dart';
import 'file_ready_offer.dart';
import 'file_type_icon.dart';
import 'search_result_card.dart';

/// A series' card among the results: closed it shows the title and how many
/// episodes and seasons were found; open, the seasons with one episode per
/// row and, on request, the other versions of each episode
/// (docs/plans/series_grouping.md, *UI*). Every file of the series, in every
/// language: no rule on languages (docs/plans/series_grouping_v2.md,
/// *Revised 2026-11-18*).
///
/// What is open is held not by the card but by whoever draws it, in
/// [openKeys]: the card rebuilds at every read of the search and can scroll
/// off screen, and what the person opened must stay open. The open keys are
/// [SeriesGroup.key] for the series and one per episode, composed
/// here.
class SeriesCard extends StatelessWidget {
  const SeriesCard({
    required this.series,
    required this.searchRunning,
    required this.openKeys,
    required this.onToggle,
    required this.onDownloadOf,
    required this.onDownloadSeason,
    required this.seasonSpaceMissing,
    super.key,
  });

  final SeriesGroup series;

  /// Whether the search is still searching: then the counts are «found so
  /// far», not a total. Without it, the card went from «55 episodi · 8
  /// stagioni» to «43 · 7» while the results arrived, and looked wrong.
  final bool searchRunning;

  final Set<String> openKeys;
  final ValueChanged<String> onToggle;

  /// The action of a file's Download button; `null` if it can no longer be
  /// downloaded.
  final Future<void> Function()? Function(SearchResultItem item) onDownloadOf;

  /// Starts a season's files together; `null` if the search can no longer
  /// be downloaded.
  final Future<SearchDownloadsOutcome> Function(List<SearchResultItem> items)?
  onDownloadSeason;

  /// The space missing for a season's files, asked before the confirmation;
  /// `null` if they fit or if it is not known.
  final Future<int?> Function(List<SearchResultItem> items) seasonSpaceMissing;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final expanded = openKeys.contains(series.key);
    final toggleLabel = expanded ? l10n.seriesCollapse : l10n.seriesExpand;

    return Container(
      decoration: AppTheme.cardSurface,
      padding: const EdgeInsets.all(AppMetrics.spaceLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: expanded,
            // A transparent Material of its own: without it, the ink paints
            // on the page's, under the card's background, and the tap cannot
            // be seen (see `TapArea`).
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: BorderRadius.circular(AppMetrics.radiusChip),
                onTap: () => onToggle(series.key),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const FileTypeIcon(fileType: SearchResultFileType.video),
                    const SizedBox(width: AppMetrics.spaceMd),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(series.title, style: textTheme.titleSmall),
                          const SizedBox(height: AppMetrics.spaceXxs),
                          Text(
                            _summaryOf(l10n, series, running: searchRunning),
                            style: textTheme.labelSmall?.copyWith(
                              color: AppTokens.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppMetrics.spaceSm),
                    SizedBox.square(
                      dimension: AppMetrics.minTapTarget,
                      child: Tooltip(
                        message: toggleLabel,
                        child: Icon(
                          expanded ? Icons.expand_less : Icons.expand_more,
                          size: AppMetrics.iconLg,
                          color: AppTokens.primary,
                          semanticLabel: toggleLabel,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: AppMetrics.spaceMd),
          AvailabilityStrip(availability: series.bestAvailability),
          if (expanded)
            for (final season in series.seasons) ...[
              const SizedBox(height: AppMetrics.spaceLg),
              Row(
                children: [
                  Expanded(
                    child: Text(switch (season.season) {
                      null => l10n.episodesWithoutSeason,
                      0 => l10n.seasonSpecials,
                      final number => l10n.seasonTitle(number),
                    }, style: textTheme.labelLarge),
                  ),
                  _SeasonDownloadAction(
                    // Per season: the button's wait stays with its season
                    // when another one arrives first.
                    key: ValueKey('${series.key}#season${season.season}'),
                    seriesKey: series.key,
                    season: season.season,
                    onDownloadSeason: onDownloadSeason,
                    spaceMissing: seasonSpaceMissing,
                  ),
                ],
              ),
              for (final episode in season.episodes) ...[
                const SizedBox(height: AppMetrics.spaceSm),
                _EpisodeEntry(
                  // Per episode: the rows rebuild at every read.
                  key: ValueKey(_episodeKey(series, episode)),
                  episode: episode,
                  variantsOpen: openKeys.contains(_episodeKey(series, episode)),
                  onToggleVariants: () =>
                      onToggle(_episodeKey(series, episode)),
                  onDownloadOf: onDownloadOf,
                ),
              ],
            ],
        ],
      ),
    );
  }
}

/// «Scarica N episodi»: one file for each episode not yet had, after a
/// confirmation with how many they are and how much they weigh
/// (docs/plans/series_grouping.md, *«Download the season»*). Absent when
/// nothing is left to download.
class _SeasonDownloadAction extends HookConsumerWidget {
  const _SeasonDownloadAction({
    required this.seriesKey,
    required this.season,
    required this.onDownloadSeason,
    required this.spaceMissing,
    super.key,
  });

  final String seriesKey;
  final int? season;
  final Future<SearchDownloadsOutcome> Function(List<SearchResultItem> items)?
  onDownloadSeason;
  final Future<int?> Function(List<SearchResultItem> items) spaceMissing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final files = ref.watch(seasonDownloadsProvider(seriesKey, season));
    final sending = useState(false);
    // While it starts it stays, even if the episodes already accepted empty it.
    if (files.isEmpty && !sending.value) return const SizedBox.shrink();

    Future<void> download(
      Future<SearchDownloadsOutcome> Function(List<SearchResultItem>) start,
    ) async {
      void tell(String message) => ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));

      // The space before the confirmation: whoever said «Scarica» must not be
      // told right after that they do not fit.
      sending.value = true;
      int? missing;
      try {
        missing = await spaceMissing(files);
      } finally {
        if (context.mounted) sending.value = false;
      }
      if (!context.mounted) return;
      if (missing != null) {
        tell(l10n.seasonDoesNotFit(sizeLabel(l10n, missing)));
        return;
      }
      final total = files.fold(0, (sum, item) => sum + item.sizeBytes);
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(
            l10n.seasonDownloadConfirmTitle(
              files.length,
              sizeLabel(l10n, total),
            ),
          ),
          content: Text(l10n.seasonDownloadConfirmBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.seasonDownloadKeep),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.seasonDownloadConfirm),
            ),
          ],
        ),
      );
      if (confirmed != true || !context.mounted) return;
      sending.value = true;
      String message;
      var started = false;
      try {
        final outcome = await start(files);
        started = outcome.started.isNotEmpty;
        // A partial outcome is not undone: the refused ones keep their
        // button, and the sentence says how many started.
        if (outcome.failed.isEmpty) {
          message = l10n.seasonQueued(outcome.started.length);
        } else if (!started) {
          final error = outcome.failed.values.first;
          message = error is EngineRejectedException
              ? l10n.downloadStartFailed
              : actionErrorMessage(l10n, error);
        } else {
          message = l10n.seasonPartlyQueued(
            outcome.started.length,
            files.length,
          );
        }
      } on InsufficientSpaceException catch (error) {
        message = l10n.seasonDoesNotFit(sizeLabel(l10n, error.requiredBytes));
      } on AmuleException catch (error) {
        message = actionErrorMessage(l10n, error);
      } finally {
        if (context.mounted) sending.value = false;
      }
      if (!context.mounted) return;
      tell(message);
      if (started) await offerFileReadyNotice(context, ref);
    }

    final start = onDownloadSeason;
    return TextButton.icon(
      onPressed: start == null || sending.value ? null : () => download(start),
      icon: sending.value
          ? const SizedBox.square(
              dimension: AppMetrics.iconSm,
              child: CircularProgressIndicator(
                strokeWidth: AppMetrics.borderWidthStrong,
              ),
            )
          : const Icon(Icons.download_outlined, size: AppMetrics.iconSm),
      // How many it starts, not «the season»: the episodes found may be three
      // out of ten, and «Scarica la stagione» promised them all. Also while
      // starting, with the spinner instead of the icon: «Un attimo…» instead
      // of the number changed the width and flashed before the dialog, like
      // a file's button.
      label: Text(l10n.seasonDownloadCount(files.length)),
    );
  }
}

/// The key with which an episode keeps its other versions open.
String _episodeKey(SeriesGroup series, EpisodeGroup episode) =>
    '${series.key}#${episode.season}x${episode.first}-${episode.last}';

/// An episode: the row with the file that represents it and, in the same
/// box, the button that opens the other versions and their rows.
class _EpisodeEntry extends StatelessWidget {
  const _EpisodeEntry({
    required this.episode,
    required this.variantsOpen,
    required this.onToggleVariants,
    required this.onDownloadOf,
    super.key,
  });

  final EpisodeGroup episode;
  final bool variantsOpen;
  final VoidCallback onToggleVariants;
  final Future<void> Function()? Function(SearchResultItem item) onDownloadOf;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final representative = episode.representative;

    return Container(
      decoration: AppTheme.insetSurface,
      padding: const EdgeInsets.all(AppMetrics.spaceSm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(switch (episode) {
                      // Episode 0: a recap or a special.
                      EpisodeGroup(first: 0, last: 0) => l10n.episodeExtra,
                      EpisodeGroup(:final first, :final last)
                          when first == last =>
                        l10n.episodeTitle(first),
                      EpisodeGroup(:final first, :final last) =>
                        l10n.episodeRangeTitle(first, last),
                    }, style: textTheme.titleSmall),
                    const SizedBox(height: AppMetrics.spaceXxs),
                    _FileFacts(item: representative),
                    _OtherVersionTakenNote(episode: episode),
                    // Inside the episode's row: between one row and the next,
                    // aligned like an episode, it looked like part of the row
                    // below.
                    if (episode.variants.isNotEmpty)
                      TextButton(
                        onPressed: onToggleVariants,
                        // Without the button's margin, the text aligns with
                        // the title and the file name above.
                        style: TextButton.styleFrom(padding: EdgeInsets.zero),
                        child: Text(
                          variantsOpen
                              ? l10n.episodeVariantsHide
                              : l10n.episodeVariantsShow(
                                  episode.variants.length,
                                ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: AppMetrics.spaceSm),
              ResultDownloadButton(
                // By hash, like every file button: the state stays with the
                // file even if the rows rebuild.
                key: ValueKey(representative.hash),
                item: representative,
                onDownload: onDownloadOf(representative),
              ),
            ],
          ),
          // The other versions in the same box, without icon, type and
          // title: they were whole cards under the row, and looked like other
          // results (Galaxy, 2026-11-17). Each says only what sets it apart:
          // the file name, the availability, the size.
          if (variantsOpen)
            for (final variant in episode.variants) ...[
              const Divider(height: AppMetrics.spaceMd),
              Row(
                children: [
                  Expanded(child: _FileFacts(item: variant)),
                  const SizedBox(width: AppMetrics.spaceSm),
                  ResultDownloadButton(
                    key: ValueKey(variant.hash),
                    item: variant,
                    onDownload: onDownloadOf(variant),
                  ),
                ],
              ),
            ],
        ],
      ),
    );
  }
}

/// «Hai già un'altra versione», under the file that represents the episode,
/// when another version is queued, requested or downloaded: its button still
/// says «Scarica», because one may want this one too, but the person must
/// know the episode is already there. In the row, without opening the
/// versions or moving anything.
class _OtherVersionTakenNote extends ConsumerWidget {
  const _OtherVersionTakenNote({required this.episode});

  final EpisodeGroup episode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final requested = ref.watch(requestedDownloadsProvider);
    // With `select`, like the button: the list changes at every speed read,
    // the note almost never.
    final taken = ref.watch(
      downloadsControllerProvider.select(
        (downloads) =>
            otherVersionTaken(episode, downloads.valueOrNull, requested),
      ),
    );
    if (!taken) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppMetrics.spaceXxs),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.check_circle_outline,
            size: AppMetrics.iconSm,
            color: AppTokens.textSecondary,
          ),
          const SizedBox(width: AppMetrics.spaceXs),
          Flexible(
            child: Text(
              context.l10n.episodeOtherVersionTaken,
              style: Theme.of(
                context,
              ).textTheme.labelSmall?.copyWith(color: AppTokens.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

/// What sets apart a file of an episode: the name, as under a card's title
/// («Episodio 5» does not say which version is downloaded), the availability
/// and the size.
class _FileFacts extends StatelessWidget {
  const _FileFacts({required this.item});

  final SearchResultItem item;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final availability = availabilityOf(item);
    final secondary = textTheme.labelSmall?.copyWith(
      color: AppTokens.textSecondary,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          item.name,
          style: textTheme.labelSmall?.copyWith(color: AppTokens.textMuted),
        ),
        const SizedBox(height: AppMetrics.spaceXxs),
        Wrap(
          spacing: AppMetrics.spaceMd,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AvailabilityDot(availability: availability),
                const SizedBox(width: AppMetrics.spaceXs),
                Text(availabilityLabel(l10n, availability), style: secondary),
              ],
            ),
            Text(sizeLabel(l10n, item.sizeBytes), style: secondary),
          ],
        ),
      ],
    );
  }
}

/// The row under the title. While the search is searching, only «N episodi
/// trovati finora»: the counts grow at every read, and a «N episodi · M
/// stagioni» looks like a total. How many files, if the series has only
/// extras: «0 episodi» above a file to download looked like an error.
String _summaryOf(
  AppLocalizations l10n,
  SeriesGroup series, {
  required bool running,
}) {
  if (series.episodeCount == 0) return l10n.seriesFileCount(series.fileCount);
  if (running) return l10n.seriesEpisodeCountSoFar(series.episodeCount);
  final episodes = l10n.seriesEpisodeCount(series.episodeCount);
  return series.seasonCount == 0
      ? episodes
      : l10n.seriesSummary(
          episodes,
          l10n.seriesSeasonCount(series.seasonCount),
        );
}
