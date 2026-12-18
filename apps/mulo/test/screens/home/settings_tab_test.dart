import 'dart:convert';
import 'dart:io';

import 'package:amule_api/amule_api.dart';
import 'package:amule_api/testing.dart';
import 'package:amule_engine/models.dart';
import 'package:amule_engine/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mule/config/engine_config.dart';
import 'package:mule/providers/amule_providers.dart';
import 'package:mule/providers/retry_policy.dart';
import 'package:mule/screens/home/settings_tab.dart';
import 'package:mule/widgets/common/pill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../support/lan.dart';
import '../../support/localization.dart';
import '../../support/pump.dart';
import '../../support/harness.dart';

/// The switch of the row with this title: there are two, and swapping them
/// would let a test pass on the other one.
Finder switchOf(String title) => find.descendant(
  of: find
      .ancestor(
        of: find.text(title, skipOffstage: false),
        matching: find.byType(Row, skipOffstage: false),
      )
      .first,
  matching: find.byType(Switch, skipOffstage: false),
);

void main() {
  late FakeEngineGateway gateway;

  setUp(() => gateway = FakeEngineGateway());

  /// Real repository on the fake transport: it is the PATCH body that counts.
  Future<FakeTransport> pumpTab(
    WidgetTester tester, {
    int minFreeSpaceMebibytes = 5120,
    bool stopOnLowDiskSpace = true,
    int? tempFreeBytes,
    bool patchFails = false,
    bool readFails = false,
    bool Function()? readsFailNow,
    int maxDownloadKibibytesPerSecond = 0,
    int maxUploadKibibytesPerSecond = 0,
    VoidCallback? onOpenTechnicalDetails,
  }) async {
    // The engine sends back what it wrote, like `amuleapi`.
    var stops = stopOnLowDiskSpace;
    final transport = FakeTransport((options) {
      if (options.method == 'PATCH' && patchFails) {
        return const FakeResponse(statusCode: 503, body: {});
      }
      if (readFails || (readsFailNow?.call() ?? false)) {
        return const FakeResponse(statusCode: 503, body: {});
      }
      // Retrofit passes the body already as a map, from the DTO's toJson.
      if (options.data case {
        'files': {'stop_on_low_disk_space': final bool written},
      }) {
        stops = written;
      }
      final body = preferencesPayload(
        minFreeSpaceMebibytes: minFreeSpaceMebibytes,
        maxDownloadKibibytesPerSecond: maxDownloadKibibytesPerSecond,
        maxUploadKibibytesPerSecond: maxUploadKibibytesPerSecond,
        stopOnLowDiskSpace: stops,
      );
      return FakeResponse(body: body);
    });
    final repository = FakeEngineRepository()
      ..statusAnswer = anEngineStatus(tempFreeBytes: tempFreeBytes);
    final service = EngineSyncService(repository: repository);
    addTearDown(service.dispose);
    await service.refreshStatus();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...engineOverrides(
            sync: service,
            gateway: gateway,
            repository: AmuleRepository(
              apiClient: AmuleApiClient(dioWith(transport)),
              dio: dioWith(transport),
            ),
          ),
        ],
        retry: noAutomaticRetry,
        child: localizedApp(
          Scaffold(
            body: SettingsTabView(
              onOpenTechnicalDetails: onOpenTechnicalDetails ?? () {},
            ),
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    return transport;
  }

  group('space', () {
    testWidgets('no slider: there is nothing to choose', (tester) async {
      await pumpTab(tester);

      expect(find.byType(Slider, skipOffstage: false), findsNothing);
    });

    testWidgets('shows the measured free space', (tester) async {
      await pumpTab(tester, tempFreeBytes: 12 * 1024 * 1024 * 1024);

      expect(find.textContaining('Spazio libero: 12,00 GB'), findsOneWidget);
    });

    testWidgets('free space and stop sit on a single row', (tester) async {
      await pumpTab(tester, tempFreeBytes: 12 * 1024 * 1024 * 1024);

      // The row carrying the stop's title also carries the measurement and
      // the switch: they used to be two rows, one under the other.
      final row = find
          .ancestor(
            of: find.text('Mi fermo se lo spazio finisce', skipOffstage: false),
            matching: find.byType(Row, skipOffstage: false),
          )
          .first;
      expect(
        find.descendant(
          of: row,
          matching: find.textContaining('12,00 GB', skipOffstage: false),
        ),
        findsOneWidget,
      );
      expect(switchOf('Mi fermo se lo spazio finisce'), findsOneWidget);
    });

    testWidgets('without a measurement a dash, not a zero', (tester) async {
      await pumpTab(tester);

      expect(find.textContaining('Spazio libero: —.'), findsOneWidget);
      expect(find.textContaining(' 0 '), findsNothing);
    });

    testWidgets('names the threshold read from the engine', (tester) async {
      await pumpTab(tester, minFreeSpaceMebibytes: 5120);

      expect(find.textContaining('meno di 5 GB'), findsOneWidget);
    });

    testWidgets(
      'if the engine does not stop at the threshold, does not name it',
      (tester) async {
        await pumpTab(
          tester,
          stopOnLowDiskSpace: false,
          tempFreeBytes: 12 * 1024 * 1024 * 1024,
        );

        expect(find.textContaining('meno di'), findsNothing);
        // The measurement stays: it says how much space there is even without the stop.
        expect(find.text('Spazio libero: 12,00 GB'), findsOneWidget);
      },
    );
  });

  testWidgets('an unsaved profile says so', (tester) async {
    await pumpTab(tester, patchFails: true);

    final balanced = find.text('Bilanciata');
    await tester.ensureVisible(balanced);
    await tester.pump();
    await tester.tap(balanced);
    await pumpFrames(tester);

    expect(find.textContaining('Non sono riuscito a salvare'), findsOneWidget);
  });

  group('limits that are no profile', () {
    testWidgets('are told with their values', (tester) async {
      await pumpTab(
        tester,
        maxDownloadKibibytesPerSecond: 1000,
        maxUploadKibibytesPerSecond: 0,
      );

      final custom = find.text('Limiti personalizzati');
      await tester.ensureVisible(custom);
      await tester.pump();
      expect(custom, findsOneWidget);
      // The thousands separator is `intl`'s to know; zero is not «0 KB/s».
      expect(find.textContaining('in arrivo 1.000 KB/s'), findsOneWidget);
      expect(find.textContaining('in uscita nessun limite'), findsOneWidget);
    });

    testWidgets('a real profile does not show the card', (tester) async {
      await pumpTab(
        tester,
        maxDownloadKibibytesPerSecond: 2048,
        maxUploadKibibytesPerSecond: 256,
      );

      expect(
        find.text('Limiti personalizzati', skipOffstage: false),
        findsNothing,
      );
    });
  });

  testWidgets('failed read: says so, and does not invent a value', (
    tester,
  ) async {
    await pumpTab(tester, readFails: true);

    expect(find.textContaining('Non riesco a leggere'), findsOneWidget);
    expect(find.textContaining('5 GB'), findsNothing);
    // The free space comes from the status, not from the settings: it stays,
    // but the switch does not, because its value is unknown.
    expect(
      find.textContaining('Spazio libero', skipOffstage: false),
      findsOneWidget,
    );
    // Without a switch the title does not promise a stop that is unknown.
    expect(
      find.text('Mi fermo se lo spazio finisce', skipOffstage: false),
      findsNothing,
    );
    expect(
      find.text('Spazio per i download', skipOffstage: false),
      findsOneWidget,
    );
    expect(switchOf('Spazio per i download'), findsNothing);
  });

  testWidgets('a failed re-read leaves the previous value on screen', (
    tester,
  ) async {
    // The tab re-reads at every entry: a passing error hid the switch and
    // the limits at every visit, until a new attempt.
    var readsFail = false;
    await pumpTab(tester, readsFailNow: () => readsFail);
    readsFail = true;
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SettingsTabView)),
    );
    container.read(enginePreferencesControllerProvider.notifier).retry();
    await pumpFrames(tester);

    // The re-read really failed: without this, the test would pass even if
    // it had never started.
    expect(
      container.read(enginePreferencesControllerProvider).hasError,
      isTrue,
    );

    expect(
      find.text('Mi fermo se lo spazio finisce', skipOffstage: false),
      findsOneWidget,
    );
    expect(find.textContaining('Non riesco a leggere'), findsNothing);
  });

  testWidgets('only the switches that do something remain', (tester) async {
    await pumpTab(tester);

    expect(find.byType(Switch, skipOffstage: false), findsNWidgets(2));
    expect(
      find.text('Scarica solo con Wi-Fi', skipOffstage: false),
      findsOneWidget,
    );
    expect(
      find.text('Mi fermo se lo spazio finisce', skipOffstage: false),
      findsOneWidget,
    );
    expect(
      find.text('Scarica a schermo spento', skipOffstage: false),
      findsNothing,
    );
    expect(
      find.text('Protezione Anti-Fake', skipOffstage: false),
      findsNothing,
    );
  });

  testWidgets('the footer opens the licence page', (tester) async {
    // The licence texts the artifacts must carry are reached from here: the
    // only way into them in the app.
    await pumpTab(tester);

    final button = find.text('Licenze open source');
    await tester.dragUntilVisible(
      button,
      find.byType(ListView),
      const Offset(0, -200),
    );
    await tester.pump();
    await tester.tap(button);
    await pumpFrames(tester);

    expect(find.byType(LicensePage), findsOneWidget);
  });

  group('Wi-Fi only', () {
    Future<Switch> theSwitch(WidgetTester tester) async {
      final finder = switchOf('Scarica solo con Wi-Fi');
      await tester.ensureVisible(finder);
      await tester.pump();
      return tester.widget<Switch>(finder);
    }

    testWidgets('shows the value kept by the native side, not one of its own', (
      tester,
    ) async {
      gateway.lifecycleNotifier.value = const EngineLifecycle(
        phase: EngineRunPhase.running,
        wifiOnly: false,
      );
      await pumpTab(tester);

      expect((await theSwitch(tester)).value, isFalse);
    });

    testWidgets(
      'turning it off reaches the native side and warns about mobile data',
      (tester) async {
        await pumpTab(tester);
        expect((await theSwitch(tester)).value, isTrue);

        await tester.tap(switchOf('Scarica solo con Wi-Fi'));
        await pumpFrames(tester);

        expect(gateway.wifiOnlyCalls, [false]);
        expect((await theSwitch(tester)).value, isFalse);
        expect(find.textContaining('consumare i dati mobili'), findsOneWidget);
      },
    );

    testWidgets('a native refusal says so, and does not warn about data', (
      tester,
    ) async {
      gateway.acceptsWifiOnly = false;
      await pumpTab(tester);
      await theSwitch(tester);

      await tester.tap(switchOf('Scarica solo con Wi-Fi'));
      await pumpFrames(tester);

      expect(gateway.wifiOnlyCalls, [false]);
      expect((await theSwitch(tester)).value, isTrue);
      expect(find.textContaining('resta com\'era'), findsOneWidget);
      expect(find.textContaining('consumare i dati mobili'), findsNothing);
    });

    testWidgets('turning it on has nothing to warn about', (tester) async {
      gateway.lifecycleNotifier.value = const EngineLifecycle(
        phase: EngineRunPhase.running,
        wifiOnly: false,
      );
      await pumpTab(tester);
      await theSwitch(tester);

      await tester.tap(switchOf('Scarica solo con Wi-Fi'));
      await pumpFrames(tester);

      expect(gateway.wifiOnlyCalls, [true]);
      expect(find.textContaining('consumare i dati mobili'), findsNothing);
    });

    testWidgets('where there is nothing to decide it is not shown', (
      tester,
    ) async {
      gateway.lifecycleNotifier.value = const EngineLifecycle(
        phase: EngineRunPhase.running,
        nativeControlAvailable: false,
      );
      await pumpTab(tester);

      // The low-space stop stays: it is the engine's, not the native side's.
      expect(find.byType(Switch, skipOffstage: false), findsOneWidget);
      expect(
        find.text('Scarica solo con Wi-Fi', skipOffstage: false),
        findsNothing,
      );
      expect(
        find.text('Mi fermo se lo spazio finisce', skipOffstage: false),
        findsOneWidget,
      );
    });
  });

  group('background keep-alive', () {
    const title = 'Continua a scaricare a schermo spento';

    Future<Switch> theSwitch(WidgetTester tester) async {
      final finder = switchOf(title);
      await tester.ensureVisible(finder);
      await tester.pump();
      return tester.widget<Switch>(finder);
    }

    testWidgets('not shown where the gateway does not offer it', (
      tester,
    ) async {
      await pumpTab(tester);

      expect(find.text(title, skipOffstage: false), findsNothing);
    });

    testWidgets('offered by capability, with the value the native side keeps', (
      tester,
    ) async {
      gateway.lifecycleNotifier.value = const EngineLifecycle(
        phase: EngineRunPhase.running,
        backgroundKeepAliveAvailable: true,
      );
      await pumpTab(tester);
      expect((await theSwitch(tester)).value, isFalse);
      // The cost is said next to the switch, not after.
      expect(find.textContaining('più batteria'), findsOneWidget);

      await tester.tap(switchOf(title));
      await pumpFrames(tester);

      expect(gateway.keepAliveCalls, [true]);
      expect((await theSwitch(tester)).value, isTrue);
    });

    testWidgets('a native refusal leaves it as it was, and says so', (
      tester,
    ) async {
      gateway
        ..acceptsKeepAlive = false
        ..lifecycleNotifier.value = const EngineLifecycle(
          phase: EngineRunPhase.running,
          backgroundKeepAliveAvailable: true,
        );
      await pumpTab(tester);
      await theSwitch(tester);

      await tester.tap(switchOf(title));
      await pumpFrames(tester);

      expect(gateway.keepAliveCalls, [true]);
      expect((await theSwitch(tester)).value, isFalse);
      expect(find.textContaining('resta com\'era'), findsOneWidget);
    });
  });

  group('low-space stop', () {
    const title = 'Mi fermo se lo spazio finisce';

    Future<Switch> theSwitch(WidgetTester tester) async {
      final finder = switchOf(title);
      await tester.ensureVisible(finder);
      await tester.pump();
      return tester.widget<Switch>(finder);
    }

    Future<void> toggle(WidgetTester tester) async {
      await theSwitch(tester);
      await tester.tap(switchOf(title));
      await pumpFrames(tester);
    }

    // Only the PATCHes carry a body: the reads do not.
    List<Object?> patches(FakeTransport transport) => transport.requestBodies;

    testWidgets(
      'turning it off asks first, and without confirmation changes nothing',
      (tester) async {
        final transport = await pumpTab(tester);

        await toggle(tester);
        expect(find.text('Togliere il limite di spazio?'), findsOneWidget);
        expect(find.textContaining('potrebbero rovinarsi'), findsOneWidget);
        await tester.tap(find.text('Lascia acceso'));
        await pumpFrames(tester);

        expect(patches(transport), isEmpty);
        expect((await theSwitch(tester)).value, isTrue);
      },
    );

    testWidgets(
      'confirmed, it reaches the engine and the threshold is no longer named',
      (tester) async {
        final transport = await pumpTab(tester);
        expect(find.textContaining('meno di', skipOffstage: false), findsOne);

        await toggle(tester);
        await tester.tap(find.text('Togli il limite'));
        await pumpFrames(tester);

        expect(patches(transport), [
          {
            'files': {'stop_on_low_disk_space': false},
          },
        ]);
        expect((await theSwitch(tester)).value, isFalse);
        expect(
          find.textContaining('meno di', skipOffstage: false),
          findsNothing,
        );
      },
    );

    testWidgets('turning it on has nothing to warn about', (tester) async {
      final transport = await pumpTab(tester, stopOnLowDiskSpace: false);

      await toggle(tester);

      expect(find.text('Togliere il limite di spazio?'), findsNothing);
      expect(patches(transport), [
        {
          'files': {'stop_on_low_disk_space': true},
        },
      ]);
      expect((await theSwitch(tester)).value, isTrue);
    });

    testWidgets('an engine refusal puts it back as it was, and says so', (
      tester,
    ) async {
      await pumpTab(tester, patchFails: true);

      await toggle(tester);
      await tester.tap(find.text('Togli il limite'));
      await pumpFrames(tester);

      expect((await theSwitch(tester)).value, isTrue);
      expect(
        find.textContaining('Non sono riuscito a salvare'),
        findsOneWidget,
      );
    });
  });

  group('save folder', () {
    testWidgets('no choice: Download/Mulo, automatic, and it can be changed', (
      tester,
    ) async {
      await pumpTab(tester);

      expect(find.text('Memoria interna > Download > Mulo'), findsOneWidget);
      expect(find.text('Automatico'), findsOneWidget);
      expect(find.text('Cambia'), findsOneWidget);
      expect(find.text('Ripristina'), findsNothing);
      // On the row's right edge, like the switch below: the Flexible
      // left it mid-row.
      final row = find
          .ancestor(of: find.text('Automatico'), matching: find.byType(Row))
          .first;
      expect(
        tester.getTopRight(find.byType(Pill).first).dx,
        tester.getTopRight(row).dx,
      );
    });

    testWidgets('chosen: its name, and one can go back', (tester) async {
      gateway.saveFolderNotifier.value = const SaveFolder(
        kind: SaveFolderKind.chosen,
        name: 'Film',
      );
      await pumpTab(tester);

      expect(find.text('Film'), findsOneWidget);
      expect(find.text('Automatico'), findsNothing);
      expect(find.textContaining('Non trovo più'), findsNothing);

      await tester.tap(find.text('Ripristina'));
      await pumpFrames(tester);

      expect(gateway.folderResets, 1);
      expect(find.text('Memoria interna > Download > Mulo'), findsOneWidget);
      expect(find.text('Ripristina'), findsNothing);
    });

    testWidgets('chosen and lost: says so, and says where the files go', (
      tester,
    ) async {
      gateway.saveFolderNotifier.value = const SaveFolder(
        kind: SaveFolderKind.unavailable,
        name: 'Film',
      );
      await pumpTab(tester);

      expect(find.text('Film'), findsOneWidget);
      expect(
        find.text(
          'Non trovo più la cartella che hai scelto: per ora salvo in Download > Mulo, e se ricompare torno a usarla.',
        ),
        findsOneWidget,
      );
      expect(find.text('Ripristina'), findsOneWidget);
    });

    testWidgets('«Cambia» opens the picker, and the choice shows', (
      tester,
    ) async {
      gateway.folderChoice = const SaveFolder(
        kind: SaveFolderKind.chosen,
        name: 'Film',
      );
      await pumpTab(tester);

      await tester.tap(find.text('Cambia'));
      await pumpFrames(tester);

      expect(find.text('Film'), findsOneWidget);
    });

    testWidgets('a folder Android does not grant says so', (tester) async {
      gateway.folderUsable = false;
      await pumpTab(tester);

      await tester.tap(find.text('Cambia'));
      await pumpFrames(tester);

      expect(find.textContaining('Non posso usare'), findsOneWidget);
    });

    testWidgets('where there is nothing to choose there are no buttons', (
      tester,
    ) async {
      gateway.saveFolderNotifier.value = const SaveFolder.fixed();
      await pumpTab(tester);

      expect(find.text('Cambia'), findsNothing);
      expect(find.text('Ripristina'), findsNothing);
    });

    testWidgets('desktop: the real path, not Android\'s sentence', (
      tester,
    ) async {
      gateway.saveFolderNotifier.value = const SaveFolder(
        kind: SaveFolderKind.downloads,
        path: '/Users/x/Downloads/Mulo',
        canChoose: false,
      );
      await pumpTab(tester);

      expect(find.text('/Users/x/Downloads/Mulo'), findsOneWidget);
      expect(find.text('Memoria interna > Download > Mulo'), findsNothing);
      expect(find.textContaining('Non posso scrivere'), findsNothing);
      expect(find.text('Cambia'), findsNothing);
    });

    testWidgets('desktop: the folder is chosen, as on Android', (tester) async {
      gateway
        ..saveFolderNotifier.value = const SaveFolder(
          kind: SaveFolderKind.downloads,
          path: '/Users/x/Downloads/Mulo',
        )
        ..folderChoice = const SaveFolder(
          kind: SaveFolderKind.chosen,
          name: 'Film',
          path: '/Volumes/Disco/Film',
        );
      await pumpTab(tester);

      await tester.tap(find.text('Cambia'));
      await pumpFrames(tester);

      expect(find.text('/Volumes/Disco/Film'), findsOneWidget);
      expect(find.text('Automatico'), findsNothing);
      expect(find.text('Ripristina'), findsOneWidget);
    });

    testWidgets('desktop, Downloads denied: the fallback shows and is told', (
      tester,
    ) async {
      gateway.saveFolderNotifier.value = const SaveFolder(
        kind: SaveFolderKind.fallback,
        path: '/Users/x/Library/Application Support/Mulo/amule/Incoming',
        canChoose: false,
      );
      await pumpTab(tester);

      expect(
        find.text('/Users/x/Library/Application Support/Mulo/amule/Incoming'),
        findsOneWidget,
      );
      expect(
        find.text(
          "Non posso scrivere nella cartella Download, quindi salvo qui. Se mi dai l'accesso, al prossimo avvio torno a usarla.",
        ),
        findsOneWidget,
      );
      expect(find.text('Automatico'), findsNothing);
      expect(find.text('Cambia'), findsNothing);
    });

    testWidgets(
      'desktop, fallback without a choice: no «Ripristina», which would '
      'do nothing',
      (tester) async {
        gateway.saveFolderNotifier.value = const SaveFolder(
          kind: SaveFolderKind.fallback,
          path: '/Users/x/Library/Application Support/Mulo/amule/Incoming',
        );
        await pumpTab(tester);

        expect(find.text('Cambia'), findsOneWidget);
        expect(find.text('Ripristina'), findsNothing);
      },
    );

    testWidgets('iOS: the app\'s folder in Files, with nothing to choose', (
      tester,
    ) async {
      // Before phase 5 the row said Android's «Memoria interna > …», with a
      // «Cambia» that did nothing on the iPhone.
      gateway.saveFolderNotifier.value = const SaveFolder(
        kind: SaveFolderKind.appDocuments,
        canChoose: false,
      );
      await pumpTab(tester);

      expect(find.text('File > Su iPhone > Mulo.'), findsOneWidget);
      expect(find.text('Memoria interna > Download > Mulo'), findsNothing);
      expect(find.text('Automatico'), findsNothing);
      expect(find.text('Cambia'), findsNothing);
    });

    testWidgets('iOS on an iPad: Files names the place after the iPad', (
      tester,
    ) async {
      gateway.saveFolderNotifier.value = const SaveFolder(
        kind: SaveFolderKind.appDocuments,
        canChoose: false,
        onIpad: true,
      );
      await pumpTab(tester);

      expect(find.text('File > Su iPad > Mulo.'), findsOneWidget);
      expect(find.text('File > Su iPhone > Mulo.'), findsNothing);
    });

    testWidgets('desktop, fallback with a choice: it can be forgotten', (
      tester,
    ) async {
      gateway.saveFolderNotifier.value = const SaveFolder(
        kind: SaveFolderKind.fallback,
        name: 'Film',
        path: '/Users/x/Library/Application Support/Mulo/amule/Incoming',
      );
      await pumpTab(tester);

      expect(find.text('Ripristina'), findsOneWidget);
    });

    testWidgets('desktop, copies halted by an unreadable ledger: says so', (
      tester,
    ) async {
      gateway.saveFolderNotifier.value = const SaveFolder(
        kind: SaveFolderKind.downloads,
        path: '/Users/x/Downloads/Mulo',
        copiesHalted: true,
      );
      await pumpTab(tester);

      expect(
        find.text(
          "Non riesco a leggere l'elenco delle copie già fatte: per non rifarle tutte, per ora non ne faccio. I file finiti restano nella cartella del motore.",
        ),
        findsOneWidget,
      );
    });
  });

  group('home sharing', () {
    late LanFakeEngineGateway lan;

    void useLan(LanSharing sharing, {List<LanClient> clients = const []}) =>
        gateway = lan = LanFakeEngineGateway(
          lanSharing: sharing,
          lanClients: clients,
        );

    Future<void> scrollToSection(WidgetTester tester) async {
      await tester.dragUntilVisible(
        find.text('Dispositivi abbinati'),
        find.byType(ListView),
        const Offset(0, -200),
      );
      await tester.pump();
    }

    testWidgets('where the section does not exist it is not shown', (
      tester,
    ) async {
      await pumpTab(tester);

      expect(find.text('Condividi in casa', skipOffstage: false), findsNothing);
    });

    testWidgets('on: says it is sharing and lists the devices', (tester) async {
      useLan(
        listeningSharing,
        clients: [
          LanClient(
            id: 'a',
            name: 'Mac di casa',
            pairedAtMs: DateTime(2026, 11, 16).millisecondsSinceEpoch,
          ),
        ],
      );
      await pumpTab(tester);
      await scrollToSection(tester);

      expect(find.text('Condividi in casa'), findsOneWidget);
      expect(find.textContaining('Attiva: i dispositivi'), findsOneWidget);
      expect(find.text('Mac di casa'), findsOneWidget);
      expect(find.text('Abbinato il 16 nov 2026'), findsOneWidget);
      expect(switchOf('Condividi i file finiti'), findsOneWidget);
    });

    testWidgets('the switch turns it off, and the row says so', (tester) async {
      useLan(listeningSharing);
      await pumpTab(tester);
      await scrollToSection(tester);

      await tester.tap(switchOf('Condividi i file finiti'));
      await pumpFrames(tester);

      expect(lan.sharingCalls, [false]);
      expect(find.textContaining('Spenta: nessun dispositivo'), findsOneWidget);
      expect(
        find.text('Non hai ancora abbinato nessun dispositivo.'),
        findsOneWidget,
      );
    });

    testWidgets(
      'paused on an unknown network; turned back on with the engine stopped '
      'it says it is only sharing',
      (tester) async {
        useLan(
          const LanSharing(
            available: true,
            enabled: true,
            listening: false,
            reason: LanSharingReason.unknownNetwork,
            wifiPrefix: '192.168.1.0/24',
          ),
        );
        gateway.lifecycleNotifier.value = const EngineLifecycle(
          phase: EngineRunPhase.stopped,
        );
        await pumpTab(tester);
        await scrollToSection(tester);

        expect(
          find.text(
            'In pausa: su questa rete non hai ancora abbinato un dispositivo.',
          ),
          findsOneWidget,
        );
        expect(
          find.text('Il motore è fermo: condivido solo i file in casa.'),
          findsOneWidget,
        );
      },
    );

    testWidgets('on: under «Ferma il motore» says it stops sharing too', (
      tester,
    ) async {
      // «Ferma» turns sharing off too, and «Riavvia» does not turn it back on:
      // whoever uses it must know before touching it.
      useLan(const LanSharing(available: true, enabled: true, listening: true));
      await pumpTab(tester);

      expect(
        find.text('Ferma anche la condivisione in casa.', skipOffstage: false),
        findsOneWidget,
      );
    });

    testWidgets('off: under «Ferma il motore» no note', (tester) async {
      useLan(
        const LanSharing(available: true, enabled: false, listening: false),
      );
      await pumpTab(tester);

      expect(find.text('Ferma il motore', skipOffstage: false), findsOneWidget);
      expect(
        find.text('Ferma anche la condivisione in casa.', skipOffstage: false),
        findsNothing,
      );
    });

    testWidgets('removing a device asks for confirmation first', (
      tester,
    ) async {
      useLan(
        listeningSharing,
        clients: const [LanClient(id: 'a', name: 'Mac', pairedAtMs: 0)],
      );
      await pumpTab(tester);
      await scrollToSection(tester);

      await tester.tap(find.byTooltip('Togli il dispositivo'));
      await pumpFrames(tester);
      expect(find.text('Togliere «Mac»?'), findsOneWidget);
      await tester.tap(find.text('Annulla'));
      await pumpFrames(tester);

      expect(lan.revoked, isEmpty);
      expect(find.text('Mac'), findsOneWidget);

      await tester.tap(find.byTooltip('Togli il dispositivo'));
      await pumpFrames(tester);
      await tester.tap(find.text('Togli'));
      await pumpFrames(tester);

      expect(lan.revoked, ['a']);
      expect(find.text('Mac'), findsNothing);
    });

    testWidgets('«Apri la fotocamera» opens it, with no other rows', (
      tester,
    ) async {
      useLan(listeningSharing);
      await pumpTab(tester);
      await scrollToSection(tester);

      await tester.tap(find.text('Apri la fotocamera'));
      await pumpFrames(tester);

      expect(lan.cameraOpenings, 1);
      expect(
        find.textContaining('Non trovo l\'app della fotocamera'),
        findsNothing,
      );
    });

    testWidgets('without a camera app says to open it by hand', (tester) async {
      useLan(listeningSharing);
      lan.cameraAnswer = PairingCameraResult.noApp;
      await pumpTab(tester);
      await scrollToSection(tester);

      await tester.tap(find.text('Apri la fotocamera'));
      await pumpFrames(tester);

      expect(lan.cameraOpenings, 1);
      expect(
        find.text(
          'Da qui non riesco ad aprire la fotocamera: aprila tu e inquadra il codice.',
        ),
        findsOneWidget,
      );
    });
  });

  group('stopping the engine', () {
    Future<void> scrollTo(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pump();
    }

    testWidgets(
      'running: it can be stopped, and says it sends files to others',
      (tester) async {
        await pumpTab(tester);
        final stop = find.text('Ferma il motore', skipOffstage: false);

        expect(
          find.textContaining('invia agli altri', skipOffstage: false),
          findsOneWidget,
        );
        await scrollTo(tester, stop);
        await tester.tap(stop);
        await pumpFrames(tester);

        expect(gateway.stopEngineCalls, 1);
      },
    );

    testWidgets('stopped: the button is Riavvia', (tester) async {
      gateway.lifecycleNotifier.value = const EngineLifecycle(
        phase: EngineRunPhase.stopped,
      );
      await pumpTab(tester);
      final restart = find.text('Riavvia', skipOffstage: false);

      expect(find.text('Ferma il motore', skipOffstage: false), findsNothing);
      await scrollTo(tester, restart);
      await tester.tap(restart);
      await pumpFrames(tester);

      expect(gateway.startEngineCalls, 1);
    });

    testWidgets('notifications denied: a row, and it leads to the settings', (
      tester,
    ) async {
      gateway.lifecycleNotifier.value = const EngineLifecycle(
        phase: EngineRunPhase.running,
        notifications: NotificationAccess.denied,
      );
      await pumpTab(tester);
      final open = find.text('Apri le impostazioni', skipOffstage: false);

      await scrollTo(tester, open);
      await tester.tap(open);
      await pumpFrames(tester);

      expect(gateway.notificationSettingsOpened, 1);
    });

    testWidgets('notifications granted: no row', (tester) async {
      await pumpTab(tester);

      expect(
        find.text('Apri le impostazioni', skipOffstage: false),
        findsNothing,
      );
    });
  });

  testWidgets('waiting for Wi-Fi it does not say it cannot read', (
    tester,
  ) async {
    gateway.lifecycleNotifier.value = const EngineLifecycle(
      phase: EngineRunPhase.waitingForWifi,
    );
    await pumpTab(tester, readFails: true);

    expect(find.textContaining('Non riesco a leggere'), findsNothing);
  });

  testWidgets('no unmeasured sentences nor hand-written versions', (
    tester,
  ) async {
    await pumpTab(tester);

    for (final claim in [
      'Attivo',
      'v1.0.0',
      'Rispetta la tua privacy',
      'senza rallentamenti',
      'scaricare al massimo',
      'No Noob',
    ]) {
      expect(
        find.textContaining(claim, skipOffstage: false),
        findsNothing,
        reason: claim,
      );
    }
  });

  testWidgets('no «Nessuna configurazione» banner', (tester) async {
    await pumpTab(tester);

    expect(
      find.text('Nessuna configurazione', skipOffstage: false),
      findsNothing,
    );
  });

  testWidgets(
    'Dettagli tecnici is the last entry before the signature, and opens it',
    (tester) async {
      var opened = 0;
      await pumpTab(tester, onOpenTechnicalDetails: () => opened++);

      final item = find.text('Dettagli tecnici');
      final tagline = find.text('Condivisione semplice, zero configurazione');
      await tester.dragUntilVisible(
        tagline,
        find.byType(ListView),
        const Offset(0, -200),
      );
      await tester.pump();
      final list = tester.widget<ListView>(find.byType(ListView));
      final children =
          (list.childrenDelegate as SliverChildListDelegate).children;
      expect(
        find.descendant(of: find.byWidget(children.last), matching: tagline),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byWidget(children.last),
          matching: find.text('Mulo.'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byWidget(children[children.length - 2]),
          matching: item,
        ),
        findsOneWidget,
      );
      await tester.tap(item);
      await pumpFrames(tester);

      expect(opened, 1);
    },
  );

  test('the folder written on screen is the one Android exports to', () {
    // It used to compare the text with itself. The real risk is the two
    // sides drifting apart: the engine's configuration chooses the folder, and
    // the texts write it by hand.
    final folder = engineConfig.export?.folderName;
    expect(folder, isNotNull);

    final texts =
        jsonDecode(File('lib/l10n/app_it.arb').readAsStringSync())
            as Map<String, dynamic>;
    // The other texts say «la cartella di salvataggio»: with a chosen
    // folder, Download/Mulo would be false.
    for (final key in ['settingsSaveFolderPath', 'saveFolderUnavailable']) {
      expect(texts[key], contains(folder), reason: key);
    }
  });
}
