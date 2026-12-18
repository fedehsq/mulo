import 'dart:async';

import 'package:amule_api/amule_api.dart';
import 'package:amule_api/testing.dart';
import 'package:amule_engine/models.dart';
import 'package:amule_engine/testing.dart';
import 'package:flutter/widgets.dart' as widgets show debugOnRebuildDirtyWidget;
import 'package:material_ui/material_ui.dart';
import 'package:mule/config/engine_config.dart';
import 'package:mule/main.dart';
import 'package:go_router/go_router.dart';
import 'package:mule/providers/amule_providers.dart';
import 'package:mule/providers/app_router.dart';
import 'package:mule/providers/retry_policy.dart';
import 'package:mule/router/router.dart';
import 'package:mule/router/routes.dart';
import 'package:mule/screens/technical_details/technical_details_screen.dart';
import 'package:mule/screens/technical_details/widgets/server_tile.dart';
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

/// A reconnection that fails with an error that is not the engine's.
class _BrokenReconnect extends _FixedStatus {
  _BrokenReconnect(super.value);

  @override
  Future<ReconnectOutcome> reconnect() async => throw StateError('broken');
}

class _NoPreferences extends EnginePreferencesController {
  @override
  Future<Never> build() => Completer<Never>().future;
}

Future<FakeEngineRepository> _pumpScreen(
  WidgetTester tester,
  SyncedValue<EngineStatus> status, {
  List<Ed2kServer> servers = const [],
  AmuleException? serversFailure,
  bool brokenReconnect = false,
}) async {
  // Tall enough to build the whole screen: the `ListView` is lazy, and an
  // off-screen card does not exist for it.
  tester.view
    ..physicalSize = const Size(800, 4000)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final repository = FakeEngineRepository()
    ..serversAnswer = serversFailure ?? servers;
  final search = SearchService(repository: repository);
  addTearDown(search.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        engineStatusProvider.overrideWith(
          () =>
              brokenReconnect ? _BrokenReconnect(status) : _FixedStatus(status),
        ),
        ...engineOverrides(search: search, repository: repository),
      ],
      retry: noAutomaticRetry,
      child: localizedApp(const TechnicalDetailsScreen()),
    ),
  );
  await pumpFrames(tester);
  return repository;
}

/// The colour [text] is written in: it is what tells two states apart.
Color? _colorOf(WidgetTester tester, String text) =>
    tester.widget<Text>(find.text(text).first).style?.color;

void main() {
  group('the state in plain words', () {
    testWidgets('connected: «Connesso», in green', (tester) async {
      await _pumpScreen(tester, SyncedData(anEngineStatus()));

      expect(find.text('Connesso'), findsWidgets);
      expect(find.text('Sei collegato: puoi cercare e scaricare.'), findsOne);
      expect(_colorOf(tester, 'Connesso'), AppTokens.success);
    });

    // The intermediate state («Funziona, ma può essere più lento») is gone:
    // for whoever uses the app connected is connected, however it is.
    final connectedAnyway = <String, EngineStatus>{
      'LowID': anEngineStatus(highId: false),
      'Kad firewalled': anEngineStatus(firewalledTcp: true),
      'Kad only': anEngineStatus(ed2kState: Ed2kConnectionState.disconnected),
    };

    // Firewalled on both networks: the sentence and the pill stay «Connesso»,
    // but the quality badge says so, in yellow. It used to say «Connesso»
    // there too, and the quality was not true.
    final limited = <String, EngineStatus>{
      'LowID and Kad firewalled': anEngineStatus(
        highId: false,
        firewalledTcp: true,
      ),
      'eD2k only, on LowID': anEngineStatus(
        kadState: KadConnectionState.disabled,
        highId: false,
      ),
    };
    limited.forEach((name, status) {
      testWidgets('$name: connected, but the quality is limited', (
        tester,
      ) async {
        await _pumpScreen(tester, SyncedData(status));

        expect(find.text('Sei collegato: puoi cercare e scaricare.'), findsOne);
        expect(_colorOf(tester, 'Connesso'), AppTokens.success);
        expect(find.text('Connessione limitata'), findsOneWidget);
        expect(_colorOf(tester, 'Connessione limitata'), AppTokens.warning);
      });
    });
    connectedAnyway.forEach((name, status) {
      testWidgets('$name: green «Connesso», not a yellow', (tester) async {
        await _pumpScreen(tester, SyncedData(status));

        expect(_colorOf(tester, 'Connesso'), AppTokens.success);
        expect(find.text('Funziona'), findsNothing);
        expect(find.textContaining('più lento'), findsNothing);
        expect(find.text('Connessione limitata'), findsNothing);
      });
    });

    testWidgets('connecting', (tester) async {
      await _pumpScreen(
        tester,
        SyncedData(
          anEngineStatus(
            ed2kState: Ed2kConnectionState.connecting,
            kadState: KadConnectionState.connecting,
          ),
        ),
      );

      expect(find.text('Mi sto collegando'), findsWidgets);
      expect(find.textContaining('devi fare niente'), findsOneWidget);
      expect(_colorOf(tester, 'Mi sto collegando'), AppTokens.info);
    });

    testWidgets('not connected, and what to do', (tester) async {
      await _pumpScreen(
        tester,
        SyncedData(
          anEngineStatus(
            ed2kState: Ed2kConnectionState.disconnected,
            kadState: KadConnectionState.disabled,
          ),
        ),
      );

      expect(find.text('Non collegato'), findsWidgets);
      expect(find.text('Non sei collegato'), findsOneWidget);
      expect(find.textContaining('Controlla la connessione'), findsOneWidget);
      expect(_colorOf(tester, 'Non collegato'), AppTokens.danger);
    });

    testWidgets('the daemon not attached is not an Internet problem', (
      tester,
    ) async {
      await _pumpScreen(tester, SyncedData(anEngineStatus(ecConnected: false)));

      expect(find.text('Non pronto'), findsOneWidget);
      expect(find.text('Il motore non è pronto'), findsOneWidget);
      expect(find.textContaining('Controlla la connessione'), findsNothing);
      expect(find.text('Riprova a collegarti'), findsNothing);
    });

    testWidgets('engine dead: says so, and does not say connected', (
      tester,
    ) async {
      await _pumpScreen(tester, const SyncedFailure(NetworkException('down')));

      expect(find.text('Non risponde'), findsOneWidget);
      expect(find.text('Il motore non risponde'), findsOneWidget);
      expect(find.text('Connesso'), findsNothing);
    });

    testWidgets('no health check nor unmeasured sentences', (tester) async {
      await _pumpScreen(tester, SyncedData(anEngineStatus()));

      for (final claim in [
        'Controllo di salute',
        'Visibile a tutti',
        'In tempo reale',
        'Priorità in coda',
        'Velocità di ricerca',
      ]) {
        expect(
          find.text(claim, skipOffstage: false),
          findsNothing,
          reason: claim,
        );
      }
    });
  });

  group('the details for whoever wants to understand', () {
    testWidgets('eD2k and Kad in full: here LowID is named', (tester) async {
      await _pumpScreen(
        tester,
        SyncedData(anEngineStatus(highId: false, firewalledTcp: true)),
      );

      expect(find.textContaining('eD2k: connesso'), findsOneWidget);
      expect(find.textContaining('LowID'), findsOneWidget);
      expect(find.text('Kad: connesso (dietro firewall)'), findsOneWidget);
      expect(find.textContaining('anti-fake'), findsOneWidget);
    });

    // The engine may not say whether Kad is firewalled: the row said
    // «dietro firewall» anyway, against the quality that counts it open.
    testWidgets('Kad connected without a known firewall: no mode', (
      tester,
    ) async {
      await _pumpScreen(
        tester,
        SyncedData(anEngineStatus(highId: false, firewalledTcp: null)),
      );

      expect(find.text('Kad: connesso'), findsOneWidget);
      expect(find.textContaining('firewall'), findsNothing);
      expect(find.text('Connessione limitata'), findsNothing);
    });

    testWidgets(
      'with the engine running the restart is not here: it is in Impostazioni',
      (tester) async {
        await _pumpScreen(tester, SyncedData(anEngineStatus()));

        expect(find.text('Riavvia', skipOffstage: false), findsNothing);
        expect(find.text('Ferma il motore', skipOffstage: false), findsNothing);
      },
    );
  });

  group('engine stopped on purpose, with the real router', () {
    GoRouter? lastRouter;

    Future<FakeEngineGateway> pumpApp(
      WidgetTester tester,
      EngineLifecycle lifecycle, {
      bool viaHeaderPill = false,
    }) async {
      tester.binding.platformDispatcher.localesTestValue = const [testLocale];
      addTearDown(tester.binding.platformDispatcher.clearLocalesTestValue);
      final gateway = FakeEngineGateway(lifecycle: lifecycle);
      final router = createRouter();
      addTearDown(router.dispose);
      lastRouter = router;
      final repository = FakeEngineRepository();
      final service = EngineSyncService(repository: repository);
      addTearDown(service.dispose);
      final search = SearchService(repository: repository);
      addTearDown(search.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appRouterProvider.overrideWithValue(router),
            ...engineOverrides(sync: service, gateway: gateway, search: search),
            enginePreferencesControllerProvider.overrideWith(
              _NoPreferences.new,
            ),
          ],
          retry: noAutomaticRetry,
          child: const App(),
        ),
      );
      await pumpFrames(tester);
      if (viaHeaderPill) {
        // From the home, as whoever uses the app does: it is the home that changes tab.
        await tester.tap(find.byType(NetworkStatusPill).first);
      } else {
        unawaited(router.push(Routes.technicalDetails));
      }
      await pumpFrames(tester);
      expect(currentLocation(router), Routes.technicalDetails);
      return gateway;
    }

    /// Only what is in the details: the home stays mounted below.
    Finder onScreen(Finder matching) => find.descendant(
      of: find.byType(TechnicalDetailsScreen),
      matching: matching,
    );

    testWidgets('waiting for Wi-Fi: says so, with no errors', (tester) async {
      await pumpApp(
        tester,
        const EngineLifecycle(phase: EngineRunPhase.waitingForWifi),
      );

      expect(
        onScreen(find.text('Aspetto il Wi-Fi: poi riparto da solo')),
        findsOneWidget,
      );
      expect(onScreen(find.textContaining('hotspot')), findsOneWidget);
      expect(onScreen(find.text('Non risponde')), findsNothing);
    });

    testWidgets('stopped by the user: says why, not «attendi»', (tester) async {
      await pumpApp(
        tester,
        const EngineLifecycle(phase: EngineRunPhase.stopped),
      );

      expect(onScreen(find.text('Fermo')), findsOneWidget);
      expect(onScreen(find.text('Il motore è fermo')), findsOneWidget);
      expect(onScreen(find.textContaining('un attimo')), findsNothing);
      // Nobody reads or touches servers and nodes, with the engine stopped.
      expect(onScreen(find.text('Server eD2k')), findsNothing);
      expect(onScreen(find.text('Rete Kad')), findsNothing);
    });

    // The text says «tocca Riavvia»: without the button it was an instruction
    // with nothing to grab, and whoever came from the pill had to look for it in Impostazioni.
    for (final lifecycle in const [
      EngineLifecycle(phase: EngineRunPhase.stopped),
      EngineLifecycle(
        phase: EngineRunPhase.failed,
        failure: EngineFailure.gaveUp,
      ),
    ]) {
      testWidgets('${lifecycle.phase.name}: «Riavvia» is there and restarts', (
        tester,
      ) async {
        final gateway = await pumpApp(tester, lifecycle);

        await tester.tap(onScreen(find.text('Riavvia')));
        await pumpFrames(tester);

        expect(gateway.startEngineCalls, 1);
      });
    }

    // On the desktop nobody restarts the engine: the button called a
    // `startEngine` that does nothing. The text says to reopen the app.
    testWidgets('desktop, failed: no «Riavvia», the app is reopened', (
      tester,
    ) async {
      await pumpApp(
        tester,
        const EngineLifecycle(
          phase: EngineRunPhase.failed,
          failure: EngineFailure.gaveUp,
          nativeControlAvailable: false,
        ),
      );

      expect(onScreen(find.text('Riavvia')), findsNothing);
      expect(
        onScreen(find.textContaining('Chiudi l\'app e riaprila.')),
        findsOneWidget,
      );
    });

    testWidgets('waiting for any Wi-Fi: nothing to tap', (tester) async {
      await pumpApp(
        tester,
        const EngineLifecycle(phase: EngineRunPhase.waitingForWifi),
      );

      expect(onScreen(find.text('Riavvia')), findsNothing);
      expect(onScreen(find.text('Vai all\'interruttore')), findsNothing);
    });

    testWidgets('metered Wi-Fi: leads to the switch, in Impostazioni', (
      tester,
    ) async {
      await pumpApp(
        tester,
        const EngineLifecycle(
          phase: EngineRunPhase.waitingForWifi,
          onMeteredWifi: true,
        ),
        viaHeaderPill: true,
      );
      final router = lastRouter!;

      await tester.tap(onScreen(find.text('Vai all\'interruttore')));
      await pumpFrames(tester);

      expect(currentLocation(router), Routes.home);
      final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect(bar.selectedIndex, 2);
    });

    testWidgets(
      'given up after too many crashes: does not stay on «in avvio»',
      (tester) async {
        await pumpApp(
          tester,
          const EngineLifecycle(
            phase: EngineRunPhase.failed,
            failure: EngineFailure.gaveUp,
          ),
        );

        expect(onScreen(find.text('Non parte')), findsOneWidget);
        expect(onScreen(find.text('In avvio')), findsNothing);
        expect(
          onScreen(find.textContaining('Ci ho provato più volte')),
          findsOneWidget,
        );
      },
    );
  });

  group('reconnect button', () {
    Future<FakeEngineRepository> pumpWithService(
      WidgetTester tester,
      void Function(FakeEngineRepository) arrange,
    ) async {
      final repository = FakeEngineRepository();
      arrange(repository);
      final service = EngineSyncService(repository: repository);
      addTearDown(service.dispose);
      final search = SearchService(repository: repository);
      addTearDown(search.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...engineOverrides(
              sync: service,
              search: search,
              repository: repository,
            ),
          ],
          retry: noAutomaticRetry,
          child: localizedApp(const TechnicalDetailsScreen()),
        ),
      );
      // The screen watches the state: it is read here, with the service not
      // started.
      await service.refreshStatus();
      await pumpFrames(tester);
      return repository;
    }

    Future<void> tapReconnect(WidgetTester tester) async {
      final button = find.text('Riprova a collegarti', skipOffstage: false);
      await tester.ensureVisible(button);
      await tester.pump();
      await tester.tap(button);
      await pumpFrames(tester);
    }

    final noButton = <String, SyncedValue<EngineStatus>>{
      'with the networks connected': SyncedData(anEngineStatus()),
      'on LowID': SyncedData(anEngineStatus(highId: false)),
      'while connecting': SyncedData(
        anEngineStatus(
          ed2kState: Ed2kConnectionState.connecting,
          kadState: KadConnectionState.connecting,
        ),
      ),
      'with the service not answering': const SyncedFailure(
        NetworkException('down'),
      ),
    };
    noButton.forEach((name, status) {
      testWidgets('does not appear $name', (tester) async {
        await _pumpScreen(tester, status);

        expect(find.byType(FilledButton), findsNothing);
      });
    });

    testWidgets('appears with the networks down', (tester) async {
      await _pumpScreen(
        tester,
        SyncedData(
          anEngineStatus(
            ed2kState: Ed2kConnectionState.disconnected,
            kadState: KadConnectionState.disabled,
          ),
        ),
      );

      expect(find.byType(FilledButton), findsOneWidget);
      expect(find.text('Problemi di collegamento?'), findsOneWidget);
    });

    FakeEngineRepository disconnected(FakeEngineRepository repository) =>
        repository
          ..statusAnswer = anEngineStatus(
            ed2kState: Ed2kConnectionState.disconnected,
            kadState: KadConnectionState.disabled,
          );

    Future<FakeEngineRepository> pumpDisconnected(
      WidgetTester tester, {
      AmuleException? failure,
    }) async {
      final repository = await pumpWithService(tester, (repository) {
        disconnected(repository).commandFailure = failure;
      });
      // The automatic reconnection of the first read is not what is tested.
      repository.connectCalls.clear();
      return repository;
    }

    testWidgets('with the networks down it asks and says so', (tester) async {
      final repository = await pumpDisconnected(tester);

      await tapReconnect(tester);

      expect(repository.connectCalls, [NetworkSelection.both]);
      expect(find.textContaining('Ci riprovo'), findsOneWidget);
    });

    testWidgets(
      'an error is not swallowed: says so and the button comes back',
      (tester) async {
        await pumpDisconnected(tester, failure: const NetworkException('down'));

        await tapReconnect(tester);

        expect(find.textContaining('Non ci sono riuscito'), findsOneWidget);
        final button = tester.widget<FilledButton>(find.byType(FilledButton));
        expect(button.onPressed, isNotNull);
      },
    );

    testWidgets(
      'an error that is not the engine\'s does not turn off the button',
      (tester) async {
        await _pumpScreen(
          tester,
          SyncedData(
            anEngineStatus(
              ed2kState: Ed2kConnectionState.disconnected,
              kadState: KadConnectionState.disabled,
            ),
          ),
          brokenReconnect: true,
        );

        // The error rises up to the zone, as in production: here it is looked at.
        final errors = <Object>[];
        await runZonedGuarded(
          () => tapReconnect(tester),
          (error, _) => errors.add(error),
        );

        expect(errors, [isA<StateError>()]);
        final button = tester.widget<FilledButton>(find.byType(FilledButton));
        expect(button.onPressed, isNotNull);
      },
    );

    testWidgets('if meanwhile it is connecting, says so', (tester) async {
      final repository = await pumpDisconnected(tester);
      repository.statusAnswer = anEngineStatus(
        ed2kState: Ed2kConnectionState.connecting,
        kadState: KadConnectionState.connecting,
      );

      await tapReconnect(tester);

      expect(find.textContaining('Sto già provando'), findsOneWidget);
      expect(find.textContaining('Sei già collegato'), findsNothing);
    });
  });

  group('the server list', () {
    final servers = [
      // The same address as the status: it is the one connected to.
      anEd2kServer(
        ecid: 1,
        name: 'ed2k-rust',
        address: '85.17.116.222:6082',
        priority: ServerPriority.high,
      ),
      anEd2kServer(ecid: 2, name: 'Altro server', userCount: null, pingMs: 0),
    ];

    Future<FakeEngineRepository> pumpServers(WidgetTester tester) {
      return _pumpScreen(
        tester,
        SyncedData(anEngineStatus(serverAddress: '85.17.116.222:6082')),
        servers: servers,
      );
    }

    Finder tileOf(String name) =>
        find.ancestor(of: find.text(name), matching: find.byType(ServerTile));

    Future<void> tapIn(WidgetTester tester, Finder tile, String label) async {
      await tester.tap(find.descendant(of: tile, matching: find.text(label)));
      await pumpFrames(tester);
    }

    testWidgets('each server with its numbers, and the priority to look at', (
      tester,
    ) async {
      await pumpServers(tester);

      expect(find.text('Server eD2k'), findsOneWidget);
      expect(find.textContaining('la scelgo da solo'), findsOneWidget);
      expect(find.text('85.17.116.222:6082'), findsOneWidget);
      expect(find.text('Priorità alta'), findsOneWidget);
      expect(find.text('Priorità normale'), findsOneWidget);
      // Unknown users and ping are a dash, not a zero.
      final stats = tester.widget<Text>(
        find.descendant(
          of: tileOf('Altro server'),
          matching: find.textContaining('Utenti'),
        ),
      );
      expect(stats.data, startsWith('Utenti — · File '));
      expect(stats.data, endsWith(' · Ping —'));
    });

    testWidgets('the server connected to is marked, and without actions', (
      tester,
    ) async {
      await pumpServers(tester);

      final connected = tileOf('ed2k-rust');
      final other = tileOf('Altro server');
      expect(
        find.descendant(of: connected, matching: find.text('Collegato')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: other, matching: find.text('Collegato')),
        findsNothing,
      );
      expect(
        find.descendant(of: connected, matching: find.byType(TextButton)),
        findsNothing,
      );
    });

    testWidgets('while connecting it is not yet «Collegato»', (tester) async {
      await _pumpScreen(
        tester,
        SyncedData(
          anEngineStatus(
            ed2kState: Ed2kConnectionState.connecting,
            serverAddress: '85.17.116.222:6082',
          ),
        ),
        servers: servers,
      );

      expect(find.text('Collegato'), findsNothing);
    });

    testWidgets('«Collegati» asks for it, says so and re-reads the list', (
      tester,
    ) async {
      final repository = await pumpServers(tester);
      final reads = repository.serversReads;

      await tapIn(tester, tileOf('Altro server'), 'Collegati');

      expect(repository.commands, ['connectServer:2']);
      expect(find.textContaining('collegarmi a Altro server'), findsOneWidget);
      expect(repository.serversReads, greaterThan(reads));
    });

    testWidgets(
      '«Togli» asks for confirmation, and without it does not remove',
      (tester) async {
        final repository = await pumpServers(tester);

        await tapIn(tester, tileOf('Altro server'), 'Togli');
        expect(find.text('Togliere questo server?'), findsOneWidget);
        await tester.tap(find.text('No, tienilo'));
        await pumpFrames(tester);
        expect(repository.commands, isEmpty);

        await tapIn(tester, tileOf('Altro server'), 'Togli');
        await tester.tap(find.text('Sì, togli'));
        await pumpFrames(tester);
        expect(repository.commands, ['removeServer:2']);
        expect(find.text('Server tolto dalla lista.'), findsOneWidget);
      },
    );

    testWidgets('an engine refusal is told in its own words', (tester) async {
      final repository = await pumpServers(tester);
      repository.commandFailure = const EngineRejectedException(
        'server is busy',
        code: 'amuled_rejected',
      );

      await tapIn(tester, tileOf('Altro server'), 'Collegati');

      expect(
        find.text('Il motore ha rifiutato: server is busy'),
        findsOneWidget,
      );
    });

    testWidgets('another error is told in ours', (tester) async {
      final repository = await pumpServers(tester);
      repository.commandFailure = const NetworkException('socket closed');

      await tapIn(tester, tileOf('Altro server'), 'Collegati');

      // The technical message stays in the log: on screen, our sentence.
      expect(find.textContaining('socket closed'), findsNothing);
      expect(find.byType(SnackBar), findsOneWidget);
    });

    testWidgets('a server is added only with an IP and a port', (tester) async {
      final repository = await pumpServers(tester);

      await tester.tap(find.text('Aggiungi un server'));
      await pumpFrames(tester);
      final fields = find.byType(TextField);
      await tester.enterText(fields.first, 'server.example.org');
      await tester.tap(find.text('Aggiungi'));
      await pumpFrames(tester);
      expect(find.textContaining('Scrivi un IP e una porta'), findsOneWidget);
      expect(repository.commands, isEmpty);

      await tester.enterText(fields.first, '203.0.113.9:4661');
      await tester.enterText(fields.last, 'Nuovo');
      await tester.tap(find.text('Aggiungi'));
      await pumpFrames(tester);

      expect(repository.commands, ['addServer:203.0.113.9:4661:Nuovo']);
      expect(find.textContaining('Server aggiunto'), findsOneWidget);
    });

    testWidgets('the list updates from the usual URL, already written', (
      tester,
    ) async {
      final repository = await pumpServers(tester);

      await tester.tap(find.text('Aggiorna la lista da un URL'));
      await pumpFrames(tester);
      // The engine's source, not a copy written here.
      final url = engineConfig.serverMetUrls.first;
      expect(find.text(url), findsOneWidget);
      await tester.tap(find.text('Aggiorna').last);
      await pumpFrames(tester);

      expect(repository.commands, ['serverList:$url']);
    });

    testWidgets('a URL that is not http(s) does not start', (tester) async {
      final repository = await pumpServers(tester);

      await tester.tap(find.text('Aggiorna la lista da un URL'));
      await pumpFrames(tester);
      await tester.enterText(find.byType(TextField), 'ftp://x/server.met');
      await tester.tap(find.text('Aggiorna').last);
      await pumpFrames(tester);

      expect(find.textContaining('http:// o https://'), findsOneWidget);
      expect(repository.commands, isEmpty);
    });

    testWidgets('Kad: the nodes from the usual URL, with the warning', (
      tester,
    ) async {
      final repository = await pumpServers(tester);

      await tester.tap(find.text('Aggiorna i nodi da un URL'));
      await pumpFrames(tester);
      final url = engineConfig.nodesDatUrls.first;
      expect(find.text(url), findsOneWidget);
      expect(find.textContaining('Kad si ferma un momento'), findsOneWidget);
      await tester.tap(find.text('Aggiorna').last);
      await pumpFrames(tester);

      expect(repository.commands, ['kadNodes:$url']);
    });

    testWidgets('Kad: start from a node written by hand', (tester) async {
      final repository = await pumpServers(tester);

      await tester.tap(find.text('Avvia da un nodo'));
      await pumpFrames(tester);
      await tester.enterText(find.byType(TextField), '203.0.113.7:4672');
      await tester.tap(find.text('Avvia da un nodo').last);
      await pumpFrames(tester);

      expect(repository.commands, ['kadBootstrap:203.0.113.7:4672']);
      expect(find.text('Richiesta inviata al nodo.'), findsOneWidget);
    });

    testWidgets('an unreadable list says so, and is retried', (tester) async {
      final repository = await _pumpScreen(
        tester,
        SyncedData(anEngineStatus()),
        servers: const [],
        serversFailure: const NetworkException('down'),
      );
      expect(find.text('Riprova'), findsOneWidget);

      repository.serversAnswer = servers;
      await tester.tap(find.text('Riprova'));
      await pumpFrames(tester);

      expect(find.text('Altro server'), findsOneWidget);
    });
  });

  // The networks card watched the whole state: it rebuilt at every
  // speed read, which it does not write.
  testWidgets('a change of speeds alone does not rebuild the networks card', (
    tester,
  ) async {
    final repository = FakeEngineRepository()..statusAnswer = anEngineStatus();
    final sync = EngineSyncService(repository: repository);
    addTearDown(sync.dispose);
    final search = SearchService(repository: repository);
    addTearDown(search.dispose);
    await sync.refreshStatus();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...engineOverrides(
            sync: sync,
            search: search,
            repository: repository,
          ),
        ],
        retry: noAutomaticRetry,
        child: localizedApp(const TechnicalDetailsScreen()),
      ),
    );
    await pumpFrames(tester);

    final rebuilt = <String>{};
    widgets.debugOnRebuildDirtyWidget = (element, _) =>
        rebuilt.add(element.widget.runtimeType.toString());
    try {
      // Another read: equal networks but new objects, different speeds.
      final base = anEngineStatus();
      repository.statusAnswer = EngineStatus(
        ecConnected: base.ecConnected,
        searchAllSupported: base.searchAllSupported,
        ed2k: base.ed2k,
        kad: base.kad,
        downloadSpeedBytesPerSecond: 3 * 1024,
        uploadSpeedBytesPerSecond: 2 * 1024,
        tempFreeBytes: base.tempFreeBytes,
      );
      await sync.refreshStatus();
      await tester.pump();
    } finally {
      widgets.debugOnRebuildDirtyWidget = null;
    }

    // The positive check: the new speeds reached the provider the card
    // watches. Without it, the absence below would pass even if the
    // read had never reached the UI.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TechnicalDetailsScreen)),
    );
    expect(
      container
          .read(engineStatusProvider)
          .valueOrNull
          ?.downloadSpeedBytesPerSecond,
      3 * 1024,
    );
    expect(rebuilt, isNot(contains('_EngineDetailsCard')));
  });
}
