import 'dart:async';

import 'package:amule_api/amule_api.dart';
import 'package:amule_api/testing.dart';
import 'package:amule_engine/models.dart';
import 'package:amule_engine/testing.dart';
import 'package:amule_player/amule_player.dart';
import 'package:amule_player/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:mule/l10n/l10n.dart';
import 'package:mule/providers/app_router.dart';
import 'package:mule/providers/engine_sync_service.dart';
import 'package:mule/providers/preview_controller_factory.dart';
import 'package:mule/providers/retry_policy.dart';
import 'package:mule/router/router.dart';
import 'package:mule/router/routes.dart';
import 'package:mule/screens/preview/widgets/preview_held_chip.dart';
import 'package:mule/widgets/player/preview_player_theme.dart';
import 'package:mule/services/preview_controller.dart';
import 'package:mule/theme/app_metrics.dart';

import '../../support/navigation.dart';
import '../../support/pump.dart';

const String _hash = '551520eb1d4c2b09462c20ac911b0e9e';
const String _name = 'Big_Buck_Bunny_1080p.mkv';

final PreviewState _ready = PreviewState(
  phase: PreviewPhase.ready,
  url: Uri.parse('http://127.0.0.1:5000/token/media.mkv'),
  container: PreviewContainer.matroska,
  sizeBytes: 100,
  available: const [ByteRange(0, 40), ByteRange(90, 100)],
  duration: const Duration(minutes: 9, seconds: 56),
);

void main() {
  late FakePreviewSession session;
  late FakePreviewPlayerGateway player;
  late List<String> openedHashes;

  setUp(() {
    session = FakePreviewSession();
    player = FakePreviewPlayerGateway();
    openedHashes = [];
  });

  /// The real app up to the preview: the home is a stub, and the test gets
  /// there by navigating, like the downloads card.
  Future<GoRouter> pumpPreview(
    WidgetTester tester, {
    Locale locale = const Locale('it'),
  }) async {
    final router = createRouter(
      stubs: {Routes.home: (context, state) => const Text('stub casa')},
    );
    addTearDown(router.dispose);
    final repository = FakeEngineRepository()
      ..downloadsAnswer = [aDownload(hash: _hash, name: _name)];
    final sync = EngineSyncService(repository: repository);
    addTearDown(sync.dispose);
    await sync.refreshDownloads();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          engineSyncServiceProvider.overrideWithValue(sync),
          appRouterProvider.overrideWithValue(router),
          previewControllerFactoryProvider.overrideWithValue((hash) {
            openedHashes.add(hash);
            return PreviewController(session: session, player: player);
          }),
        ],
        retry: noAutomaticRetry,
        child: Consumer(
          builder: (context, ref, _) => MaterialApp.router(
            locale: locale,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: appLocales,
            routerConfig: ref.watch(appRouterProvider),
          ),
        ),
      ),
    );
    unawaited(router.push(Routes.previewOf(_hash)));
    await pumpFrames(tester);
    return router;
  }

  testWidgets('the route carries the hash to the session, and the title is the '
      'file name', (tester) async {
    final router = await pumpPreview(tester);

    expect(currentLocation(router), '/downloads/$_hash/play');
    expect(openedHashes, [_hash]);
    expect(find.text(_name), findsOneWidget);
    expect(find.text('Preparo l\'anteprima…'), findsOneWidget);
  });

  testWidgets('waits for the first parts, and says so', (tester) async {
    await pumpPreview(tester);
    session.stateNotifier.value = const PreviewState(
      phase: PreviewPhase.waiting,
      missingParts: [0],
    );
    await pumpFrames(tester);

    // Not «the start»: an AVI or an MP4 may be missing the tail.
    expect(
      find.text(
        'Aspetto i pezzi del file che servono per cominciare: '
        'parto appena arrivano.',
      ),
      findsOneWidget,
    );
    expect(find.byType(PreviewPlayerView), findsNothing);
  });

  testWidgets('a vanished download says so', (tester) async {
    await pumpPreview(tester);
    session.stateNotifier.value = const PreviewState(
      phase: PreviewPhase.failed,
      failure: PreviewFailure.notFound,
    );
    await pumpFrames(tester);

    expect(find.text('Il download non c\'è più.'), findsOneWidget);
  });

  testWidgets(
    'ready: the player over the ranges that arrived, and the engine\'s '
    'duration until the player has its own',
    (tester) async {
      await pumpPreview(tester);
      session.stateNotifier.value = _ready;
      await pumpFrames(tester);

      final view = tester.widget<PreviewPlayerView>(
        find.byType(PreviewPlayerView),
      );
      expect(view.available, const [
        PreviewRange(start: 0, end: 0.4),
        PreviewRange(start: 0.9, end: 1),
      ]);
      expect(view.durationHint, const Duration(minutes: 9, seconds: 56));
      expect(player.opens.single.url, _ready.url);
      expect(find.text('9:56'), findsOneWidget);
      expect(find.textContaining('È solo un\'anteprima'), findsOneWidget);
      expect(find.textContaining('Questo pezzo del file'), findsNothing);
    },
  );

  testWidgets('stopped on a missing part: says so in words', (tester) async {
    await pumpPreview(tester);
    session.stateNotifier.value = _ready.copyWith(heldPart: () => 3);
    player.push(
      const PreviewPlayback(
        position: Duration(minutes: 2),
        playing: true,
        waiting: true,
      ),
    );
    await pumpFrames(tester);

    expect(
      find.text(
        'Questo pezzo del file non è ancora arrivato: riparto da solo appena c\'è.',
      ),
      findsOneWidget,
    );

    // The frames start again: the warning goes away, even though the server
    // still holds mpv's read-ahead.
    player.push(
      const PreviewPlayback(position: Duration(minutes: 2), playing: true),
    );
    await pumpFrames(tester);
    expect(find.textContaining('Questo pezzo del file'), findsNothing);
  });

  // The warning stayed on while the film was playing: the held read was mpv's
  // read-ahead, not the one for the frame on screen.
  testWidgets('a held read while the video plays is not a wait', (
    tester,
  ) async {
    await pumpPreview(tester);
    session.stateNotifier.value = _ready.copyWith(heldPart: () => 3);
    player.push(
      const PreviewPlayback(position: Duration(minutes: 2), playing: true),
    );
    await pumpFrames(tester);

    expect(find.textContaining('Questo pezzo del file'), findsNothing);
  });

  testWidgets(
    'suspended in the background: says so, and «Riprendi» reopens it',
    (tester) async {
      await pumpPreview(tester);
      session.stateNotifier.value = const PreviewState(
        phase: PreviewPhase.suspended,
      );
      await pumpFrames(tester);

      expect(
        find.text('Ho fermato l\'anteprima quando sei uscito dall\'app.'),
        findsOneWidget,
      );
      expect(find.byType(PreviewPlayerView), findsNothing);
      expect(session.resumes, 0);

      await tester.tap(find.text('Riprendi'));
      await pumpFrames(tester);
      expect(session.resumes, 1);
    },
  );

  testWidgets('minutes are not grouped, and from one hour up there are '
      'hours', (tester) async {
    await pumpPreview(tester);
    final context = tester.element(find.byType(Scaffold));
    final labels = previewPlayerLabels(context.l10n);

    expect(labels.formatTime(const Duration(minutes: 59, seconds: 5)), '59:05');
    expect(
      labels.formatTime(const Duration(hours: 2, minutes: 42, seconds: 22)),
      '2:42:22',
    );
    expect(
      labels.formatTime(const Duration(hours: 1234, minutes: 5, seconds: 9)),
      '1234:05:09',
    );
  });

  testWidgets('leaving the screen closes session and player', (tester) async {
    final router = await pumpPreview(tester);
    session.stateNotifier.value = _ready;
    await pumpFrames(tester);
    expect(session.closed, isFalse);

    router.pop();
    await pumpFrames(tester);

    expect(find.text('stub casa'), findsOneWidget);
    expect(session.closed, isTrue);
    expect(player.disposed, isTrue);
  });

  // A phone held upright and a wide desktop window: the same code, no
  // question about the platform.
  for (final size in const [Size(360, 640), Size(1440, 900)]) {
    group('at ${size.width.toInt()}x${size.height.toInt()}', () {
      for (final locale in appLocales) {
        for (final scale in [1.0, 1.3, 2.0]) {
          testWidgets(
            'scale $scale in ${locale.languageCode}: nothing overflows',
            (tester) async {
              tester.view
                ..physicalSize = size
                ..devicePixelRatio = 1;
              tester.platformDispatcher.textScaleFactorTestValue = scale;
              addTearDown(tester.view.reset);
              addTearDown(
                tester.platformDispatcher.clearTextScaleFactorTestValue,
              );

              await pumpPreview(tester, locale: locale);
              player.push(const PreviewPlayback(waiting: true));
              for (final state in [
                const PreviewState(phase: PreviewPhase.waiting),
                const PreviewState(phase: PreviewPhase.suspended),
                const PreviewState(
                  phase: PreviewPhase.failed,
                  failure: PreviewFailure.unavailable,
                ),
                _ready.copyWith(heldPart: () => 3),
              ]) {
                session.stateNotifier.value = state;
                await pumpFrames(tester);
                expect(
                  tester.takeException(),
                  isNull,
                  reason: '${state.phase}',
                );
              }
              expect(find.byType(PreviewHeldChip), findsOneWidget);
            },
          );
        }
      }
    });
  }

  testWidgets('the player takes all the height the caption leaves', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpPreview(tester);
    session.stateNotifier.value = _ready;
    await pumpFrames(tester);

    // No empty space below: between the player and the bottom there is only the caption.
    final playerBottom = tester
        .getBottomLeft(find.byType(PreviewPlayerView))
        .dy;
    final noteBottom = tester
        .getBottomLeft(find.textContaining('È solo un\'anteprima'))
        .dy;
    expect(noteBottom, greaterThan(playerBottom));
    expect(900 - noteBottom, lessThan(AppMetrics.spaceXl));
  });
}
