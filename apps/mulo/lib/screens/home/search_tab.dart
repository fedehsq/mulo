import 'package:amule_api/models.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../l10n/l10n.dart';
import '../../models/search_groups.dart';
import '../../providers/amule_providers.dart';
import '../../theme/app_metrics.dart';
import '../../theme/app_theme.dart';
import 'widgets/category_filter_chip.dart';
import 'widgets/engine_hold_banner.dart';
import '../../widgets/engine/engine_labels.dart';
import 'widgets/file_ready_offer.dart';
import '../../widgets/common/pill.dart';
import 'widgets/other_results_heading.dart';
import 'widgets/search_result_card.dart';
import 'widgets/series_card.dart';
import 'widgets/tap_area.dart';

/// Tab 1 ("Cerca File"): a unified search bar (keywords, or a pasted link),
/// category filters, results ordered by how many people have the file, a
/// banner on the filter and a note on what P2P entails.
class SearchTabView extends HookConsumerWidget {
  const SearchTabView({this.onOpenSettings, super.key});

  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    // With `select`: the whole state changes at every speed read, and the tab
    // was rebuilt with it once or more per second.
    final searchAllSupported = ref.watch(
      engineStatusProvider.select(
        (status) => status.valueOrNull?.searchAllSupported ?? false,
      ),
    );
    final search = ref.watch(searchControllerProvider);
    final engineHeld = ref.watch(engineLifecycleProvider).isHeld;
    final queryController = useTextEditingController();
    final selectedCategory = useState(SearchFileType.any);
    useListenable(queryController);
    final entries = ref.watch(searchEntriesProvider);
    // The series and versions opened, for the search they were opened in:
    // here and not in the card, which rebuilds at every read (every 2 s) and
    // leaves the list when scrolled; a new search starts all closed.
    final searchId = switch (search) {
      SearchShowing(:final session) => session.searchId,
      _ => null,
    };
    final opened = useState((searchId: searchId, keys: const <String>{}));
    final openKeys = opened.value.searchId == searchId
        ? opened.value.keys
        : const <String>{};
    void toggleOpen(String key) {
      final keys = {...openKeys};
      if (!keys.remove(key)) keys.add(key);
      opened.value = (searchId: searchId, keys: keys);
    }

    Future<void> runSearch(String text, SearchFileType category) => ref
        .read(searchControllerProvider.notifier)
        .submitSearch(
          text,
          scope: searchScopeFor(searchAllSupported: searchAllSupported),
          fileType: category,
        );

    Future<void> submitQuery() async {
      final text = queryController.text.trim();
      // The box at the top already says why: an attempt would end in an
      // error.
      if (text.isEmpty || engineHeld) return;
      if (isDownloadLink(text)) {
        // The field is emptied only once the outcome is known: a refused link
        // stays there, so whoever pasted it can see and fix it.
        String message;
        var accepted = false;
        try {
          await ref
              .read(downloadsControllerProvider.notifier)
              .startFromLink(text);
          queryController.clear();
          message = l10n.linkAccepted;
          accepted = true;
        } on EngineRejectedException {
          message = l10n.linkRejected;
        } on AmuleException catch (error) {
          message = actionErrorMessage(l10n, error);
        }
        if (!context.mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
        if (accepted) await offerFileReadyNotice(context, ref);
        return;
      }
      await runSearch(text, selectedCategory.value);
    }

    Future<void> selectCategory(SearchFileType category) async {
      selectedCategory.value = category;
      final text = queryController.text.trim();
      if (!engineHeld && text.isNotEmpty && !isDownloadLink(text)) {
        await runSearch(text, category);
      }
    }

    final searchField = DecoratedBox(
      decoration: const BoxDecoration(
        borderRadius: BorderRadius.all(Radius.circular(AppMetrics.radiusCard)),
        boxShadow: AppTheme.softShadow,
      ),
      child: SizedBox(
        height: AppMetrics.searchFieldHeight,
        child: TextField(
          controller: queryController,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => submitQuery(),
          style: textTheme.bodyMedium,
          textAlignVertical: TextAlignVertical.center,
          decoration: InputDecoration(
            hintText: l10n.searchHint,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: AppMetrics.spaceLg,
            ),
            prefixIcon: const Icon(
              Icons.search,
              size: AppMetrics.iconLg,
              color: AppTokens.primary,
            ),
            suffixIcon: queryController.text.isNotEmpty
                ? Padding(
                    padding: const EdgeInsets.only(right: AppMetrics.spaceXs),
                    child: Center(
                      widthFactor: 1,
                      child: _ClearSearchButton(
                        tooltip: l10n.actionClear,
                        onPressed: queryController.clear,
                      ),
                    ),
                  )
                : null,
          ),
        ),
      ),
    );

    return ListView(
      padding: const EdgeInsets.all(AppMetrics.spaceLg),
      children: [
        EngineHoldBanner(onOpenSettings: onOpenSettings),
        // The mockup's bar: solid background with no border, a light shadow,
        // a round «clear» button. A deviation from the mockup, which has no
        // «Cerca» button and submits from the keyboard: whoever does not know
        // the keyboard's key would be left with the text typed and nothing to
        // tap.
        Row(
          children: [
            Expanded(child: searchField),
            const SizedBox(width: AppMetrics.spaceSm),
            SizedBox(
              height: AppMetrics.searchFieldHeight,
              child: FilledButton(
                onPressed: engineHeld ? null : submitQuery,
                child: Text(l10n.tabSearch),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppMetrics.spaceMd),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              CategoryFilterChip(
                icon: Icons.apps,
                label: l10n.categoryAll,
                selected: selectedCategory.value == SearchFileType.any,
                onTap: () => selectCategory(SearchFileType.any),
              ),
              const SizedBox(width: AppMetrics.spaceSm),
              CategoryFilterChip(
                icon: Icons.menu_book_outlined,
                label: l10n.categoryDocuments,
                selected: selectedCategory.value == SearchFileType.document,
                onTap: () => selectCategory(SearchFileType.document),
              ),
              const SizedBox(width: AppMetrics.spaceSm),
              CategoryFilterChip(
                icon: Icons.movie_outlined,
                label: l10n.categoryVideo,
                selected: selectedCategory.value == SearchFileType.video,
                onTap: () => selectCategory(SearchFileType.video),
              ),
              const SizedBox(width: AppMetrics.spaceSm),
              CategoryFilterChip(
                icon: Icons.music_note_outlined,
                label: l10n.categoryAudio,
                selected: selectedCategory.value == SearchFileType.audio,
                onTap: () => selectCategory(SearchFileType.audio),
              ),
              const SizedBox(width: AppMetrics.spaceSm),
              CategoryFilterChip(
                icon: Icons.terminal,
                label: l10n.categorySoftware,
                selected: selectedCategory.value == SearchFileType.program,
                onTap: () => selectCategory(SearchFileType.program),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppMetrics.spaceLg),
        // Direct children of the list and not a column: they are up to a few
        // hundred cards, and this way only what is visible is built.
        // With the engine stopped a search can only fail, and that is not
        // news: the box at the top already says so.
        ...switch (search) {
          _ when engineHeld => _idleChildren(context),
          SearchIdle() => _idleChildren(context),
          SearchStarting() => [const _SearchSpinner()],
          SearchFailed(:final error) => [
            _SearchFailure(
              message: actionErrorMessage(l10n, error),
              actionLabel: l10n.actionRetry,
              onAction: () =>
                  ref.read(searchControllerProvider.notifier).retry(),
            ),
          ],
          SearchShowing(:final session, :final phase) => _sessionChildren(
            context,
            ref,
            session,
            phase,
            entries: entries,
            openKeys: openKeys,
            onToggle: toggleOpen,
          ),
        },
      ],
    );
  }

  List<Widget> _idleChildren(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    return [
      Container(
        decoration: AppTheme.cardSurface,
        padding: const EdgeInsets.all(AppMetrics.spaceXl),
        child: Column(
          children: [
            const Icon(
              Icons.manage_search,
              size: AppMetrics.iconXl,
              color: AppTokens.primary,
            ),
            const SizedBox(height: AppMetrics.spaceMd),
            Text(
              l10n.searchEmptyPrompt,
              style: textTheme.bodyLarge?.copyWith(
                color: AppTokens.textSecondary,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
      const SizedBox(height: AppMetrics.spaceMd),
      const _AntiFakeBanner(filteredCount: 0),
      const SizedBox(height: AppMetrics.spaceSm),
      const _PrivacyFooterNote(),
    ];
  }

  List<Widget> _sessionChildren(
    BuildContext context,
    WidgetRef ref,
    SearchSession session,
    SearchPhase phase, {
    required List<SearchEntry> entries,
    required Set<String> openKeys,
    required ValueChanged<String> onToggle,
  }) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final footer = <Widget>[
      if (phase == SearchPhase.closed) ...[
        const SizedBox(height: AppMetrics.spaceMd),
        _SearchFailure(
          message: l10n.searchClosedNote,
          actionLabel: l10n.actionSearchAgain,
          onAction: () => ref.read(searchControllerProvider.notifier).retry(),
        ),
      ],
      const SizedBox(height: AppMetrics.spaceMd),
      _AntiFakeBanner(filteredCount: session.filteredFakeCount),
      const SizedBox(height: AppMetrics.spaceSm),
      const _PrivacyFooterNote(),
    ];

    // Closed: the engine no longer has the result, and would refuse.
    Future<void> Function()? downloadOf(SearchResultItem item) =>
        phase == SearchPhase.closed
        ? null
        : () async {
            await ref.read(searchControllerProvider.notifier).download(item);
            if (context.mounted) {
              await offerFileReadyNotice(context, ref);
            }
          };

    if (session.results.isEmpty) {
      return [
        if (phase == SearchPhase.running)
          _SearchSpinner(label: l10n.searchInProgress(session.query))
        // Closed before a read: «no results» is not known.
        else if (phase == SearchPhase.finished)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppMetrics.spaceXl),
            child: Text(
              l10n.searchNoResults(session.query),
              style: textTheme.bodyLarge,
              textAlign: TextAlign.center,
            ),
          ),
        ...footer,
      ];
    }

    return [
      // Let it wrap, on a narrow phone, instead of running off the screen.
      Wrap(
        spacing: AppMetrics.spaceSm,
        runSpacing: AppMetrics.spaceXxs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(l10n.searchResultsFoundTitle, style: textTheme.labelLarge),
          Pill(
            color: AppTokens.surfaceHighest,
            child: Text(
              l10n.searchResultsReadyBadge(session.results.length),
              style: textTheme.labelSmall?.copyWith(color: AppTokens.primary),
            ),
          ),
          Text(
            l10n.searchSortMostAvailableFirst,
            style: textTheme.labelSmall?.copyWith(
              color: AppTokens.textSecondary,
            ),
          ),
        ],
      ),
      if (phase == SearchPhase.running) ...[
        const SizedBox(height: AppMetrics.spaceSm),
        Text(
          l10n.searchStillRunning,
          style: textTheme.bodySmall?.copyWith(color: AppTokens.textSecondary),
        ),
      ],
      const SizedBox(height: AppMetrics.spaceMd),
      for (final (index, entry) in entries.indexed) ...[
        if (index > 0) const SizedBox(height: AppMetrics.spaceMd),
        switch (entry) {
          SingleResult(:final item) => SearchResultCard(
            // By hash: the results reorder as sources arrive, and the
            // button's state used to follow the position.
            key: ValueKey(item.hash),
            item: item,
            onDownload: downloadOf(item),
          ),
          OtherResultsDivider() => const OtherResultsHeading(),
          final SeriesGroup series => SeriesCard(
            key: ValueKey(series.key),
            series: series,
            searchRunning: phase == SearchPhase.running,
            openKeys: openKeys,
            onToggle: onToggle,
            onDownloadOf: downloadOf,
            // Closed: the engine no longer has the results, as for a file.
            onDownloadSeason: phase == SearchPhase.closed
                ? null
                : (items) => ref
                      .read(searchControllerProvider.notifier)
                      .downloadSeason(items),
            seasonSpaceMissing: (items) => ref
                .read(searchControllerProvider.notifier)
                .missingSpaceForSeason(items),
          ),
        },
      ],
      ...footer,
    ];
  }
}

class _SearchSpinner extends StatelessWidget {
  const _SearchSpinner({this.label});

  final String? label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppMetrics.spaceXxl),
      child: Column(
        children: [
          const CircularProgressIndicator(
            strokeWidth: AppMetrics.borderWidthStrong,
          ),
          if (label case final text?) ...[
            const SizedBox(height: AppMetrics.spaceMd),
            Text(
              text,
              style: Theme.of(context).textTheme.bodyLarge,
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }
}

class _SearchFailure extends StatelessWidget {
  const _SearchFailure({
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppMetrics.spaceXl),
      child: Column(
        children: [
          Text(
            message,
            style: Theme.of(context).textTheme.bodyLarge,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppMetrics.spaceMd),
          OutlinedButton(onPressed: onAction, child: Text(actionLabel)),
        ],
      ),
    );
  }
}

class _ClearSearchButton extends StatelessWidget {
  const _ClearSearchButton({required this.tooltip, required this.onPressed});

  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    // The mockup's circle is 32; the tap area around it is not.
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        excludeSemantics: true,
        child: TapArea(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          // `Ink`: a `Container` would cover the ink (see [TapArea]).
          child: Ink(
            width: AppMetrics.clearButtonSize,
            height: AppMetrics.clearButtonSize,
            decoration: const BoxDecoration(
              color: AppTokens.surfaceHighest,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.close,
              size: AppMetrics.iconSm,
              color: AppTokens.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _AntiFakeBanner extends StatelessWidget {
  const _AntiFakeBanner({required this.filteredCount});

  final int filteredCount;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppTokens.primarySoft,
        borderRadius: BorderRadius.circular(AppMetrics.radiusCard),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppMetrics.spaceMd),
        child: Row(
          children: [
            const Icon(
              Icons.filter_alt_outlined,
              size: AppMetrics.iconMd,
              color: AppTokens.primary,
            ),
            const SizedBox(width: AppMetrics.spaceSm),
            Expanded(
              child: Text(
                l10n.searchAntiFakeBanner(filteredCount),
                style: textTheme.bodySmall?.copyWith(
                  color: AppTokens.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PrivacyFooterNote extends StatelessWidget {
  const _PrivacyFooterNote();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final lead = l10n.privacyFooterLead;
    final body = l10n.privacyFooterBody;

    return DecoratedBox(
      decoration: const BoxDecoration(
        color: AppTokens.surfaceLow,
        borderRadius: BorderRadius.all(Radius.circular(AppMetrics.radiusCard)),
        boxShadow: AppTheme.softShadow,
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppMetrics.spaceMd),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: AppMetrics.logoSize,
              height: AppMetrics.logoSize,
              decoration: const BoxDecoration(
                color: AppTokens.primarySoft,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.info_outline,
                size: AppMetrics.iconSm,
                color: AppTokens.primary,
              ),
            ),
            const SizedBox(width: AppMetrics.spaceSm),
            // `Text.rich` and not `RichText`: the latter ignores the text
            // size chosen in the phone's settings.
            Expanded(
              child: Text.rich(
                _leadSpan(
                  l10n.privacyFooter(lead, body),
                  lead,
                  textTheme.labelSmall?.copyWith(color: AppTokens.primary),
                ),
                style: textTheme.bodySmall?.copyWith(
                  color: AppTokens.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The whole sentence, with [lead] highlighted where it really is: the order
/// of and the space between the two parts are the translation's to decide,
/// not whoever splits it.
TextSpan _leadSpan(String sentence, String lead, TextStyle? leadStyle) {
  final start = sentence.indexOf(lead);
  if (start < 0) return TextSpan(text: sentence);
  final end = start + lead.length;
  return TextSpan(
    children: [
      if (start > 0) TextSpan(text: sentence.substring(0, start)),
      TextSpan(text: lead, style: leadStyle),
      if (end < sentence.length) TextSpan(text: sentence.substring(end)),
    ],
  );
}
