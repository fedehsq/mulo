import 'package:amule_api/amule_api.dart';
import 'package:amule_api/testing.dart';
import 'package:amule_engine/models.dart';
import 'package:amule_engine/testing.dart';
import 'package:mule/providers/amule_providers.dart';
import 'package:mule/providers/engine_gateway.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/container.dart';

void main() {
  test('the engine state mirrors the gateway, and follows it', () {
    final gateway = FakeEngineGateway();
    final container = createContainer(
      overrides: [engineGatewayProvider.overrideWithValue(gateway)],
    );

    expect(
      container.read(engineLifecycleProvider).phase,
      EngineRunPhase.running,
    );

    gateway.lifecycleNotifier.value = const EngineLifecycle(
      phase: EngineRunPhase.waitingForWifi,
    );

    expect(
      container.read(engineLifecycleProvider).phase,
      EngineRunPhase.waitingForWifi,
    );
  });

  test('the exports mirror the gateway, and follow it', () {
    final gateway = FakeEngineGateway();
    final container = createContainer(
      overrides: [engineGatewayProvider.overrideWithValue(gateway)],
    );
    container.listen(fileExportsProvider, (_, _) {});

    gateway.exportsNotifier.value = FileExports(
      tracked: true,
      files: const [
        FileExport(
          fileName: 'a',
          sizeBytes: 1,
          phase: FileExportPhase.exported,
          canOpen: true,
        ),
      ],
    );

    expect(
      container.read(fileExportsProvider).phaseOf('a', 1),
      FileExportPhase.exported,
    );
  });

  test('the commands reach the gateway', () async {
    final gateway = FakeEngineGateway();
    final container = createContainer(
      overrides: [engineGatewayProvider.overrideWithValue(gateway)],
    );
    final notifier = container.read(engineLifecycleProvider.notifier);

    await notifier.restart();
    await notifier.setWifiOnly(false);
    await container
        .read(fileExportsProvider.notifier)
        .open(aDownload(status: DownloadStatus.completed));

    expect(gateway.startEngineCalls, 1);
    expect(gateway.wifiOnlyCalls, [false]);
    expect(gateway.openedFiles, hasLength(1));
  });

  test(
    'a refused "Wi-Fi only" says so, and the state stays as it was',
    () async {
      final gateway = FakeEngineGateway()..acceptsWifiOnly = false;
      final container = createContainer(
        overrides: [engineGatewayProvider.overrideWithValue(gateway)],
      );

      final accepted = await container
          .read(engineLifecycleProvider.notifier)
          .setWifiOnly(false);

      expect(accepted, isFalse);
      expect(container.read(engineLifecycleProvider).wifiOnly, isTrue);
    },
  );

  test('the fake gateway loses no fields when "Wi-Fi only" changes', () async {
    final gateway = FakeEngineGateway(
      lifecycle: const EngineLifecycle(
        phase: EngineRunPhase.running,
        onMeteredWifi: true,
        notifications: NotificationAccess.denied,
        nativeControlAvailable: false,
      ),
    );

    await gateway.setWifiOnly(false);

    expect(
      gateway.lifecycle.value,
      const EngineLifecycle(
        phase: EngineRunPhase.running,
        wifiOnly: false,
        onMeteredWifi: true,
        notifications: NotificationAccess.denied,
        nativeControlAvailable: false,
      ),
    );
  });

  test('the copies folder mirrors the gateway, and follows it', () async {
    final gateway = FakeEngineGateway()
      ..folderChoice = const SaveFolder(
        kind: SaveFolderKind.chosen,
        name: 'Film',
      );
    final container = createContainer(
      overrides: [engineGatewayProvider.overrideWithValue(gateway)],
    );
    container.listen(saveFolderProvider, (_, _) {});

    expect(await container.read(saveFolderProvider.notifier).choose(), isTrue);
    expect(container.read(saveFolderProvider).name, 'Film');

    await container.read(saveFolderProvider.notifier).reset();
    expect(container.read(saveFolderProvider).kind, SaveFolderKind.downloads);
    expect(gateway.folderResets, 1);
  });
}
