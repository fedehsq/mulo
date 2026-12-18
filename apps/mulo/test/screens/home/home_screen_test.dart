import 'dart:async';

import 'package:amule_api/amule_api.dart';
import 'package:amule_api/testing.dart';
import 'package:amule_engine/models.dart';
import 'package:amule_engine/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:mule/providers/amule_providers.dart';
import 'package:mule/providers/retry_policy.dart';
import 'package:mule/router/router.dart';
import 'package:mule/router/routes.dart';
import 'package:mule/widgets/engine/network_status_pill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../support/localization.dart';
import '../../support/navigation.dart';
import '../../support/pump.dart';
import '../../support/harness.dart';

class _FixedStatus extends EngineStatusNotifier {
  _FixedStatus(this._value);

  final SyncedValue<EngineStatus> _value;

  @override
  SyncedValue<EngineStatus> build() => _value;
}

class _NoPreferences extends EnginePreferencesController {
  @override
  Future<Never> build() => Completer<Never>().future;
}

/// The colour [text] is written in: it is what tells two states apart.
Color? _colorOf(WidgetTester tester, String text) =>
    tester.widget<Text>(find.text(text).first).style?.color;

void main() {
  late FakeEngineRepository repository;

  setUp(() => repository = FakeEngineRepository());

  /// The home with the real router; the technical details are a stub, because
  /// here what is tested is that they are reached, not what they show.
  Future<GoRouter> pumpHome(
    WidgetTester tester, {
    SyncedValue<EngineStatus>? status,
    bool readsPreferences = false,
    FakeEngineGateway? gateway,
  }) async {
    final router = createRouter(
      stubs: {
        Routes.technicalDetails: (context, state) =>
            const Text('stub dettagli tecnici'),
      },
    );
    addTearDown(router.dispose);
    final service = EngineSyncService(repository: repository);
    addTearDown(service.dispose);
    final search = SearchService(repository: repository);
    addTearDown(search.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          if (status != null)
            engineStatusProvider.overrideWith(() => _FixedStatus(status)),
          ...engineOverrides(
            gateway: gateway,
            sync: service,
            search: search,
            repository: readsPreferences ? repository : null,
          ),
          if (!readsPreferences)
            enginePreferencesControllerProvider.overrideWith(
              _NoPreferences.new,
            ),
        ],
        retry: noAutomaticRetry,
        child: localizedRouterApp(router),
      ),
    );
    await pumpFrames(tester);
    return router;
  }

  group('who is playing from the phone', () {
    testWidgets('nobody: no banner', (tester) async {
      await pumpHome(tester, status: SyncedData(anEngineStatus()));

      expect(find.textContaining('In riproduzione su'), findsNothing);
      expect(find.text('Interrompi'), findsNothing);
    });

    testWidgets('the banner says who and what, and «Interrompi» stops that '
        'device', (tester) async {
      final gateway = FakeEngineGateway(
        lanPlaybacks: const [
          LanPlayback(
            clientId: 'mac',
            clientName: 'Mac di casa',
            fileName: 'Film.mkv',
          ),
          LanPlayback(clientId: 'tv', clientName: 'TV', fileName: 'Live.mp3'),
        ],
      );
      await pumpHome(
        tester,
        status: SyncedData(anEngineStatus()),
        gateway: gateway,
      );

      expect(
        find.text('In riproduzione su Mac di casa: «Film.mkv»'),
        findsOneWidget,
      );
      expect(find.text('In riproduzione su TV: «Live.mp3»'), findsOneWidget);

      await tester.tap(find.text('Interrompi').first);
      await pumpFrames(tester);

      expect(gateway.stoppedPlaybacks, ['mac']);
      expect(find.textContaining('Mac di casa'), findsNothing);
      expect(find.text('In riproduzione su TV: «Live.mp3»'), findsOneWidget);
    });
  });

  group('header pill', () {
    testWidgets('connected is green «Connesso»', (tester) async {
      await pumpHome(tester, status: SyncedData(anEngineStatus()));

      expect(_colorOf(tester, 'Connesso'), AppTokens.success);
    });

    testWidgets('on LowID it is the same green «Connesso»', (tester) async {
      await pumpHome(
        tester,
        status: SyncedData(anEngineStatus(highId: false, firewalledTcp: true)),
      );

      expect(_colorOf(tester, 'Connesso'), AppTokens.success);
      expect(find.text('Funziona'), findsNothing);
    });

    testWidgets('in a wide window it sits on the right edge', (tester) async {
      // The Flexible reserved half the header and the pill took its start:
      // on the desktop it ended up in the middle of the window.
      tester.view
        ..physicalSize = const Size(1400, 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpHome(tester, status: SyncedData(anEngineStatus()));

      final pill = find.byType(NetworkStatusPill);
      final header = find.ancestor(of: pill, matching: find.byType(Row)).first;
      expect(tester.getTopRight(pill).dx, tester.getTopRight(header).dx);
    });

    testWidgets('leads to the technical details', (tester) async {
      final router = await pumpHome(
        tester,
        status: SyncedData(anEngineStatus()),
      );

      await tester.tap(find.text('Connesso').first);
      await pumpFrames(tester);

      expect(currentLocation(router), Routes.technicalDetails);
      expect(find.text('stub dettagli tecnici'), findsOneWidget);
    });

    testWidgets('without measurements, the speeds are a dash', (tester) async {
      await pumpHome(
        tester,
        status: const SyncedFailure(NetworkException('down')),
      );

      expect(find.text('Non risponde'), findsOneWidget);
      expect(find.textContaining('KB/s'), findsNothing);
    });
  });

  group('bottom bar', () {
    testWidgets('three tabs: Cerca, Download, Impostazioni', (tester) async {
      await pumpHome(tester, status: SyncedData(anEngineStatus()));

      final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect(bar.destinations, hasLength(3));
      expect(find.text('Rete'), findsNothing);
    });

    testWidgets('entering the Download tab re-reads the list', (tester) async {
      await pumpHome(tester);
      final reads = repository.downloadsReads;

      await tester.tap(find.byIcon(Icons.download_outlined));
      await pumpFrames(tester);

      expect(repository.downloadsReads, reads + 1);
    });

    testWidgets('entering the Impostazioni re-reads them from the engine', (
      tester,
    ) async {
      repository.preferencesAnswer = _preferences(minFreeSpaceMib: 5120);
      await pumpHome(tester, readsPreferences: true);
      // Someone else changed them, amuleapi's web interface.
      repository.preferencesAnswer = _preferences(minFreeSpaceMib: 1024);

      await tester.tap(find.text('Impostazioni'));
      await pumpFrames(tester);

      expect(find.textContaining('meno di 1 GB'), findsOneWidget);
      expect(find.textContaining('meno di 5 GB'), findsNothing);
    });
  });
}

EnginePreferences _preferences({required int minFreeSpaceMib}) =>
    anEnginePreferences(minFreeSpaceMib: minFreeSpaceMib);
