import 'package:amule_api/amule_api.dart';
import 'package:amule_api/testing.dart';
import 'package:alchemist/alchemist.dart';
import 'package:amule_engine/models.dart';
import 'package:amule_engine/testing.dart';
import 'package:amule_lan/models.dart';
import 'package:amule_player/amule_player.dart';
import 'package:amule_player/testing.dart';
import 'package:flutter_test/flutter_test.dart' show addTearDown;
import 'package:material_ui/material_ui.dart';
import 'package:mule/models/download_button_state.dart';
import 'package:mule/models/network_status.dart';
import 'package:mule/models/search_groups.dart';
import 'package:mule/providers/engine_gateway.dart';
import 'package:mule/providers/engine_sync_service.dart';
import 'package:mule/l10n/l10n.dart';
import 'package:mule/providers/amule_providers.dart';
import 'package:mule/providers/retry_policy.dart';
import 'package:mule/screens/home/widgets/category_filter_chip.dart';
import 'package:mule/screens/home/widgets/download_action_button.dart';
import 'package:mule/screens/home/widgets/download_progress_bar.dart';
import 'package:mule/screens/home/widgets/engine_hold_banner.dart';
import 'package:mule/screens/home/widgets/file_type_icon.dart';
import 'package:mule/screens/home/widgets/lan_playback_banner.dart';
import 'package:mule/screens/home/widgets/other_results_heading.dart';
import 'package:mule/screens/home/widgets/phone_card.dart';
import 'package:mule/screens/home/widgets/round_icon_button.dart';
import 'package:mule/screens/home/widgets/series_card.dart';
import 'package:mule/screens/pair_confirm/widgets/unknown_network_warning.dart';
import 'package:mule/screens/phone_files/widgets/phone_file_card.dart';
import 'package:mule/screens/phone_pairing/widgets/pairing_qr.dart';
import 'package:mule/screens/preview/widgets/preview_held_chip.dart';
import 'package:mule/widgets/player/preview_player_theme.dart';
import 'package:mule/screens/technical_details/widgets/quality_badge.dart';
import 'package:mule/screens/technical_details/widgets/server_tile.dart';
import 'package:mule/theme/app_metrics.dart';
import 'package:mule/theme/app_theme.dart';
import 'package:mule/widgets/common/pill.dart';
import 'package:mule/widgets/engine/network_status_pill.dart';
import 'package:mule/widgets/lan/pair_message.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../support/localization.dart';

/// The gallery: every token and every component, in every variant.
///
/// **A theme has to be looked at.** A wrong colour breaks no assertion —
/// Flutter draws it and moves on — and a component no screen uses yet shows
/// up in no other test. This is the only thing that shows them.
///
/// They are regenerated with `flutter test --update-goldens`, and **looked at
/// before committing them**: an image approved without opening it records a
/// defect as the expected result, and from then on the test defends it.
///
/// The rule that keeps it useful: a new component arrives here **with its
/// variants**, not with the one in use today. A gallery that shows only the
/// happy case shows nothing the app does not already show.
void main() {
  _goldenTest(
    'the theme colours',
    fileName: 'tokens_colors',
    builder: () => GoldenTestGroup(
      columns: 4,
      children: [
        for (final entry in _colors.entries)
          GoldenTestScenario(
            name: entry.key,
            child: _Swatch(color: entry.value),
          ),
      ],
    ),
  );

  _goldenTest(
    'the type scale',
    fileName: 'type_scale',
    builder: () => GoldenTestGroup(
      columns: 1,
      children: [
        for (final entry in _typeRoles.entries)
          GoldenTestScenario(
            name: entry.key,
            // The same text for every role on purpose: it is what makes the
            // line heights comparable at a glance.
            // Fixed width and wrapping text: at 40px `displayLarge` ran out of
            // the box and the last word was cut off, which is exactly the
            // line to judge. Better two lines than one truncated.
            child: SizedBox(
              width: 520,
              child: Builder(
                builder: (context) => Text(
                  // Real accents: it is on-screen text, and the accented
                  // glyphs are exactly the ones to look at.
                  'Ogni vecchio sguardo: perché è così, più o meno',
                  style: entry.value(Theme.of(context).textTheme),
                ),
              ),
            ),
          ),
      ],
    ),
  );

  _goldenTest(
    'the spacings',
    fileName: 'spacing_scale',
    builder: () => GoldenTestGroup(
      columns: 1,
      children: [
        for (final entry in _spaces.entries)
          GoldenTestScenario(
            name: entry.key,
            child: Container(
              width: entry.value,
              height: AppMetrics.spaceLg,
              color: AppTokens.primary,
            ),
          ),
      ],
    ),
  );

  _goldenTest(
    'the composed surfaces',
    fileName: 'composed_surfaces',
    builder: () => GoldenTestGroup(
      columns: 2,
      children: [
        GoldenTestScenario(
          name: 'cardSurface',
          child: Builder(
            builder: (context) => Container(
              width: 280,
              decoration: AppTheme.cardSurface,
              padding: const EdgeInsets.all(AppMetrics.spaceLg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Un titolo di card',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: AppMetrics.spaceXs),
                  Text(
                    'E la riga di metadati che gli sta sotto.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        ),
        GoldenTestScenario(
          name: 'insetSurface dentro una card',
          child: Builder(
            builder: (context) => Container(
              width: 280,
              decoration: AppTheme.cardSurface,
              padding: const EdgeInsets.all(AppMetrics.spaceLg),
              child: Container(
                decoration: AppTheme.insetSurface,
                padding: const EdgeInsets.all(AppMetrics.spaceSm),
                child: Text(
                  'Disponibilità alta',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ),
            ),
          ),
        ),
        GoldenTestScenario(
          name: 'progressGradient',
          child: Container(
            width: 280,
            height: AppMetrics.spaceLg,
            decoration: const BoxDecoration(
              gradient: AppTheme.progressGradient,
              borderRadius: BorderRadius.all(
                Radius.circular(AppMetrics.radiusPill),
              ),
            ),
          ),
        ),
        // The two shadows on a white surface, with air around them: they are
        // barely hinted, and without room they would not show at all.
        for (final (name, shadow) in [
          ('softShadow', AppTheme.softShadow),
          ('softShadowUp', AppTheme.softShadowUp),
        ])
          GoldenTestScenario(
            name: name,
            child: Padding(
              padding: const EdgeInsets.all(AppMetrics.spaceLg),
              child: Container(
                width: 248,
                height: AppMetrics.spaceXxl,
                decoration: BoxDecoration(
                  color: AppTokens.surface,
                  boxShadow: shadow,
                ),
              ),
            ),
          ),
      ],
    ),
  );

  _goldenTest(
    'the radii and the icons',
    fileName: 'radii_icons',
    builder: () => GoldenTestGroup(
      columns: 5,
      children: [
        for (final entry in _radii.entries)
          GoldenTestScenario(
            name: entry.key,
            child: Container(
              width: 64,
              height: 48,
              decoration: BoxDecoration(
                color: AppTokens.primarySoft,
                border: Border.all(
                  color: AppTokens.primary,
                  width: AppMetrics.borderWidth,
                ),
                borderRadius: BorderRadius.circular(entry.value),
              ),
            ),
          ),
        for (final entry in _iconSizes.entries)
          GoldenTestScenario(
            name: entry.key,
            child: Icon(
              Icons.download_outlined,
              size: entry.value,
              color: AppTokens.primary,
            ),
          ),
      ],
    ),
  );

  _goldenTest(
    'the theme buttons and switches',
    fileName: 'buttons_switches',
    builder: () => GoldenTestGroup(
      columns: 2,
      children: [
        for (final enabled in [true, false]) ...[
          GoldenTestScenario(
            name: 'FilledButton${enabled ? '' : ' disattivo'}',
            child: FilledButton(
              onPressed: enabled ? () {} : null,
              child: const Text('Riavvia'),
            ),
          ),
          GoldenTestScenario(
            name: 'OutlinedButton${enabled ? '' : ' disattivo'}',
            child: OutlinedButton(
              onPressed: enabled ? () {} : null,
              child: const Text('Riprova'),
            ),
          ),
          GoldenTestScenario(
            name: 'TextButton${enabled ? '' : ' disattivo'}',
            child: TextButton(
              onPressed: enabled ? () {} : null,
              child: const Text('Dettagli tecnici'),
            ),
          ),
        ],
        for (final value in [true, false])
          GoldenTestScenario(
            name: 'Switch ${value ? 'acceso' : 'spento'}',
            child: Switch(value: value, onChanged: (_) {}),
          ),
      ],
    ),
  );

  _goldenTest(
    'the search components',
    fileName: 'search_components',
    builder: () => GoldenTestGroup(
      columns: 2,
      children: [
        for (final locale in _locales)
          for (final state in DownloadButtonState.values)
            GoldenTestScenario(
              name: 'Scarica: ${state.name} (${locale.languageCode})',
              child: localized(
                locale: locale,
                child: DownloadActionButton(
                  serverState: state,
                  onDownload: () async {},
                ),
              ),
            ),
        GoldenTestScenario(
          name: 'Scarica: ricerca chiusa',
          child: localized(
            child: const DownloadActionButton(
              serverState: DownloadButtonState.available,
              onDownload: null,
            ),
          ),
        ),
        for (final selected in [true, false])
          GoldenTestScenario(
            name: 'chip ${selected ? 'scelto' : 'non scelto'}',
            child: CategoryFilterChip(
              icon: Icons.movie_outlined,
              label: 'Video',
              selected: selected,
              onTap: () {},
            ),
          ),
        GoldenTestScenario(
          name: 'Pill',
          child: Builder(
            builder: (context) => Pill(
              color: AppTokens.surfaceHighest,
              child: Text(
                'Immagine disco',
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ),
          ),
        ),
      ],
    ),
  );

  _goldenTest(
    'a series card, in every variant',
    fileName: 'series_card',
    builder: () => GoldenTestGroup(
      columns: 2,
      children: [
        for (final locale in _locales)
          for (final entry in _seriesVariants.entries)
            GoldenTestScenario(
              name: '${entry.key} (${locale.languageCode})',
              child: localized(
                locale: locale,
                child: ProviderScope(
                  // The fake engine, never started: the buttons read the
                  // status from the result, as before the first downloads
                  // read. The series is the search's only entry: «Scarica la
                  // stagione» finds its episodes there.
                  overrides: [
                    engineSyncServiceProvider.overrideWithValue(
                      _idleEngineSync(),
                    ),
                    searchEntriesProvider.overrideWithValue([entry.value.$1]),
                  ],
                  retry: noAutomaticRetry,
                  child: SizedBox(
                    width: 360,
                    child: SeriesCard(
                      series: entry.value.$1,
                      searchRunning: entry.value.$4,
                      openKeys: entry.value.$2,
                      onToggle: (_) {},
                      onDownloadOf: (_) => () async {},
                      onDownloadSeason: entry.value.$3
                          ? null
                          : (_) async => const SearchDownloadsOutcome(
                              started: [],
                              failed: {},
                            ),
                      seasonSpaceMissing: (_) async => null,
                    ),
                  ),
                ),
              ),
            ),
        // The divider above the entries missing a word of the search.
        for (final locale in _locales)
          GoldenTestScenario(
            name: 'divisore «Altri risultati» (${locale.languageCode})',
            child: localized(
              locale: locale,
              child: const SizedBox(width: 360, child: OtherResultsHeading()),
            ),
          ),
      ],
    ),
  );

  _goldenTest(
    'the network status, in every variant',
    fileName: 'network_status',
    builder: () => GoldenTestGroup(
      columns: 2,
      children: [
        for (final status in NetworkStatus.values)
          GoldenTestScenario(
            name: status.name,
            child: localized(child: NetworkStatusPill(status: status)),
          ),
        // In the header: smaller. A stopped engine does not pulse, and that
        // is why it can be photographed.
        GoldenTestScenario(
          name: 'in testata (fermo)',
          child: localized(
            child: const NetworkStatusPill(
              status: NetworkStatus.stopped,
              compact: true,
            ),
          ),
        ),
        for (final quality in ConnectionQuality.values)
          GoldenTestScenario(
            name: 'qualita\' ${quality.name}',
            child: localized(child: QualityBadge(quality: quality)),
          ),
      ],
    ),
  );

  _goldenTest(
    'the controls of a download',
    fileName: 'download_controls',
    // The "busy" spinner spins forever: a few frames at a fixed time, instead
    // of waiting for a quiet that never comes. On the first one the arc is
    // still a dot, and would show nothing.
    pumpBeforeTest: pumpNTimes(2, const Duration(milliseconds: 400)),
    builder: () => GoldenTestGroup(
      columns: 4,
      children: [
        for (final (name, icon, busy) in [
          ('pausa', Icons.pause, false),
          ('riprendi', Icons.play_arrow, false),
          ('annulla', Icons.close, false),
          ('annulla, in corso', Icons.close, true),
        ])
          GoldenTestScenario(
            name: name,
            child: RoundIconButton(
              icon: icon,
              tooltip: name,
              busy: busy,
              onPressed: () {},
            ),
          ),
        for (final fill in DownloadProgressFill.values)
          GoldenTestScenario(
            name: 'barra ${fill.name}',
            child: SizedBox(
              width: 200,
              child: DownloadProgressBar(value: 0.58, fill: fill),
            ),
          ),
      ],
    ),
  );

  _goldenTest(
    'the file type icon, in every type',
    fileName: 'file_type_icon',
    builder: () => GoldenTestGroup(
      columns: 4,
      children: [
        for (final type in SearchResultFileType.values)
          GoldenTestScenario(
            name: type.name,
            child: FileTypeIcon(fileType: type),
          ),
      ],
    ),
  );

  _goldenTest(
    'the stopped engine banner, in every variant',
    fileName: 'engine_hold_banner',
    builder: () => GoldenTestGroup(
      columns: 1,
      children: [
        for (final locale in _locales)
          for (final entry in _holdVariants.entries)
            GoldenTestScenario(
              name: '${entry.key} (${locale.languageCode})',
              child: localized(
                locale: locale,
                child: ProviderScope(
                  overrides: [
                    engineGatewayProvider.overrideWithValue(
                      FakeEngineGateway(lifecycle: entry.value),
                    ),
                  ],
                  retry: noAutomaticRetry,
                  child: SizedBox(
                    width: 320,
                    child: EngineHoldBanner(onOpenSettings: () {}),
                  ),
                ),
              ),
            ),
      ],
    ),
  );

  _goldenTest(
    'the banner of who is playing from the phone, in every variant',
    fileName: 'lan_playback_banner',
    builder: () => GoldenTestGroup(
      columns: 1,
      children: [
        for (final locale in _locales)
          for (final entry in _playbackVariants.entries)
            GoldenTestScenario(
              name: '${entry.key} (${locale.languageCode})',
              child: localized(
                locale: locale,
                child: ProviderScope(
                  overrides: [
                    engineGatewayProvider.overrideWithValue(
                      FakeEngineGateway(lanPlaybacks: entry.value),
                    ),
                  ],
                  retry: noAutomaticRetry,
                  child: const SizedBox(width: 360, child: LanPlaybackBanner()),
                ),
              ),
            ),
      ],
    ),
  );

  _goldenTest(
    'a server card, in every variant',
    fileName: 'server_tile',
    builder: () => GoldenTestGroup(
      columns: 2,
      children: [
        for (final locale in _locales)
          for (final entry in _serverVariants.entries)
            GoldenTestScenario(
              name: '${entry.key} (${locale.languageCode})',
              child: localized(
                locale: locale,
                child: SizedBox(width: 320, child: entry.value),
              ),
            ),
      ],
    ),
  );
  _goldenTest(
    'home sharing: QR, phones, files and pairing steps',
    fileName: 'lan_surfaces',
    // The waiting spinner always spins: a stretch of animation, as for the
    // player, because on the first frame it is still a dot.
    pumpBeforeTest: (tester) => tester.pump(const Duration(milliseconds: 400)),
    builder: () => GoldenTestGroup(
      columns: 2,
      children: [
        // The QR has no text: one language is enough.
        GoldenTestScenario(
          name: 'il QR d\'abbinamento',
          child: const PairingQr(
            link:
                'mulo://lan/pair?v=1&h=192.168.1.20&p=53123'
                '&s=55555555555555555555555555555555&n=Mac-di-casa',
          ),
        ),
        for (final locale in _locales)
          for (final entry in _lanVariants.entries)
            GoldenTestScenario(
              name: '${entry.key} (${locale.languageCode})',
              child: localized(
                locale: locale,
                child: SizedBox(
                  width: 320,
                  child: Builder(builder: (context) => entry.value(context)),
                ),
              ),
            ),
      ],
    ),
  );

  _goldenTest(
    'the preview player, in every variant',
    fileName: 'preview_player',
    // The wait is a spinning circle: it never stops, and alchemist's default
    // would wait for it to stop. A stretch of animation, because on the
    // first frame the circle is still a dot.
    pumpBeforeTest: (tester) => tester.pump(const Duration(milliseconds: 400)),
    builder: () => GoldenTestGroup(
      columns: 2,
      children: [
        for (final locale in _locales)
          for (final entry in _playerVariants.entries)
            GoldenTestScenario(
              name: '${entry.key} (${locale.languageCode})',
              child: localized(
                locale: locale,
                child: SizedBox(
                  width: 320,
                  height: 200,
                  child: Builder(
                    builder: (context) => PreviewPlayerView(
                      gateway: FakePreviewPlayerGateway(entry.value.$1),
                      available: entry.value.$2,
                      labels: previewPlayerLabels(context.l10n),
                      style: previewPlayerStyle(context),
                      durationHint: entry.value.$3,
                    ),
                  ),
                ),
              ),
            ),
      ],
    ),
  );

  _goldenTest(
    'the missing-point hint, over the video',
    fileName: 'preview_held_chip',
    builder: () => GoldenTestGroup(
      columns: 2,
      children: [
        for (final locale in _locales)
          // Wide, on one line; narrow, wrapped: over a phone's video the
          // text does not fit on one line.
          for (final (layout, width) in const [
            ('su una riga', 480.0),
            ('a capo', 220.0),
          ])
            GoldenTestScenario(
              name: '$layout (${locale.languageCode})',
              child: localized(
                locale: locale,
                child: ColoredBox(
                  color: AppTokens.playerSurface,
                  child: SizedBox(
                    width: width,
                    child: Padding(
                      padding: const EdgeInsets.all(AppMetrics.spaceMd),
                      child: Builder(
                        builder: (context) => Align(
                          child: PreviewHeldChip(
                            text: context.l10n.previewHeld,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
      ],
    ),
  );

  _goldenTest(
    'the bar of the arrived ranges, in every variant',
    fileName: 'preview_range_bar',
    builder: () => GoldenTestGroup(
      columns: 1,
      children: [
        for (final entry in _rangeBarVariants.entries)
          GoldenTestScenario(
            name: entry.key,
            child: Builder(
              builder: (context) => ColoredBox(
                color: AppTokens.playerSurface,
                child: SizedBox(
                  width: 320,
                  child: PreviewRangeBar(
                    position: entry.value.$1,
                    available: entry.value.$2,
                    style: previewPlayerStyle(context),
                  ),
                ),
              ),
            ),
          ),
        // The focus border, from keyboard or remote: only a bar that can
        // seek takes it.
        GoldenTestScenario(
          name: 'con il focus',
          child: Builder(
            builder: (context) => ColoredBox(
              color: AppTokens.playerSurface,
              child: SizedBox(
                width: 320,
                child: PreviewRangeBar(
                  position: 0.15,
                  available: _headAndTail,
                  style: previewPlayerStyle(context),
                  onSeek: (_) {},
                  keyStep: 0.01,
                  autofocus: true,
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

/// A golden with the real theme, not the default one: that is the point of
/// the gallery.
///
/// alchemist 0.14 mounts the scenes inside a wrapper from
/// `package:flutter/material.dart`, with its own `Theme` and `Material`, and
/// our widgets, from `material_ui`, do not see them: without this they would
/// draw with the fallback theme, and those with an ink would not find their
/// `Material`. `AlchemistConfig`'s theme is no use, because it belongs to
/// the other library.
Future<void> _goldenTest(
  String description, {
  required String fileName,
  required ValueGetter<Widget> builder,
  PumpAction pumpBeforeTest = onlyPumpAndSettle,
}) => goldenTest(
  description,
  fileName: fileName,
  pumpBeforeTest: pumpBeforeTest,
  builder: () => Theme(
    data: AppTheme.light,
    child: Material(type: MaterialType.transparency, child: builder()),
  ),
);

/// The home sharing surfaces: the phone and file cards, the pairing steps in
/// every outcome, the new-network warning.
final _lanVariants = <String, Widget Function(BuildContext)>{
  'telefono abbinato': (context) => PhoneCard(
    phone: const PairedPhone(
      pin: 'a',
      token: 'b',
      name: 'Galaxy A15',
      lastHost: '192.168.1.30',
      lastPort: 4714,
      pairedAtMs: 1763251200000,
    ),
    onTap: () {},
  ),
  'file video, nome lungo': (context) => PhoneFileCard(
    file: const PhoneFile(
      id: 'a',
      name: 'Un film dal titolo molto lungo che va a capo.1080p.x265.mkv',
      sizeBytes: 2147483648,
      mimeType: 'video/x-matroska',
      kind: PhoneFileKind.video,
      completedAtMs: 1763251200000,
    ),
    onTap: () {},
  ),
  'file audio': (context) => PhoneFileCard(
    file: const PhoneFile(
      id: 'b',
      name: 'Canzone.mp3',
      sizeBytes: 4194304,
      mimeType: 'audio/mpeg',
      kind: PhoneFileKind.audio,
      completedAtMs: 1763251200000,
    ),
    onTap: () {},
  ),
  'abbinamento in corso': (context) => PairMessage(
    text: context.l10n.phonePairingClaiming('Galaxy A15'),
    busy: true,
    actions: const [],
  ),
  'abbinamento riuscito': (context) => PairMessage(
    text: context.l10n.phonePairingSucceeded('Galaxy A15'),
    icon: Icons.check_circle,
    actions: [
      FilledButton(
        onPressed: () {},
        child: Text(context.l10n.phonePairingOpenFiles),
      ),
    ],
  ),
  'codice scaduto, col consiglio': (context) => PairMessage(
    text: context.l10n.phonePairingExpired,
    hint: context.l10n.phonePairingFirewallHint,
    actions: [
      FilledButton(
        onPressed: () {},
        child: Text(context.l10n.phonePairingNewCode),
      ),
    ],
  ),
  'abbinamento fallito': (context) => PairMessage(
    text: context.l10n.phonePairingClaimRejected,
    color: AppTokens.danger,
    actions: [
      OutlinedButton(onPressed: () {}, child: Text(context.l10n.actionCancel)),
    ],
  ),
  'rete nuova': (context) =>
      UnknownNetworkWarning(text: context.l10n.pairUnknownNetworkWarning),
};

/// Head and tail: how a file arrives with the first and last parts first.
const _headAndTail = [
  PreviewRange(start: 0, end: 0.3),
  PreviewRange(start: 0.85, end: 1),
];

/// The player's state, the arrived ranges, the duration known in advance.
final _playerVariants =
    <String, (PreviewPlayback, List<PreviewRange>, Duration?)>{
      'in pausa all\'inizio': (
        const PreviewPlayback(duration: Duration(minutes: 9, seconds: 56)),
        _headAndTail,
        null,
      ),
      'in riproduzione, aspetta dati': (
        const PreviewPlayback(
          position: Duration(minutes: 2, seconds: 5),
          duration: Duration(minutes: 9, seconds: 56),
          playing: true,
          waiting: true,
        ),
        _headAndTail,
        null,
      ),
      'durata dal motore': (
        const PreviewPlayback(position: Duration(seconds: 42), playing: true),
        const [PreviewRange(start: 0, end: 0.6)],
        const Duration(hours: 1, minutes: 32, seconds: 7),
      ),
      'durata ignota': (const PreviewPlayback(), _headAndTail, null),
      // The error text on the dark background: its colour shows only here.
      'il player non apre il file': (
        const PreviewPlayback(error: 'decoder'),
        _headAndTail,
        null,
      ),
    };

/// The position, the arrived ranges.
const _rangeBarVariants = <String, (double, List<PreviewRange>)>{
  'nessun tratto': (0, []),
  'solo la testa': (0.1, [PreviewRange(start: 0, end: 0.25)]),
  'testa e coda, a meta\' della testa': (0.15, _headAndTail),
  'tre tratti, in fondo': (
    0.95,
    [
      PreviewRange(start: 0, end: 0.3),
      PreviewRange(start: 0.45, end: 0.55),
      PreviewRange(start: 0.85, end: 1),
    ],
  ),
  'tutto il file': (0.5, [PreviewRange(start: 0, end: 1)]),
};

/// An `EngineSyncService` on the fake repository, never started.
EngineSyncService _idleEngineSync() {
  final service = EngineSyncService(repository: FakeEngineRepository());
  addTearDown(service.dispose);
  return service;
}

SearchResultItem _episodeFile(
  String digit,
  String name, {
  int sources = 42,
  SearchResultStatus status = SearchResultStatus.fresh,
}) => aSearchResult(
  hash: '${digit * 31}a',
  name: name,
  sizeBytes: 734003200,
  totalSources: sources,
  completeSources: sources,
  status: status,
  fileType: 'video',
);

EpisodeGroup _episode(
  int? season,
  int first,
  SearchResultItem representative, {
  int? last,
  List<SearchResultItem> variants = const [],
}) => EpisodeGroup(
  season: season,
  first: first,
  last: last ?? first,
  representative: representative,
  variants: variants,
);

SeriesGroup _series({String title = 'Some Show', List<SeasonGroup>? seasons}) {
  final groups =
      seasons ??
      [
        SeasonGroup(
          season: 1,
          episodes: [
            _episode(
              1,
              1,
              _episodeFile('1', 'Some.Show.S01E01.720p.ITA.mkv'),
              variants: [
                _episodeFile('2', 'Some.Show.S01E01.1080p.ITA.mkv', sources: 8),
                _episodeFile('3', 'Some.Show.S01E01.WEB.ITA.mkv', sources: 0),
              ],
            ),
            // Already downloaded: the button says so.
            _episode(
              1,
              2,
              _episodeFile(
                '4',
                'Some.Show.S01E02.ITA.mkv',
                status: SearchResultStatus.downloaded,
              ),
            ),
            // A file with two episodes.
            _episode(
              1,
              3,
              last: 4,
              _episodeFile('5', 'Some.Show.S01E03-04.ITA.mkv', sources: 3),
            ),
          ],
        ),
        SeasonGroup(
          season: 0,
          episodes: [
            _episode(0, 1, _episodeFile('6', 'Some.Show.S00E01.ITA.mkv')),
          ],
        ),
      ];
  return SeriesGroup(
    key: '${title.toLowerCase()}|',
    title: title,
    seasons: groups,
    fileCount: [
      for (final season in groups)
        for (final episode in season.episodes) 1 + episode.variants.length,
    ].fold(0, (a, b) => a + b),
  );
}

/// The series, what is open, whether the search is closed and whether it is
/// still searching: the card keeps no state, it receives it.
final _seriesVariants = <String, (SeriesGroup, Set<String>, bool, bool)>{
  'chiusa': (_series(), const {}, false, false),
  // The counts are not a total: only the episodes, «trovati finora».
  'chiusa, la ricerca cerca ancora': (_series(), const {}, false, true),
  // No language rules: the files of every language in the same card, and
  // each one's name says which.
  'lingue mescolate, aperta, con le altre versioni': (
    _series(
      seasons: [
        SeasonGroup(
          season: 1,
          episodes: [
            _episode(
              1,
              1,
              _episodeFile('1', 'Some.Show.S01E01.ENG.mkv'),
              variants: [
                _episodeFile('2', 'Some.Show.S01E01.ITA.mkv', sources: 8),
                _episodeFile(
                  '3',
                  'Some.Show.S01E01.(Spanish.English.Subs).mkv',
                  sources: 2,
                ),
              ],
            ),
            _episode(1, 2, _episodeFile('4', 'Some.Show.S01E02.ITA.mkv')),
            _episode(1, 3, _episodeFile('5', 'Some.Show.S01E03.MULTI.mkv')),
          ],
        ),
      ],
    ),
    const {'some show|', 'some show|#1x1-1'},
    false,
    false,
  ),
  'aperta': (_series(), const {'some show|'}, false, false),
  'aperta, con le altre versioni': (
    _series(),
    // The card composes the episode key: series, `#`, season `x`
    // first-last.
    const {'some show|', 'some show|#1x1-1'},
    false,
    false,
  ),
  'senza stagioni, aperta': (
    _series(
      title: 'Lecture Series',
      seasons: [
        SeasonGroup(
          season: null,
          episodes: [
            _episode(null, 7, _episodeFile('7', 'Lecture Series Ep.07.mp4')),
            _episode(null, 8, _episodeFile('8', 'Lecture Series Ep.08.mp4')),
          ],
        ),
      ],
    ),
    const {'lecture series|'},
    false,
    false,
  ),
  // Episode 0 and a file starting from 0, the extras: out of «Scarica N
  // episodi».
  'aperta, con gli extra': (
    _series(
      seasons: [
        SeasonGroup(
          season: 3,
          episodes: [
            _episode(3, 0, _episodeFile('1', 'Some.Show.S03E00.Recap.mkv')),
            _episode(
              3,
              0,
              last: 1,
              _episodeFile('2', 'Some.Show.S03E00-E01.mkv'),
            ),
            _episode(3, 1, _episodeFile('3', 'Some.Show.S03E01.mkv')),
            _episode(3, 2, _episodeFile('4', 'Some.Show.S03E02.mkv')),
          ],
        ),
      ],
    ),
    const {'some show|'},
    false,
    false,
  ),
  // Extras only: how many files, not «0 episodi».
  'solo extra, chiusa': (
    _series(
      seasons: [
        SeasonGroup(
          season: 1,
          episodes: [
            _episode(1, 0, _episodeFile('1', 'Some.Show.S01E00.Recap.mkv')),
          ],
        ),
        SeasonGroup(
          season: 2,
          episodes: [
            _episode(2, 0, _episodeFile('2', 'Some.Show.S02E00.Recap.mkv')),
          ],
        ),
      ],
    ),
    const {},
    false,
    false,
  ),
  'titolo lungo, chiusa': (
    _series(title: 'A Rather Long Public Domain Serial With A Very Long Title'),
    const {},
    false,
    false,
  ),
  // Another version of episode 1 is queued: the row says so, its button
  // stays «Scarica», the versions stay closed.
  'aperta, un\'altra versione gia\' in coda': (
    _series(
      seasons: [
        SeasonGroup(
          season: 1,
          episodes: [
            _episode(
              1,
              1,
              _episodeFile('1', 'Some.Show.S01E01.720p.ITA.mkv'),
              variants: [
                _episodeFile(
                  '2',
                  'Some.Show.S01E01.1080p.ITA.mkv',
                  sources: 8,
                  status: SearchResultStatus.queued,
                ),
              ],
            ),
            _episode(1, 2, _episodeFile('4', 'Some.Show.S01E02.ITA.mkv')),
          ],
        ),
      ],
    ),
    const {'some show|'},
    false,
    false,
  ),
  // «Scarica N episodi» disabled: the engine no longer has the results.
  'aperta, ricerca chiusa': (_series(), const {'some show|'}, true, false),
  // Season 1 is all queued or downloaded: no «Scarica N episodi» there,
  // only on the specials.
  'aperta, stagione gia\' tutta presa': (
    _series(
      seasons: [
        SeasonGroup(
          season: 1,
          episodes: [
            _episode(
              1,
              1,
              _episodeFile(
                '1',
                'Some.Show.S01E01.ITA.mkv',
                status: SearchResultStatus.queued,
              ),
            ),
            _episode(
              1,
              2,
              _episodeFile(
                '4',
                'Some.Show.S01E02.ITA.mkv',
                status: SearchResultStatus.downloaded,
              ),
            ),
          ],
        ),
        SeasonGroup(
          season: 0,
          episodes: [
            _episode(0, 1, _episodeFile('6', 'Some.Show.S00E01.ITA.mkv')),
          ],
        ),
      ],
    ),
    const {'some show|'},
    false,
    false,
  ),
};

/// The template language and the second one: a translation is longer or
/// shorter, and a line that wraps in only one of the two shows only here.
const _locales = [Locale('it'), Locale('en')];

const _server = Ed2kServer(
  ecid: 1,
  name: 'eMule Security No1',
  address: '85.17.116.222:6082',
  userCount: 312000,
  fileCount: 75000000,
  pingMs: 42,
  priority: ServerPriority.high,
  isStatic: false,
);

final _serverVariants = <String, Widget>{
  'collegato, alta': const ServerTile(server: _server, isConnected: true),
  'normale, con le azioni': ServerTile(
    server: const Ed2kServer(
      ecid: 2,
      name: 'Server con un nome piuttosto lungo da mandare a capo',
      address: '203.0.113.5:4242',
      userCount: 1200,
      fileCount: 480000,
      pingMs: 180,
      priority: ServerPriority.normal,
      isStatic: false,
    ),
    isConnected: false,
    onConnect: () {},
    onRemove: () {},
  ),
  'bassa, numeri ignoti, senza nome': ServerTile(
    server: const Ed2kServer(
      ecid: 3,
      name: '',
      address: '198.51.100.7:4661',
      userCount: null,
      fileCount: null,
      pingMs: 0,
      priority: ServerPriority.low,
      isStatic: false,
    ),
    isConnected: false,
    onConnect: () {},
    onRemove: () {},
  ),
  'azione in corso': ServerTile(
    server: _server,
    isConnected: false,
    busy: true,
    onConnect: () {},
    onRemove: () {},
  ),
};

const _holdVariants = <String, EngineLifecycle>{
  'attesa del Wi-Fi': EngineLifecycle(phase: EngineRunPhase.waitingForWifi),
  'Wi-Fi a consumo': EngineLifecycle(
    phase: EngineRunPhase.waitingForWifi,
    onMeteredWifi: true,
  ),
  'fermato': EngineLifecycle(phase: EngineRunPhase.stopped),
  'errore': EngineLifecycle(
    phase: EngineRunPhase.failed,
    failure: EngineFailure.gaveUp,
  ),
};

const _playbackVariants = <String, List<LanPlayback>>{
  'un dispositivo': [
    LanPlayback(
      clientId: 'mac',
      clientName: 'Mac di casa',
      fileName: 'Film.mkv',
    ),
  ],
  'due dispositivi': [
    LanPlayback(
      clientId: 'mac',
      clientName: 'Mac di casa',
      fileName: 'Film.mkv',
    ),
    LanPlayback(clientId: 'tv', clientName: 'TV', fileName: 'Concerto.mp3'),
  ],
  // The name of a file from the network: two lines, then the ellipsis.
  'nomi lunghi': [
    LanPlayback(
      clientId: 'mac',
      clientName: 'MacBook Pro del soggiorno al piano di sopra',
      fileName:
          'Una.Serie.Molto.Lunga.S02E07.Il.Titolo.Dell.Episodio.1080p.WEB-DL.ITA.ENG.mkv',
    ),
  ],
};

/// A colour square with its border.
///
/// The border is not decoration: without it, a white token on a white
/// background cannot be told from a missing one — which is exactly the defect
/// to see.
class _Swatch extends StatelessWidget {
  const _Swatch({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 96,
    height: 48,
    decoration: BoxDecoration(
      color: color,
      border: Border.all(
        color: AppTokens.border,
        width: AppMetrics.borderWidth,
      ),
      borderRadius: BorderRadius.circular(AppMetrics.radiusSmall),
    ),
  );
}

/// The tokens drawn, by name.
///
/// Written by hand and not collected by reflection — Dart does not offer it
/// on a class of constants — so a guard test in `architecture_test.dart`
/// checks that this map covers **every** colour declared in `AppTokens`.
/// Without that comparison, a shade added and never drawn would stay as
/// invisible as before there was a gallery.
const Map<String, Color> _colors = {
  'primary': AppTokens.primary,
  'primaryDeep': AppTokens.primaryDeep,
  'primarySoft': AppTokens.primarySoft,
  'primarySoftBorder': AppTokens.primarySoftBorder,
  'onPrimary': AppTokens.onPrimary,
  'accent': AppTokens.accent,
  'accentSoft': AppTokens.accentSoft,
  'onAccent': AppTokens.onAccent,
  'accentBright': AppTokens.accentBright,
  'onAccentBright': AppTokens.onAccentBright,
  'background': AppTokens.background,
  'surface': AppTokens.surface,
  'surfaceLow': AppTokens.surfaceLow,
  'surfaceAlt': AppTokens.surfaceAlt,
  'surfaceHigh': AppTokens.surfaceHigh,
  'surfaceHighest': AppTokens.surfaceHighest,
  'border': AppTokens.border,
  'textPrimary': AppTokens.textPrimary,
  'textSecondary': AppTokens.textSecondary,
  'textMuted': AppTokens.textMuted,
  'textDisabled': AppTokens.textDisabled,
  'success': AppTokens.success,
  'successSoft': AppTokens.successSoft,
  'successBright': AppTokens.successBright,
  'successGlow': AppTokens.successGlow,
  'warning': AppTokens.warning,
  'warningSoft': AppTokens.warningSoft,
  'danger': AppTokens.danger,
  'dangerSoft': AppTokens.dangerSoft,
  'onDanger': AppTokens.onDanger,
  'info': AppTokens.info,
  'infoSoft': AppTokens.infoSoft,
  'playerSurface': AppTokens.playerSurface,
  'playerLetterbox': AppTokens.playerLetterbox,
  'playerTrack': AppTokens.playerTrack,
  'onPlayer': AppTokens.onPlayer,
  'onPlayerMuted': AppTokens.onPlayerMuted,
  'playerScrim': AppTokens.playerScrim,
  'shadow': AppTokens.shadow,
  'transparent': AppTokens.transparent,
};

/// The `textTheme` slots, by name. All fifteen: one left to the default
/// inherits Material's base theme, and shows only by looking at it.

final Map<String, TextStyle? Function(TextTheme)> _typeRoles = {
  'displayLarge': (theme) => theme.displayLarge,
  'displayMedium': (theme) => theme.displayMedium,
  'displaySmall': (theme) => theme.displaySmall,
  'headlineLarge': (theme) => theme.headlineLarge,
  'headlineMedium': (theme) => theme.headlineMedium,
  'headlineSmall': (theme) => theme.headlineSmall,
  'titleLarge': (theme) => theme.titleLarge,
  'titleMedium': (theme) => theme.titleMedium,
  'titleSmall': (theme) => theme.titleSmall,
  'bodyLarge': (theme) => theme.bodyLarge,
  'bodyMedium': (theme) => theme.bodyMedium,
  'bodySmall': (theme) => theme.bodySmall,
  'labelLarge': (theme) => theme.labelLarge,
  'labelMedium': (theme) => theme.labelMedium,
  'labelSmall': (theme) => theme.labelSmall,
};

const Map<String, double> _spaces = {
  'spaceXxs': AppMetrics.spaceXxs,
  'spaceXs': AppMetrics.spaceXs,
  'spaceSm': AppMetrics.spaceSm,
  'spaceMd': AppMetrics.spaceMd,
  'spaceLg': AppMetrics.spaceLg,
  'spaceXl': AppMetrics.spaceXl,
  'spaceXxl': AppMetrics.spaceXxl,
};

const Map<String, double> _radii = {
  'radiusSmall': AppMetrics.radiusSmall,
  'radiusChip': AppMetrics.radiusChip,
  'radiusCard': AppMetrics.radiusCard,
  'radiusSheet': AppMetrics.radiusSheet,
  'radiusPill': AppMetrics.radiusPill,
};

const Map<String, double> _iconSizes = {
  'iconSm': AppMetrics.iconSm,
  'iconMd': AppMetrics.iconMd,
  'iconLg': AppMetrics.iconLg,
  'iconXl': AppMetrics.iconXl,
};
