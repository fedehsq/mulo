import 'package:material_ui/material_ui.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../l10n/l10n.dart';
import '../../models/network_status.dart';
import '../../providers/amule_providers.dart';
import '../../router/args/technical_details_result.dart';
import '../../router/routes.dart';
import '../../theme/app_metrics.dart';
import '../../theme/app_theme.dart';
import 'downloads_tab.dart';
import 'phones_tab.dart';
import 'search_tab.dart';
import 'settings_tab.dart';
import '../../widgets/engine/engine_labels.dart';
import '../../widgets/engine/network_status_pill.dart';
import 'widgets/brand_wordmark.dart';
import 'widgets/lan_playback_banner.dart';
import 'widgets/tap_area.dart';

/// The application's main shell: a header with the status light and live
/// speeds, a body of 3 tabs (`Cerca`, `Download`, `Impostazioni`), 4 where
/// this device acts as a home sharing client (`Sul telefono`, before the
/// settings). The header pill opens the technical details.
class HomeScreen extends HookConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    // Only what is drawn here, with `select`: the state and the list change
    // at every speed read, once or more per second, and watching them whole
    // rebuilt every tab with them. The speeds are read by the header, in a
    // widget of its own.
    final activeDownloadsCount = ref.watch(
      downloadsControllerProvider.select(
        (downloads) =>
            downloads.valueOrNull?.where((d) => !d.isCompleted).length ?? 0,
      ),
    );
    final selectedTab = useState(0);
    // `bootstrap()` decides it once: the tabs do not change while being
    // looked at.
    final phonesTab = ref.watch(phoneClientAvailableProvider);
    final settingsTabIndex = phonesTab ? 3 : 2;

    void openSettings() => selectedTab.value = settingsTabIndex;

    Future<void> openTechnicalDetails() async {
      final result = await context.push<TechnicalDetailsResult>(
        Routes.technicalDetails,
      );
      if (result == TechnicalDetailsResult.openWifiSwitch && context.mounted) {
        openSettings();
      }
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _StitchTopHeader(onOpenTechnicalDetails: openTechnicalDetails),
            // Above the tabs: whoever plays a phone's file is visible from
            // each of them, and «Interrompi» is one tap away.
            const LanPlaybackBanner(),
            Expanded(
              child: IndexedStack(
                index: selectedTab.value,
                children: [
                  SearchTabView(onOpenSettings: openSettings),
                  DownloadsTabView(onOpenSettings: openSettings),
                  if (phonesTab) const PhonesTabView(),
                  SettingsTabView(onOpenTechnicalDetails: openTechnicalDetails),
                ],
              ),
            ),
          ],
        ),
      ),
      // The mockup's bar: the screen's background, a shadow facing up and no
      // pill under the active icon (see the theme).
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          color: AppTokens.background,
          boxShadow: AppTheme.softShadowUp,
        ),
        child: NavigationBar(
          selectedIndex: selectedTab.value,
          onDestinationSelected: (index) {
            selectedTab.value = index;
            // Whoever enters the tab wants what is there now. The outcome is
            // read from the list itself, which knows how to show its own error.
            if (index == _downloadsTabIndex) {
              ref.read(downloadsControllerProvider.notifier).refresh();
            }
            // The settings can be changed by someone other than the app too
            // (amuleapi's web interface): the re-read keeps the previous ones
            // on screen until the new ones arrive.
            if (index == settingsTabIndex) {
              ref.read(enginePreferencesControllerProvider.notifier).retry();
            }
          },
          destinations: [
            NavigationDestination(
              icon: const Icon(Icons.search),
              label: l10n.tabSearch,
            ),
            NavigationDestination(
              icon: Badge(
                isLabelVisible: activeDownloadsCount > 0,
                label: Text(l10n.itemCount(activeDownloadsCount)),
                child: const Icon(Icons.download_outlined),
              ),
              label: l10n.tabDownloads,
            ),
            if (phonesTab)
              NavigationDestination(
                icon: const Icon(Icons.smartphone_outlined),
                label: l10n.tabPhones,
              ),
            NavigationDestination(
              icon: const Icon(Icons.tune),
              label: l10n.tabSettings,
            ),
          ],
        ),
      ),
    );
  }
}

const int _downloadsTabIndex = 1;

class _StitchTopHeader extends StatelessWidget {
  const _StitchTopHeader({required this.onOpenTechnicalDetails});

  final VoidCallback onOpenTechnicalDetails;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return DecoratedBox(
      decoration: const BoxDecoration(
        color: AppTokens.background,
        boxShadow: AppTheme.softShadow,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppMetrics.spaceLg,
          vertical: AppMetrics.spaceSm,
        ),
        // A single row: the name with the speeds below it, and the pill at
        // the far right, vertically centred. The former second row took space
        // from the body to repeat the tab name already in the bar.
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(AppMetrics.radiusSmall),
              child: Image.asset(
                'assets/images/mulo_logo.png',
                width: AppMetrics.logoSize,
                height: AppMetrics.logoSize,
                fit: BoxFit.contain,
              ),
            ),
            const SizedBox(width: AppMetrics.spaceSm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  BrandWordmark(style: textTheme.titleLarge),
                  const _HeaderSpeeds(),
                ],
              ),
            ),
            // Flexible: with enlarged text the sentence must be cut, not push
            // the header off screen. But the Flexible reserves half the row
            // and puts the pill at its start, i.e. mid-header in a wide
            // window: the Align brings it to the right edge.
            Flexible(
              child: Align(
                alignment: Alignment.centerRight,
                child: _HeaderStatusPill(onTap: onOpenTechnicalDetails),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The speeds in the header: the only part that changes at every read, and
/// so the only one rebuilt at that pace.
class _HeaderSpeeds extends ConsumerWidget {
  const _HeaderSpeeds();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final status = ref.watch(engineStatusProvider).valueOrNull;
    // With no measurement a dash, not «0 KB/s».
    final downLabel = status == null
        ? l10n.valueUnknown
        : speedLabel(l10n, status.downloadSpeedBytesPerSecond);
    final upLabel = status == null
        ? l10n.valueUnknown
        : speedLabel(l10n, status.uploadSpeedBytesPerSecond);

    // A single text, with the arrows inside: under the name the space is what
    // is left beside the pill, and with enlarged text the row must be able to
    // wrap instead of overflowing.
    return Text.rich(
      TextSpan(
        children: [
          const WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Icon(
              Icons.arrow_downward,
              size: AppMetrics.iconSm,
              color: AppTokens.accent,
            ),
          ),
          const WidgetSpan(child: SizedBox(width: AppMetrics.spaceXxs)),
          TextSpan(text: downLabel),
          const WidgetSpan(child: SizedBox(width: AppMetrics.spaceMd)),
          const WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Icon(
              Icons.arrow_upward,
              size: AppMetrics.iconSm,
              color: AppTokens.primaryDeep,
            ),
          ),
          const WidgetSpan(child: SizedBox(width: AppMetrics.spaceXxs)),
          TextSpan(text: upLabel),
        ],
      ),
      style: textTheme.labelSmall?.copyWith(color: AppTokens.textPrimary),
    );
  }
}

class _HeaderStatusPill extends ConsumerWidget {
  const _HeaderStatusPill({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lifecycle = ref.watch(engineLifecycleProvider);
    // The `select`: it changes rarely, while the state changes at every read.
    final status = ref.watch(
      engineStatusProvider.select((value) => networkStatusOf(lifecycle, value)),
    );

    return TapArea(
      borderRadius: BorderRadius.circular(AppMetrics.radiusPill),
      onTap: onTap,
      child: NetworkStatusPill(status: status, compact: true, tappable: true),
    );
  }
}
