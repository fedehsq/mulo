import 'dart:async';
import 'dart:io';

import 'package:amule_api/amule_api.dart';
import 'package:amule_api/testing.dart';
import 'package:amule_engine/src/bridges/engine_bridge.g.dart';
import 'package:amule_engine/src/config/amule_engine_config.dart';
import 'package:amule_engine/src/models/engine_lifecycle.dart';
import 'package:amule_engine/src/models/file_export.dart';
import 'package:amule_engine/src/models/lan_sharing.dart';
import 'package:amule_engine/src/models/lan_tls_front.dart';
import 'package:amule_engine/src/models/save_folder.dart';
import 'package:amule_engine/src/services/desktop_daemon_service.dart';
import 'package:amule_engine/src/services/desktop_exports.dart';
import 'package:amule_engine/src/services/engine_gateway.dart';
import 'package:amule_engine/src/services/lan_serve_host.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _prefix = 'dev.flutter.pigeon.amule_engine';

const _config = AmuleEngineConfig(
  portMappingDescription: 'test',
  desktopConfigDirName: 'test',
  secretsKey: 'test.secrets',
  export: AmuleExportConfig(folderName: 'Copies'),
);
// Arbitrary values: the plugin has no defaults for sharing, and these are
// not the app's.
const _lanConfig = AmuleEngineConfig(
  portMappingDescription: 'test',
  desktopConfigDirName: 'test',
  secretsKey: 'test.secrets',
  export: AmuleExportConfig(folderName: 'Copies'),
  lanShare: AmuleLanShareConfig(
    port: 1234,
    serviceType: '_example._tcp',
    streamUploadCapKibps: 100,
  ),
);
const MessageCodec<Object?> _codec = EngineEvents.pigeonChannelCodec;

// The separator the code builds paths with: on Windows the expectations
// written with '/' did not match the real paths.
final sep = Platform.pathSeparator;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  // The fake native side answers the methods as the generated Kotlin code
  // would: a list with the result, or a list with error code and message.
  void answerHost(String method, Object? Function(List<Object?> args) answer) {
    messenger.setMockMessageHandler('$_prefix.EngineHostApi.$method', (
      message,
    ) async {
      final args = _codec.decodeMessage(message) as List<Object?>? ?? const [];
      return _codec.encodeMessage(<Object?>[answer(args)]);
    });
  }

  void failHost(String method) {
    messenger.setMockMessageHandler('$_prefix.EngineHostApi.$method', (
      _,
    ) async {
      return _codec.encodeMessage(<Object?>['boom', 'broken', null]);
    });
  }

  // From native to Dart, with the contract's channel name and codec: calling
  // the callback directly would skip both.
  Future<void> emit(String method, List<Object?> args) =>
      messenger.handlePlatformMessage(
        '$_prefix.EngineEvents.$method',
        _codec.encodeMessage(args),
        (_) {},
      );

  NativeEngineState state(
    NativeEnginePhase phase, {
    NativeEngineFailure failure = NativeEngineFailure.none,
    bool wifiOnly = true,
    bool onMeteredWifi = false,
    NativeNotificationState notifications = NativeNotificationState.granted,
    bool restartable = true,
    bool backgroundKeepAliveAvailable = false,
    bool backgroundKeepAlive = false,
  }) => NativeEngineState(
    phase: phase,
    failure: failure,
    wifiOnly: wifiOnly,
    onMeteredWifi: onMeteredWifi,
    notifications: notifications,
    restartable: restartable,
    backgroundKeepAliveAvailable: backgroundKeepAliveAvailable,
    backgroundKeepAlive: backgroundKeepAlive,
  );

  Future<NativeEngineGateway> started({
    NativeEngineState? initial,
    List<NativeFileExport> exports = const [],
    AmuleEngineConfig config = _config,
  }) async {
    answerHost('configure', (_) => null);
    answerHost('getEngineState', (_) {
      return initial ?? state(NativeEnginePhase.running);
    });
    answerHost('getExports', (_) => exports);
    final gateway = NativeEngineGateway(
      config: config,
      binaryMessenger: messenger,
    );
    await gateway.start();
    return gateway;
  }

  tearDown(() {
    for (final method in [
      'configure',
      'getEngineState',
      'getExports',
      'getApiPassword',
      'startEngine',
      'stopEngine',
      'declineNotificationPermission',
      'openNotificationSettings',
      'setWifiOnly',
      'setBackgroundKeepAlive',
      'openExport',
      'showExportInFolder',
      'confirmExported',
      'requestNotificationPermission',
      'getSaveFolder',
      'chooseSaveFolder',
      'resetSaveFolder',
      'getLanSharing',
      'getLanClients',
      'setLanSharing',
      'revokeLanClient',
      'cancelPairing',
      'beginPairing',
      'openCamera',
      'getLanPlaybacks',
      'stopLanPlayback',
      'hasLanFront',
      'prepareLanFront',
      'getLanFrontFacts',
      'openLanFront',
      'closeLanFront',
      'setLanStreaming',
    ]) {
      messenger.setMockMessageHandler('$_prefix.EngineHostApi.$method', null);
    }
    EngineEvents.setUp(null, binaryMessenger: messenger);
  });

  group('configuration', () {
    test('reaches the native side first, with every field', () async {
      final calls = <String>[];
      NativeEngineConfig? received;
      messenger.setMockMessageHandler('$_prefix.EngineHostApi.configure', (
        message,
      ) async {
        calls.add('configure');
        final args = _codec.decodeMessage(message)! as List<Object?>;
        received = args.single! as NativeEngineConfig;
        return _codec.encodeMessage(<Object?>[null]);
      });
      answerHost('getEngineState', (_) {
        calls.add('getEngineState');
        return state(NativeEnginePhase.running);
      });
      const config = AmuleEngineConfig(
        portMappingDescription: 'Prova',
        desktopConfigDirName: 'test',
        secretsKey: 'test.secrets',
        apiPort: 1,
        ecPort: 2,
        tcpPort: 3,
        udpPort: 4,
        wifiOnlyDefault: false,
        serverMetUrls: ['https://s'],
        nodesDatUrls: ['https://n'],
        export: AmuleExportConfig(folderName: 'Copies'),
        autoStartOnResume: false,
      );

      await NativeEngineGateway(
        config: config,
        binaryMessenger: messenger,
      ).start();

      expect(calls.first, 'configure');
      expect(received!.apiPort, 1);
      expect(received!.ecPort, 2);
      expect(received!.tcpPort, 3);
      expect(received!.udpPort, 4);
      expect(received!.wifiOnlyDefault, isFalse);
      expect(received!.portMappingDescription, 'Prova');
      expect(received!.serverMetUrls, ['https://s']);
      expect(received!.nodesDatUrls, ['https://n']);
      expect(received!.exportFolderName, 'Copies');
      expect(received!.autoStartOnResume, isFalse);
    });

    test('a refusal does not prevent reading the state', () async {
      failHost('configure');
      answerHost('getEngineState', (_) => state(NativeEnginePhase.running));
      final gateway = NativeEngineGateway(
        config: _config,
        binaryMessenger: messenger,
      );

      await gateway.start();

      expect(gateway.lifecycle.value.phase, EngineRunPhase.running);
    });
  });

  group('failed configuration', () {
    test(
      'at the first start it does not stay «starting»: it is a failed start',
      () async {
        failHost('configure');
        // The first start: without a configuration the native side started
        // nothing.
        answerHost('getEngineState', (_) => state(NativeEnginePhase.stopped));
        final gateway = NativeEngineGateway(
          config: _config,
          binaryMessenger: messenger,
        );

        await gateway.start();

        expect(gateway.lifecycle.value.phase, EngineRunPhase.failed);
        expect(gateway.lifecycle.value.failure, EngineFailure.serviceRefused);

        // Nor a «starting» arriving later, which without a configuration would
        // never become «running».
        await emit('onEngineStateChanged', [state(NativeEnginePhase.starting)]);
        expect(gateway.lifecycle.value.phase, EngineRunPhase.failed);
      },
    );

    test(
      'a native side silent on the state too does not leave «starting»',
      () async {
        failHost('configure');
        failHost('getEngineState');
        final gateway = NativeEngineGateway(
          config: _config,
          binaryMessenger: messenger,
        );

        await gateway.start();

        expect(gateway.lifecycle.value.phase, EngineRunPhase.failed);
        expect(gateway.lifecycle.value.failure, EngineFailure.serviceRefused);
      },
    );

    test(
      'the app\'s return tries again, and then the native side is trusted',
      () async {
        failHost('configure');
        answerHost('getEngineState', (_) => state(NativeEnginePhase.stopped));
        final gateway = NativeEngineGateway(
          config: _config,
          binaryMessenger: messenger,
        );
        await gateway.start();
        expect(gateway.lifecycle.value.phase, EngineRunPhase.failed);

        var configured = 0;
        answerHost('configure', (_) {
          configured += 1;
          return null;
        });
        answerHost('getEngineState', (_) => state(NativeEnginePhase.starting));
        await gateway.refresh();
        await gateway.refresh();

        // Once only: accepted, it is not sent again at every return.
        expect(configured, 1);
        expect(gateway.lifecycle.value.phase, EngineRunPhase.starting);
        expect(gateway.lifecycle.value.failure, isNull);
      },
    );

    test(
      'a slow native side that accepts after the timeout is trusted',
      () async {
        // A timeout used to leave the configuration refused for good: every
        // real state arrived as «failed start».
        final accepted = Completer<ByteData?>();
        messenger.setMockMessageHandler(
          '$_prefix.EngineHostApi.configure',
          (_) => accepted.future,
        );
        answerHost('getEngineState', (_) => state(NativeEnginePhase.stopped));
        final gateway = NativeEngineGateway(
          config: _config,
          binaryMessenger: messenger,
          startTimeout: const Duration(milliseconds: 20),
        );
        await gateway.start();
        expect(gateway.lifecycle.value.phase, EngineRunPhase.failed);

        answerHost('getEngineState', (_) => state(NativeEnginePhase.starting));
        accepted.complete(_codec.encodeMessage(<Object?>[null]));
        await pumpEventQueue();

        expect(gateway.lifecycle.value.phase, EngineRunPhase.starting);
        expect(gateway.lifecycle.value.failure, isNull);
        await emit('onEngineStateChanged', [state(NativeEnginePhase.stopped)]);
        expect(gateway.lifecycle.value.phase, EngineRunPhase.stopped);
      },
    );

    test('a restart retries the configuration before the start', () async {
      failHost('configure');
      answerHost('getEngineState', (_) => state(NativeEnginePhase.stopped));
      final gateway = NativeEngineGateway(
        config: _config,
        binaryMessenger: messenger,
      );
      await gateway.start();

      final calls = <String>[];
      answerHost('configure', (_) {
        calls.add('configure');
        return null;
      });
      answerHost('startEngine', (_) {
        calls.add('startEngine');
        return null;
      });
      await gateway.startEngine();

      expect(calls, ['configure', 'startEngine']);
    });
  });

  group('copies off', () {
    const noExport = AmuleEngineConfig(
      portMappingDescription: 'test',
      desktopConfigDirName: 'test',
      secretsKey: 'test.secrets',
    );

    test('nothing to track, nothing to choose, nothing to confirm', () async {
      var nativeAsked = 0;
      for (final method in [
        'getExports',
        'getSaveFolder',
        'confirmExported',
        'openExport',
        'chooseSaveFolder',
      ]) {
        answerHost(method, (_) {
          nativeAsked += 1;
          return null;
        });
      }
      final gateway = await started(config: noExport);

      await emit('onExportsChanged', [
        [
          NativeFileExport(
            fileName: 'a.mp4',
            sizeBytes: 7,
            phase: NativeExportPhase.exported,
            canOpen: true,
          ),
        ],
      ]);
      await emit('onSaveFolderChanged', [
        NativeSaveFolder(kind: NativeSaveFolderKind.chosen, name: 'Film'),
      ]);

      expect(
        gateway.exports.value.phaseOf('a.mp4', 7),
        FileExportPhase.notTracked,
      );
      expect(gateway.saveFolder.value.canChoose, isFalse);
      expect(
        (await gateway.confirmExported('a.mp4', 7)).status,
        ExportCheckStatus.unverifiable,
      );
      expect(await gateway.openExport('a.mp4', 7), OpenFileResult.notAllowed);
      expect(await gateway.showInFolder('a.mp4', 7), OpenFileResult.notAllowed);
      expect(gateway.exports.value.inPlace, isFalse);
      expect(await gateway.chooseSaveFolder(), isFalse);
      expect(nativeAsked, 0);
    });
  });

  group('initial state', () {
    test('before the first frame the real state is already known', () async {
      final gateway = await started(
        initial: state(NativeEnginePhase.waitingForWifi, wifiOnly: true),
        exports: [
          NativeFileExport(
            fileName: 'a.mp4',
            sizeBytes: 7,
            phase: NativeExportPhase.exported,
            canOpen: true,
          ),
        ],
      );

      expect(gateway.lifecycle.value.phase, EngineRunPhase.waitingForWifi);
      expect(gateway.lifecycle.value.isHeld, isTrue);
      expect(
        gateway.exports.value.phaseOf('a.mp4', 7),
        FileExportPhase.exported,
      );
    });

    test('a silent native side does not hang the first frame', () async {
      answerHost('configure', (_) => null);
      messenger.setMockMessageHandler(
        '$_prefix.EngineHostApi.getEngineState',
        (_) => Completer<ByteData?>().future,
      );
      final gateway = NativeEngineGateway(
        config: _config,
        binaryMessenger: messenger,
        startTimeout: const Duration(milliseconds: 20),
      );

      await gateway.start();

      expect(gateway.lifecycle.value.phase, EngineRunPhase.starting);
    });

    test(
      'a silent state does not lose the exports, and is read again on return',
      () async {
        answerHost('configure', (_) => null);
        messenger.setMockMessageHandler(
          '$_prefix.EngineHostApi.getEngineState',
          (_) => Completer<ByteData?>().future,
        );
        answerHost(
          'getExports',
          (_) => [
            NativeFileExport(
              fileName: 'a.mp4',
              sizeBytes: 7,
              phase: NativeExportPhase.exported,
              canOpen: true,
            ),
          ],
        );
        final gateway = NativeEngineGateway(
          config: _config,
          binaryMessenger: messenger,
          startTimeout: const Duration(milliseconds: 20),
        );

        await gateway.start();

        expect(
          gateway.exports.value.phaseOf('a.mp4', 7),
          FileExportPhase.exported,
        );
        expect(gateway.lifecycle.value.phase, EngineRunPhase.starting);

        answerHost('getEngineState', (_) => state(NativeEnginePhase.stopped));
        await gateway.refresh();

        expect(gateway.lifecycle.value.phase, EngineRunPhase.stopped);
      },
    );

    test('a channel that does not answer does not prevent starting', () async {
      answerHost('configure', (_) => null);
      failHost('getEngineState');
      final gateway = NativeEngineGateway(
        config: _config,
        binaryMessenger: messenger,
      );

      await gateway.start();

      expect(gateway.lifecycle.value.phase, EngineRunPhase.starting);
    });
  });

  group('events from the native side', () {
    test('every phase arrives from the channel with its meaning', () async {
      final gateway = await started();

      for (final (native, expected) in [
        (NativeEnginePhase.stopped, EngineRunPhase.stopped),
        (NativeEnginePhase.starting, EngineRunPhase.starting),
        (NativeEnginePhase.running, EngineRunPhase.running),
        (NativeEnginePhase.waitingForWifi, EngineRunPhase.waitingForWifi),
        (NativeEnginePhase.failed, EngineRunPhase.failed),
      ]) {
        await emit('onEngineStateChanged', [state(native)]);
        expect(gateway.lifecycle.value.phase, expected);
      }
    });

    test('the start error arrives with its reason', () async {
      final gateway = await started();

      for (final (native, expected) in [
        (NativeEngineFailure.missingBinaries, EngineFailure.missingBinaries),
        (NativeEngineFailure.gaveUp, EngineFailure.gaveUp),
        (
          NativeEngineFailure.storageUnavailable,
          EngineFailure.storageUnavailable,
        ),
        (NativeEngineFailure.serviceRefused, EngineFailure.serviceRefused),
      ]) {
        await emit('onEngineStateChanged', [
          state(NativeEnginePhase.failed, failure: native),
        ]);
        expect(gateway.lifecycle.value.failure, expected);
      }
    });

    test(
      'a metered Wi-Fi and the permission arrive from the channel',
      () async {
        final gateway = await started();

        await emit('onEngineStateChanged', [
          state(
            NativeEnginePhase.waitingForWifi,
            onMeteredWifi: true,
            notifications: NativeNotificationState.denied,
          ),
        ]);

        expect(gateway.lifecycle.value.onMeteredWifi, isTrue);
        expect(
          gateway.lifecycle.value.notifications,
          NotificationAccess.denied,
        );
      },
    );

    test('the switch follows the value the native side keeps', () async {
      final gateway = await started();

      await emit('onEngineStateChanged', [
        state(NativeEnginePhase.running, wifiOnly: false),
      ]);

      expect(gateway.lifecycle.value.wifiOnly, isFalse);
    });

    // By capability: the iOS side offers the keep-alive, Android's does not,
    // and the settings show its switch from this alone.
    test('the keep-alive is offered where the native side says so', () async {
      final gateway = await started();
      expect(gateway.lifecycle.value.backgroundKeepAliveAvailable, isFalse);

      await emit('onEngineStateChanged', [
        state(
          NativeEnginePhase.running,
          backgroundKeepAliveAvailable: true,
          backgroundKeepAlive: true,
        ),
      ]);

      expect(gateway.lifecycle.value.backgroundKeepAliveAvailable, isTrue);
      expect(gateway.lifecycle.value.backgroundKeepAlive, isTrue);
    });

    test('the exports\' state arrives by name and size', () async {
      final gateway = await started();

      await emit('onExportsChanged', [
        <NativeFileExport>[
          NativeFileExport(
            fileName: 'a.mp4',
            sizeBytes: 7,
            phase: NativeExportPhase.exported,
            canOpen: true,
          ),
          NativeFileExport(
            fileName: 'b.apk',
            sizeBytes: 8,
            phase: NativeExportPhase.exported,
            canOpen: false,
          ),
          NativeFileExport(
            fileName: 'c.iso',
            sizeBytes: 9,
            phase: NativeExportPhase.failedNoSpace,
            canOpen: false,
          ),
        ],
      ]);

      final exports = gateway.exports.value;
      expect(exports.canOpen('a.mp4', 7), isTrue);
      expect(exports.canOpen('b.apk', 8), isFalse);
      expect(exports.phaseOf('c.iso', 9), FileExportPhase.failedNoSpace);
      // Same name, another size: it is another file, not seen yet.
      expect(exports.phaseOf('a.mp4', 70), FileExportPhase.pending);
    });
  });

  group('commands', () {
    test(
      'the password comes from the native side and the login can wait for it',
      () async {
        answerHost('getApiPassword', (_) => 'segreto');
        final gateway = await started();

        expect(await gateway.apiPassword(), 'segreto');
      },
    );

    test('the switch reaches the native side with its value', () async {
      final received = <Object?>[];
      answerHost('setWifiOnly', (args) {
        received.addAll(args);
        return null;
      });
      final gateway = await started();

      expect(await gateway.setWifiOnly(false), isTrue);

      expect(received, [false]);
    });

    test(
      'a refusal from the native side reaches whoever touched the switch',
      () async {
        // Kept quiet, the screen warned «you will use mobile data» even when
        // the native side had changed nothing.
        failHost('setWifiOnly');
        final gateway = await started();

        expect(await gateway.setWifiOnly(false), isFalse);
      },
    );

    test('the keep-alive\'s switch reaches the native side', () async {
      final received = <Object?>[];
      answerHost('setBackgroundKeepAlive', (args) {
        received.addAll(args);
        return null;
      });
      final gateway = await started();

      expect(await gateway.setBackgroundKeepAlive(true), isTrue);
      expect(received, [true]);
    });

    test('a refused keep-alive reaches whoever touched it', () async {
      failHost('setBackgroundKeepAlive');
      final gateway = await started();

      expect(await gateway.setBackgroundKeepAlive(true), isFalse);
    });

    test('every open outcome has its meaning', () async {
      final gateway = await started();
      for (final (native, expected) in [
        (NativeOpenResult.opened, OpenFileResult.opened),
        (NativeOpenResult.noApp, OpenFileResult.noApp),
        (NativeOpenResult.notAllowed, OpenFileResult.notAllowed),
        (NativeOpenResult.missing, OpenFileResult.missing),
        (NativeOpenResult.recopying, OpenFileResult.recopying),
      ]) {
        answerHost('openExport', (args) {
          expect(args, ['a.mp4', 7]);
          return native;
        });
        expect(await gateway.openExport('a.mp4', 7), expected);
      }
    });

    test('a broken channel never confirms a copy', () async {
      failHost('confirmExported');
      final gateway = await started();

      expect(
        (await gateway.confirmExported('a.mp4', 7)).status,
        ExportCheckStatus.unverifiable,
      );
    });

    test('the confirmation passes the original\'s folder', () async {
      answerHost(
        'confirmExported',
        (_) => NativeExportCheck(
          status: NativeExportCheckStatus.confirmed,
          directory: '/in',
        ),
      );
      final gateway = await started();

      final check = await gateway.confirmExported('a.mp4', 7);

      expect(check.status, ExportCheckStatus.confirmed);
      expect(check.directory, '/in');
    });

    test('every check outcome has its meaning', () async {
      final gateway = await started();
      for (final (native, expected) in [
        (NativeExportCheckStatus.copyMissing, ExportCheckStatus.copyMissing),
        (
          NativeExportCheckStatus.contentDiffers,
          ExportCheckStatus.contentDiffers,
        ),
        (NativeExportCheckStatus.unverifiable, ExportCheckStatus.unverifiable),
        (NativeExportCheckStatus.noCopy, ExportCheckStatus.noCopy),
      ]) {
        answerHost('confirmExported', (_) => NativeExportCheck(status: native));
        expect((await gateway.confirmExported('a', 1)).status, expected);
      }
    });

    test('the stop reaches the native side', () async {
      var stops = 0;
      answerHost('stopEngine', (_) {
        stops += 1;
        return null;
      });
      final gateway = await started();

      await gateway.stopEngine();

      expect(stops, 1);
    });
  });

  group('the app\'s own documents (iOS)', () {
    Future<NativeEngineGateway> inAppDocuments({
      bool copiesHalted = false,
    }) async {
      answerHost(
        'getSaveFolder',
        (_) => NativeSaveFolder(
          kind: NativeSaveFolderKind.appDocuments,
          copiesHalted: copiesHalted,
        ),
      );
      return started(
        exports: [
          NativeFileExport(
            fileName: 'a.mp4',
            sizeBytes: 7,
            phase: NativeExportPhase.pending,
            canOpen: false,
          ),
        ],
      );
    }

    test('a fixed folder, and copies opened in place', () async {
      final gateway = await inAppDocuments();

      final folder = gateway.saveFolder.value;
      expect(folder.kind, SaveFolderKind.appDocuments);
      expect(folder.canChoose, isFalse);
      expect(folder.canReset, isFalse);
      expect(folder.copiesHalted, isFalse);
      final exports = gateway.exports.value;
      expect(exports.inPlace, isTrue);
      // No phases to follow, whatever the native side lists.
      expect(exports.phaseOf('a.mp4', 7), FileExportPhase.notTracked);
      expect(exports.canOpen('a.mp4', 7), isTrue);
      expect(exports.canOpen('setup.exe', 7), isFalse);
    });

    test('an iPad is said so, for the name Files gives the place', () async {
      answerHost(
        'getSaveFolder',
        (_) => NativeSaveFolder(
          kind: NativeSaveFolderKind.appDocuments,
          onIpad: true,
        ),
      );
      final gateway = await started();

      expect(gateway.saveFolder.value.onIpad, isTrue);
    });

    test('a ledger that cannot be read reaches the row', () async {
      final gateway = await inAppDocuments(copiesHalted: true);

      expect(gateway.saveFolder.value.copiesHalted, isTrue);
    });

    test('a program is not opened, not even by calling', () async {
      var opens = 0;
      answerHost('openExport', (_) {
        opens += 1;
        return NativeOpenResult.opened;
      });
      final gateway = await inAppDocuments();

      expect(
        await gateway.openExport('setup.exe', 7),
        OpenFileResult.notAllowed,
      );
      expect(opens, 0);
      expect(await gateway.openExport('a.mp4', 7), OpenFileResult.opened);
    });

    test('the folder is shown by the native side', () async {
      answerHost('showExportInFolder', (args) {
        expect(args, ['a.mp4', 7]);
        return NativeOpenResult.opened;
      });
      final gateway = await inAppDocuments();

      expect(await gateway.showInFolder('a.mp4', 7), OpenFileResult.opened);
    });

    test('elsewhere there is no folder to show', () async {
      var asked = 0;
      answerHost('showExportInFolder', (_) {
        asked += 1;
        return NativeOpenResult.opened;
      });
      answerHost(
        'getSaveFolder',
        (_) => NativeSaveFolder(kind: NativeSaveFolderKind.downloads),
      );
      final gateway = await started();

      expect(gateway.exports.value.inPlace, isFalse);
      expect(gateway.saveFolder.value.canChoose, isTrue);
      expect(await gateway.showInFolder('a.mp4', 7), OpenFileResult.notAllowed);
      expect(asked, 0);
    });
  });

  group('desktop', () {
    test('no Wi-Fi to decide and no copy to promise', () async {
      final gateway = NeutralEngineGateway(password: () async => 'pw');
      await gateway.start();

      expect(gateway.lifecycle.value.isHeld, isFalse);
      expect(gateway.lifecycle.value.nativeControlAvailable, isFalse);
      expect(await gateway.setWifiOnly(false), isFalse);
      expect(gateway.lifecycle.value.backgroundKeepAliveAvailable, isFalse);
      expect(await gateway.setBackgroundKeepAlive(true), isFalse);
      expect(gateway.exports.value.phaseOf('a', 1), FileExportPhase.notTracked);
      expect(await gateway.apiPassword(), 'pw');
      expect(
        (await gateway.confirmExported('a', 1)).status,
        ExportCheckStatus.unverifiable,
      );
    });

    test('shows the folder the desktop engine chose, fallback included', () {
      final gateway = NeutralEngineGateway(password: () async => 'pw');
      expect(gateway.saveFolder.value.canChoose, isFalse);

      gateway.onFoldersResolved(
        const DesktopFolders(
          dataDirPath: '/data',
          incomingDirPath: '/data/Incoming',
          exportDirPath: null,
          exportWanted: true,
        ),
      );

      expect(gateway.saveFolder.value.kind, SaveFolderKind.fallback);
      expect(gateway.saveFolder.value.path, '/data/Incoming');
    });

    group('a finished file', () {
      late Directory folder;
      late List<(DesktopFileAction, String)> launched;
      late bool launchSucceeds;

      setUp(() {
        folder = Directory.systemTemp.createTempSync('finiti');
        addTearDown(() => folder.deleteSync(recursive: true));
        File('${folder.path}/film.mkv').writeAsBytesSync(List.filled(7, 0));
        File('${folder.path}/film.exe').writeAsBytesSync(List.filled(7, 0));
        launched = [];
        launchSucceeds = true;
      });

      NeutralEngineGateway desktop() {
        final gateway = NeutralEngineGateway(
          password: () async => 'pw',
          launchFile: (action, path) async {
            launched.add((action, path));
            return launchSucceeds;
          },
        );
        gateway.onFoldersResolved(
          DesktopFolders(
            dataDirPath: folder.path,
            incomingDirPath: folder.path,
            exportDirPath: null,
            exportWanted: false,
          ),
        );
        return gateway;
      }

      test('opens and shows where the engine put it', () async {
        final gateway = desktop();

        expect(gateway.exports.value.inPlace, isTrue);
        expect(gateway.exports.value.canOpen('film.mkv', 7), isTrue);
        expect(await gateway.openExport('film.mkv', 7), OpenFileResult.opened);
        expect(
          await gateway.showInFolder('film.mkv', 7),
          OpenFileResult.opened,
        );
        expect(launched, [
          (DesktopFileAction.open, '${folder.path}${sep}film.mkv'),
          (DesktopFileAction.reveal, '${folder.path}${sep}film.mkv'),
        ]);
      });

      test('a program is shown but not opened, not even by calling', () async {
        final gateway = desktop();

        expect(gateway.exports.value.canOpen('film.exe', 7), isFalse);
        expect(
          await gateway.openExport('film.exe', 7),
          OpenFileResult.notAllowed,
        );
        expect(
          await gateway.showInFolder('film.exe', 7),
          OpenFileResult.opened,
        );
        expect(launched, [
          (DesktopFileAction.reveal, '${folder.path}${sep}film.exe'),
        ]);
      });

      test(
        'a name leaving the folder, or another file, is not opened',
        () async {
          final gateway = desktop();
          Directory('${folder.path}/sotto').createSync();
          File(
            '${folder.path}/sotto/x.mkv',
          ).writeAsBytesSync(List.filled(7, 0));

          expect(
            await gateway.openExport('sotto/x.mkv', 7),
            OpenFileResult.missing,
          );
          expect(await gateway.showInFolder('..', 7), OpenFileResult.missing);
          // Same name, another size: it is not the downloaded file.
          expect(
            await gateway.openExport('film.mkv', 8),
            OpenFileResult.missing,
          );
          expect(
            await gateway.openExport('missing.mkv', 7),
            OpenFileResult.missing,
          );
          expect(launched, isEmpty);
        },
      );

      test('without the engine\'s folder nothing opens', () async {
        final gateway = NeutralEngineGateway(
          password: () async => 'pw',
          launchFile: (action, path) async {
            launched.add((action, path));
            return true;
          },
        );

        expect(await gateway.openExport('film.mkv', 7), OpenFileResult.missing);
        expect(launched, isEmpty);
      });

      test('the system cannot open it: says so', () async {
        launchSucceeds = false;
        final gateway = desktop();

        expect(await gateway.openExport('film.mkv', 7), OpenFileResult.noApp);
      });

      group('with the copies folder', () {
        late Directory copies;

        setUp(() {
          copies = Directory('${folder.path}/Copies')..createSync();
        });

        NeutralEngineGateway withCopies({
          String? incoming,
          bool copySucceeds = true,
        }) {
          final gateway = NeutralEngineGateway(
            password: () async => 'pw',
            launchFile: (action, path) async {
              launched.add((action, path));
              return true;
            },
            copyFile: (source, target, {abandon}) async {
              if (!copySucceeds) return false;
              File(source).copySync(target);
              return true;
            },
          );
          gateway.onFoldersResolved(
            DesktopFolders(
              dataDirPath: folder.path,
              incomingDirPath: incoming ?? folder.path,
              exportDirPath: copies.path,
              exportWanted: true,
            ),
          );
          return gateway;
        }

        final finished = aDownload(
          name: 'film.mkv',
          sizeBytes: 7,
          status: DownloadStatus.completed,
        );

        test('opens the copy, and without a copy the engine\'s file', () async {
          final gateway = withCopies();
          expect(gateway.saveFolder.value.path, copies.path);

          await gateway.exportFinished([finished]);
          expect(
            await gateway.openExport('film.mkv', 7),
            OpenFileResult.opened,
          );
          expect(launched.single.$2, '${copies.path}${sep}film.mkv');

          // The person deleted their copy: the original is left.
          File('${copies.path}/film.mkv').deleteSync();
          expect(
            await gateway.showInFolder('film.mkv', 7),
            OpenFileResult.opened,
          );
          expect(launched.last.$2, '${folder.path}${sep}film.mkv');
        });

        test('before deleting the original: with the copy it confirms, '
            'without it says it is the only file', () async {
          final gateway = withCopies();
          await gateway.exportFinished([finished]);

          final withCopy = await gateway.confirmExported('film.mkv', 7);
          expect(withCopy.status, ExportCheckStatus.confirmed);
          expect(withCopy.directory, folder.path);

          // The person deleted their copy: nobody will make it again.
          File('${copies.path}/film.mkv').deleteSync();
          final withoutCopy = await gateway.confirmExported('film.mkv', 7);
          expect(withoutCopy.status, ExportCheckStatus.noCopy);
          expect(withoutCopy.directory, folder.path);

          // A file never copied: the same.
          expect(
            (await gateway.confirmExported('other.mkv', 7)).status,
            ExportCheckStatus.noCopy,
          );
        });

        test('a copy of another size is not the copy', () async {
          final gateway = withCopies();
          await gateway.exportFinished([finished]);
          File('${copies.path}/film.mkv').writeAsBytesSync(List.filled(3, 0));

          expect(
            (await gateway.confirmExported('film.mkv', 7)).status,
            ExportCheckStatus.noCopy,
          );
        });

        // Name and size alone confirmed the copy of another file: the X
        // would have deleted this one's only instance without a warning.
        test('the copy of another file with the same name and the same '
            'size confirms nothing', () async {
          final gateway = withCopies();
          await gateway.exportFinished([finished]);

          // Removed and downloaded again: same name, same size, another
          // modification time.
          File(
            '${folder.path}/film.mkv',
          ).setLastModifiedSync(DateTime.now().add(const Duration(days: 1)));
          expect(
            (await gateway.confirmExported('film.mkv', 7)).status,
            ExportCheckStatus.noCopy,
          );
        });

        test('a failed copy opens the engine\'s file', () async {
          final gateway = withCopies(copySucceeds: false);

          await gateway.exportFinished([finished]);
          expect(copies.listSync(), isEmpty);
          expect(
            await gateway.openExport('film.mkv', 7),
            OpenFileResult.opened,
          );
          expect(launched.single.$2, '${folder.path}${sep}film.mkv');
        });

        test(
          'an earlier amuled already writing into the copies does not copy',
          () async {
            File('${copies.path}/film.mkv').writeAsBytesSync(List.filled(7, 0));
            final gateway = withCopies(incoming: copies.path);

            await gateway.exportFinished([finished]);
            expect(copies.listSync().map((entity) => entity.path), [
              '${copies.path}${sep}film.mkv',
            ]);
            expect(
              await gateway.openExport('film.mkv', 7),
              OpenFileResult.opened,
            );
            expect(launched.single.$2, '${copies.path}${sep}film.mkv');
          },
        );
      });
    });

    group('the chosen folder', () {
      late Directory root;
      late Directory data;
      late String defaultPath;
      late List<String?> picks;

      setUp(() {
        root = Directory.systemTemp.createTempSync('scelta');
        addTearDown(() => root.deleteSync(recursive: true));
        data = Directory('${root.path}/data')..createSync();
        Directory('${data.path}/Incoming').createSync();
        File('${data.path}/Incoming/film.mkv').writeAsStringSync('film');
        defaultPath = '${root.path}/Download/App';
        Directory(defaultPath).createSync(recursive: true);
        picks = [];
      });

      NeutralEngineGateway desktop({
        bool withPicker = true,
        String? chosen,
        String? export,
      }) {
        final gateway = NeutralEngineGateway(
          password: () async => 'pw',
          copyFile: (source, target, {abandon}) async {
            File(source).copySync(target);
            return true;
          },
          markDownloaded: (_) async => true,
          chooseFolder: withPicker ? () async => picks.removeAt(0) : null,
        );
        gateway.onFoldersResolved(
          DesktopFolders(
            dataDirPath: data.path,
            incomingDirPath: '${data.path}/Incoming',
            exportDirPath: export ?? defaultPath,
            exportWanted: true,
            defaultExportDirPath: defaultPath,
            chosenExportDirPath: chosen,
          ),
        );
        return gateway;
      }

      final finished = aDownload(
        name: 'film.mkv',
        sizeBytes: 4,
        status: DownloadStatus.completed,
      );

      test('is chosen, remembered, and the copies go there', () async {
        final film = Directory('${root.path}${sep}Film')..createSync();
        picks.add(film.path);
        final gateway = desktop();
        expect(gateway.saveFolder.value.canChoose, isTrue);

        expect(await gateway.chooseSaveFolder(), isTrue);

        expect(gateway.saveFolder.value.kind, SaveFolderKind.chosen);
        expect(gateway.saveFolder.value.path, film.path);
        expect(gateway.saveFolder.value.name, 'Film');
        expect(readDesktopChosenExportDir(data.path), film.path);
        await gateway.exportFinished([finished]);
        expect(File('${film.path}/film.mkv').existsSync(), isTrue);
        expect(Directory(defaultPath).listSync(), isEmpty);
      });

      test('cancelling is not an error, and changes nothing', () async {
        picks.add(null);
        final gateway = desktop();

        expect(await gateway.chooseSaveFolder(), isTrue);

        expect(gateway.saveFolder.value.kind, SaveFolderKind.downloads);
        expect(gateway.saveFolder.value.path, defaultPath);
        expect(readDesktopChosenExportDir(data.path), isNull);
      });

      test(
        'a folder in the engine\'s data is refused: Incoming is shared',
        () async {
          picks.add('${data.path}/Incoming');
          final gateway = desktop();

          expect(await gateway.chooseSaveFolder(), isFalse);

          expect(gateway.saveFolder.value.kind, SaveFolderKind.downloads);
          expect(readDesktopChosenExportDir(data.path), isNull);
        },
      );

      test('without a picker nothing is chosen', () async {
        final gateway = desktop(withPicker: false);

        expect(gateway.saveFolder.value.canChoose, isFalse);
        expect(await gateway.chooseSaveFolder(), isFalse);
      });

      test('resetting the choice goes back to the default folder', () async {
        final film = Directory('${root.path}/Film')..createSync();
        writeDesktopChosenExportDir(data.path, film.path);
        final gateway = desktop(chosen: film.path, export: film.path);
        expect(gateway.saveFolder.value.kind, SaveFolderKind.chosen);

        await gateway.resetSaveFolder();

        expect(gateway.saveFolder.value.kind, SaveFolderKind.downloads);
        expect(gateway.saveFolder.value.path, defaultPath);
        expect(readDesktopChosenExportDir(data.path), isNull);
      });

      test(
        'lost it says so, and found again on the app\'s return it is used again',
        () async {
          final film = '${root.path}/Disco/Film';
          final gateway = desktop(chosen: film);
          expect(gateway.saveFolder.value.kind, SaveFolderKind.unavailable);
          expect(gateway.saveFolder.value.path, defaultPath);

          Directory(film).createSync(recursive: true);
          await gateway.refresh();

          expect(gateway.saveFolder.value.kind, SaveFolderKind.chosen);
          expect(gateway.saveFolder.value.path, film);
        },
      );
    });

    group('the folders, looked at after the first frame', () {
      late Directory root;
      late Directory data;
      late Directory incoming;
      late Directory copies;
      late List<String> marked;
      late List<String> opened;

      setUp(() {
        root = Directory.systemTemp.createTempSync('cartelle');
        addTearDown(() => root.deleteSync(recursive: true));
        data = Directory('${root.path}/data')..createSync();
        incoming = Directory('${data.path}/Incoming')..createSync();
        copies = Directory('${root.path}/Download/App')
          ..createSync(recursive: true);
        marked = [];
        opened = [];
      });

      NeutralEngineGateway desktop() => NeutralEngineGateway(
        password: () async => 'pw',
        launchFile: (action, path) async {
          opened.add(path);
          return true;
        },
        copyFile: (source, target, {abandon}) async {
          File(source).copySync(target);
          return true;
        },
        markDownloaded: (path) async {
          marked.add(path);
          return true;
        },
        chooseFolder: () async => null,
      );

      DesktopFolders folders({
        String? incomingPath,
        String? exportPath,
        String? chosen,
        bool verified = true,
      }) => DesktopFolders(
        dataDirPath: data.path,
        incomingDirPath: incomingPath ?? incoming.path,
        exportDirPath: exportPath,
        exportWanted: true,
        defaultExportDirPath: copies.path,
        chosenExportDirPath: chosen,
        verified: verified,
      );

      final finished = aDownload(
        name: 'film.mkv',
        sizeBytes: 4,
        status: DownloadStatus.completed,
      );

      test('the expected folder is shown, but copied into only once verified, '
          'without waiting for the next read', () async {
        File('${incoming.path}/film.mkv').writeAsStringSync('film');
        final gateway = desktop()
          ..onFoldersResolved(
            folders(exportPath: copies.path, verified: false),
          );
        expect(gateway.saveFolder.value.path, copies.path);
        expect(
          gateway.saveFolder.value.canChoose,
          isFalse,
          reason: 'before looking at it no other is chosen',
        );

        await gateway.exportFinished([finished]);
        expect(copies.listSync(), isEmpty);

        gateway.onFoldersResolved(folders(exportPath: copies.path));
        expect(gateway.saveFolder.value.canChoose, isTrue);
        // An empty read: it waits for the round already started, and the
        // copy cannot come from it.
        await gateway.exportFinished(const []);
        expect(File('${copies.path}/film.mkv').existsSync(), isTrue);
      });

      test(
        'an adopted amuled writing elsewhere: copies come from there',
        () async {
          final adopted = Directory('${root.path}/VecchiaIncoming')
            ..createSync();
          File('${adopted.path}/film.mkv').writeAsStringSync('film');
          final gateway = desktop()
            ..onFoldersResolved(folders(exportPath: copies.path));
          await gateway.exportFinished([finished]);
          expect(copies.listSync(), isEmpty);

          gateway.onFoldersResolved(
            folders(exportPath: copies.path).withIncomingDirPath(adopted.path),
          );
          await gateway.exportFinished([finished]);

          expect(File('${copies.path}/film.mkv').existsSync(), isTrue);
        },
      );

      test('a reset only with a choice to forget, in the fallback too', () {
        final gateway = desktop()..onFoldersResolved(folders());
        expect(gateway.saveFolder.value.kind, SaveFolderKind.fallback);
        expect(gateway.saveFolder.value.canReset, isFalse);

        gateway.onFoldersResolved(folders(chosen: '${root.path}/Film'));
        expect(gateway.saveFolder.value.kind, SaveFolderKind.fallback);
        expect(gateway.saveFolder.value.canReset, isTrue);

        gateway.onFoldersResolved(folders(exportPath: copies.path));
        expect(gateway.saveFolder.value.kind, SaveFolderKind.downloads);
        expect(gateway.saveFolder.value.canReset, isFalse);
      });

      test('an unreadable ledger is reported', () {
        File('${data.path}/$desktopExportLedgerName').writeAsStringSync('{');
        final gateway = desktop()
          ..onFoldersResolved(folders(exportPath: copies.path));

        expect(gateway.saveFolder.value.copiesHalted, isTrue);
      });

      test('a chosen folder that cannot be written to: copies in the default '
          'folder, and the settings row says so', () async {
        final film = Directory('${root.path}/Film')..createSync();
        Process.runSync('chmod', ['555', film.path]);
        addTearDown(() => Process.runSync('chmod', ['755', film.path]));
        File('${incoming.path}/film.mkv').writeAsStringSync('film');
        final gateway = desktop()
          ..onFoldersResolved(
            folders(exportPath: film.path, chosen: film.path),
          );
        expect(gateway.saveFolder.value.kind, SaveFolderKind.chosen);

        await gateway.exportFinished([finished]);

        expect(gateway.saveFolder.value.kind, SaveFolderKind.unavailable);
        expect(gateway.saveFolder.value.path, copies.path);
        expect(File('${copies.path}/film.mkv').existsSync(), isTrue);
      }, skip: Platform.isWindows ? 'chmod does not exist' : false);

      test('opening the engine\'s file marks it as downloaded; the copy '
          'already is', () async {
        File('${incoming.path}/film.mkv').writeAsStringSync('film');
        final gateway = desktop()..onFoldersResolved(folders());

        expect(await gateway.openExport('film.mkv', 4), OpenFileResult.opened);
        expect(marked, ['${incoming.path}${sep}film.mkv']);
        expect(
          await gateway.showInFolder('film.mkv', 4),
          OpenFileResult.opened,
        );
        expect(marked, hasLength(1), reason: 'showing it does not open it');

        gateway.onFoldersResolved(folders(exportPath: copies.path));
        await gateway.exportFinished([finished]);
        marked.clear();
        expect(await gateway.openExport('film.mkv', 4), OpenFileResult.opened);
        expect(opened.last, '${copies.path}${sep}film.mkv');
        expect(marked, isEmpty);
      });
    });

    test('a desktop engine that does not start does not stay «running»', () {
      final gateway = NeutralEngineGateway(password: () async => 'pw');
      expect(gateway.lifecycle.value.phase, EngineRunPhase.running);

      gateway.onEngineFailed(EngineFailure.missingBinaries);

      expect(gateway.lifecycle.value.phase, EngineRunPhase.failed);
      expect(gateway.lifecycle.value.failure, EngineFailure.missingBinaries);
      expect(gateway.lifecycle.value.isHeld, isTrue);
      expect(gateway.lifecycle.value.nativeControlAvailable, isFalse);
    });
  });

  group('copies folder', () {
    test('at start it reads where the copies go', () async {
      answerHost(
        'getSaveFolder',
        (_) =>
            NativeSaveFolder(kind: NativeSaveFolderKind.chosen, name: 'Film'),
      );

      final gateway = await started();

      expect(gateway.saveFolder.value.kind, SaveFolderKind.chosen);
      expect(gateway.saveFolder.value.name, 'Film');
      expect(gateway.saveFolder.value.canChoose, isTrue);
    });

    test('a lost folder arrives from the channel, with its name', () async {
      final gateway = await started();

      await emit('onSaveFolderChanged', [
        NativeSaveFolder(kind: NativeSaveFolderKind.unavailable, name: 'Film'),
      ]);

      expect(gateway.saveFolder.value.kind, SaveFolderKind.unavailable);
      expect(gateway.saveFolder.value.name, 'Film');
    });

    test('the chosen folder and the return to Download show at once', () async {
      final gateway = await started();
      answerHost(
        'chooseSaveFolder',
        (_) =>
            NativeSaveFolder(kind: NativeSaveFolderKind.chosen, name: 'Film'),
      );
      answerHost(
        'resetSaveFolder',
        (_) => NativeSaveFolder(kind: NativeSaveFolderKind.downloads),
      );

      expect(await gateway.chooseSaveFolder(), isTrue);
      expect(gateway.saveFolder.value.kind, SaveFolderKind.chosen);

      await gateway.resetSaveFolder();
      expect(gateway.saveFolder.value.kind, SaveFolderKind.downloads);
      expect(gateway.saveFolder.value.name, isNull);
    });

    test(
      'a denied permission tells whoever chose, and changes nothing',
      () async {
        final gateway = await started();
        failHost('chooseSaveFolder');

        expect(await gateway.chooseSaveFolder(), isFalse);
        expect(gateway.saveFolder.value.kind, SaveFolderKind.downloads);
      },
    );
  });

  group('home sharing', () {
    NativeLanSharing sharing({
      bool listening = true,
      NativeLanReason reason = NativeLanReason.none,
    }) => NativeLanSharing(
      available: true,
      enabled: true,
      listening: listening,
      reason: reason,
      wifiPrefix: '192.168.1.0/24',
      onKnownNetwork: true,
      port: 1234,
      uploadLowered: true,
    );

    test('a phone serves, a desktop plays: only the desktop is a client', () {
      // The host app builds the client's pieces (the paired phones, the QR
      // listener, the player of a phone's files) from this alone. The phone
      // is never one, even with sharing unavailable — the iPhone before it
      // serves — and the desktop always is, though it never serves.
      expect(
        NativeEngineGateway(
          config: _config,
          binaryMessenger: messenger,
        ).lanClientAvailable,
        isFalse,
      );
      final desktop = NeutralEngineGateway(password: () async => 'pw');
      expect(desktop.lanClientAvailable, isTrue);
      expect(desktop.lanSharing.value.available, isFalse);
    });

    Future<NativeEngineGateway> startedWithLan() {
      answerHost('getLanSharing', (_) => sharing());
      answerHost(
        'getLanClients',
        (_) => [NativeLanClient(id: 'a' * 32, name: 'Desktop', pairedAtMs: 7)],
      );
      answerHost(
        'getLanPlaybacks',
        (_) => [
          NativeLanPlayback(
            clientId: 'a' * 32,
            clientName: 'Desktop',
            fileName: 'Film.mkv',
          ),
        ],
      );
      return started(config: _lanConfig);
    }

    test(
      'the configuration reaches the native side, and without it stays null',
      () async {
        final received = <NativeEngineConfig>[];
        messenger.setMockMessageHandler('$_prefix.EngineHostApi.configure', (
          message,
        ) async {
          final args = _codec.decodeMessage(message)! as List<Object?>;
          received.add(args.single! as NativeEngineConfig);
          return _codec.encodeMessage(<Object?>[null]);
        });
        answerHost('getEngineState', (_) => state(NativeEnginePhase.running));
        answerHost('getLanSharing', (_) => sharing());
        answerHost('getLanClients', (_) => <NativeLanClient>[]);

        await NativeEngineGateway(
          config: _lanConfig,
          binaryMessenger: messenger,
        ).start();
        await NativeEngineGateway(
          config: _config,
          binaryMessenger: messenger,
        ).start();

        expect(received.first.lanShare!.port, 1234);
        expect(received.first.lanShare!.serviceType, '_example._tcp');
        expect(received.first.lanShare!.streamUploadCapKibps, 100);
        expect(received.last.lanShare, isNull);
      },
    );

    test('at start it reads the state and the paired devices', () async {
      final gateway = await startedWithLan();

      final lan = gateway.lanSharing.value;
      expect(lan.available, isTrue);
      expect(lan.enabled, isTrue);
      expect(lan.listening, isTrue);
      expect(lan.reason, isNull);
      expect(lan.wifiPrefix, '192.168.1.0/24');
      expect(lan.onKnownNetwork, isTrue);
      expect(lan.port, 1234);
      expect(lan.uploadLowered, isTrue);
      expect(gateway.lanClients.value.single.id, 'a' * 32);
      expect(gateway.lanClients.value.single.name, 'Desktop');
      expect(gateway.lanClients.value.single.pairedAtMs, 7);
    });

    test(
      'without a configuration it is not there, and the native side is not asked',
      () async {
        var asked = 0;
        answerHost('getLanSharing', (_) {
          asked += 1;
          return sharing();
        });
        final gateway = await started();

        expect(gateway.lanSharing.value.available, isFalse);
        expect(asked, 0);
        // Even an event arriving by mistake does not make it appear.
        await emit('onLanSharingChanged', [sharing()]);
        expect(gateway.lanSharing.value.available, isFalse);
        expect(
          await gateway.beginPairing(
            '192.168.1.20',
            53123,
            '5' * 32,
            'Desktop',
          ),
          PairingOutcome.unavailable,
        );
      },
    );

    test(
      'every pause reason arrives from the channel with its meaning',
      () async {
        final gateway = await startedWithLan();
        for (final (native, expected) in [
          (NativeLanReason.off, LanSharingReason.off),
          (NativeLanReason.serviceStopped, LanSharingReason.serviceStopped),
          (NativeLanReason.noWifi, LanSharingReason.noWifi),
          (NativeLanReason.noIpv4, LanSharingReason.noIpv4),
          (NativeLanReason.unknownNetwork, LanSharingReason.unknownNetwork),
          (NativeLanReason.bindFailed, LanSharingReason.bindFailed),
        ]) {
          await emit('onLanSharingChanged', [
            sharing(listening: false, reason: native),
          ]);
          expect(gateway.lanSharing.value.reason, expected);
          expect(gateway.lanSharing.value.listening, isFalse);
        }
      },
    );

    test('the device list follows the channel', () async {
      final gateway = await startedWithLan();

      await emit('onLanClientsChanged', [<NativeLanClient>[]]);

      expect(gateway.lanClients.value, isEmpty);
    });

    test(
      'at start it reads who is playing, then the channel says it',
      () async {
        final gateway = await startedWithLan();

        final playback = gateway.lanPlaybacks.value.single;
        expect(playback.clientId, 'a' * 32);
        expect(playback.clientName, 'Desktop');
        expect(playback.fileName, 'Film.mkv');

        await emit('onLanPlaybacksChanged', [
          [
            NativeLanPlayback(
              clientId: 'b' * 32,
              clientName: 'TV',
              fileName: 'Concerto.mp4',
            ),
            NativeLanPlayback(
              clientId: 'a' * 32,
              clientName: 'Desktop',
              fileName: 'Film.mkv',
            ),
          ],
        ]);
        expect(gateway.lanPlaybacks.value.map((p) => p.clientName), [
          'TV',
          'Desktop',
        ]);

        await emit('onLanPlaybacksChanged', [<NativeLanPlayback>[]]);
        expect(gateway.lanPlaybacks.value, isEmpty);
      },
    );

    test(
      'stopping a playback reaches the native side with the device',
      () async {
        final stopped = <Object?>[];
        answerHost('stopLanPlayback', (args) {
          stopped.add(args.single);
          return null;
        });
        final gateway = await startedWithLan();

        await gateway.stopLanPlayback('a' * 32);

        expect(stopped, ['a' * 32]);
      },
    );

    test('without sharing nobody plays, not even through an event', () async {
      final gateway = await started();

      await emit('onLanPlaybacksChanged', [
        [
          NativeLanPlayback(
            clientId: 'a' * 32,
            clientName: 'Desktop',
            fileName: 'Film.mkv',
          ),
        ],
      ]);

      expect(gateway.lanPlaybacks.value, isEmpty);
    });

    test('switch, revocation and cancellation reach the native side', () async {
      final calls = <String>[];
      answerHost('setLanSharing', (args) {
        calls.add('set ${args.single}');
        return null;
      });
      answerHost('revokeLanClient', (args) {
        calls.add('revoke ${args.single}');
        return null;
      });
      answerHost('cancelPairing', (_) {
        calls.add('cancel');
        return null;
      });
      final gateway = await startedWithLan();

      await gateway.setLanSharing(false);
      await gateway.revokeLanClient('a' * 32);
      await gateway.cancelPairing();

      expect(calls, ['set false', 'revoke ${'a' * 32}', 'cancel']);
    });

    test('every pairing outcome has its meaning', () async {
      final gateway = await startedWithLan();
      for (final (native, expected) in [
        (NativePairingOutcome.paired, PairingOutcome.paired),
        (NativePairingOutcome.unavailable, PairingOutcome.unavailable),
        (NativePairingOutcome.sharingOff, PairingOutcome.sharingOff),
        (NativePairingOutcome.serviceStopped, PairingOutcome.serviceStopped),
        (NativePairingOutcome.bindFailed, PairingOutcome.bindFailed),
        (NativePairingOutcome.noWifi, PairingOutcome.noWifi),
        (NativePairingOutcome.noIpv4, PairingOutcome.noIpv4),
        (NativePairingOutcome.notSameNetwork, PairingOutcome.notSameNetwork),
        (NativePairingOutcome.announceFailed, PairingOutcome.announceFailed),
        (NativePairingOutcome.expired, PairingOutcome.expired),
        (NativePairingOutcome.cancelled, PairingOutcome.cancelled),
      ]) {
        answerHost('beginPairing', (args) {
          expect(args, ['192.168.1.20', 53123, '5' * 32, 'Desktop']);
          return native;
        });
        expect(
          await gateway.beginPairing(
            '192.168.1.20',
            53123,
            '5' * 32,
            'Desktop',
          ),
          expected,
        );
      }
    });

    test('a broken channel does not pair and does not throw', () async {
      failHost('beginPairing');
      final gateway = await startedWithLan();

      expect(
        await gateway.beginPairing('192.168.1.20', 53123, '5' * 32, 'Desktop'),
        PairingOutcome.unavailable,
      );
    });

    test('every camera outcome arrives from the channel', () async {
      final gateway = await startedWithLan();
      for (final (native, expected) in [
        (NativeCameraResult.opened, PairingCameraResult.opened),
        (NativeCameraResult.noApp, PairingCameraResult.noApp),
      ]) {
        answerHost('openCamera', (_) => native);
        expect(await gateway.openPairingCamera(), expected);
      }
    });

    test(
      'a broken channel does not open the camera, and does not throw',
      () async {
        failHost('openCamera');
        final gateway = await startedWithLan();

        expect(await gateway.openPairingCamera(), PairingCameraResult.noApp);
      },
    );

    test(
      'without sharing the camera is not asked of the native side',
      () async {
        var asked = 0;
        answerHost('openCamera', (_) {
          asked += 1;
          return NativeCameraResult.opened;
        });
        final gateway = await started();

        expect(await gateway.openPairingCamera(), PairingCameraResult.noApp);
        expect(asked, 0);
      },
    );

    test('the desktop does not share', () async {
      final gateway = NeutralEngineGateway(password: () async => 'pw');

      expect(gateway.lanSharing.value.available, isFalse);
      expect(gateway.lanClients.value, isEmpty);
      expect(
        await gateway.beginPairing('192.168.1.20', 53123, '5' * 32, 'Desktop'),
        PairingOutcome.unavailable,
      );
      expect(await gateway.openPairingCamera(), PairingCameraResult.noApp);
    });
  });

  group('home sharing served from Dart (iOS)', () {
    NativeLanFrontFacts facts({bool held = true}) => NativeLanFrontFacts(
      held: held,
      wifiUp: true,
      address: '192.168.1.30',
      prefixLength: 24,
      gateway: '192.168.1.1',
      dnsServers: ['192.168.1.1'],
    );

    test('no front where the native side serves by itself', () async {
      answerHost('hasLanFront', (_) => false);
      final gateway = await started(config: _lanConfig);

      expect(await gateway.lanTlsFront(), isNull);
    });

    test('nor without sharing in the configuration', () async {
      var asked = 0;
      answerHost('hasLanFront', (_) {
        asked += 1;
        return true;
      });
      final gateway = await started();

      expect(await gateway.lanTlsFront(), isNull);
      expect(asked, 0);
    });

    test('the front: facts from the channel, identity, open, close', () async {
      final calls = <List<Object?>>[];
      answerHost('hasLanFront', (_) => true);
      answerHost('getLanFrontFacts', (_) => facts(held: false));
      answerHost(
        'prepareLanFront',
        (_) => NativeLanFrontInfo(
          fingerprint: 'f' * 64,
          dataDir: '/data/amule-lan',
          incomingDir: '/data/amule/Incoming',
          deviceName: 'iPhone',
        ),
      );
      answerHost('openLanFront', (args) {
        calls.add(['open', ...args]);
        return NativeLanFrontOpen.listening;
      });
      answerHost('closeLanFront', (_) {
        calls.add(['close']);
        return null;
      });
      answerHost('setLanStreaming', (args) {
        calls.add(['streaming', ...args]);
        return null;
      });
      final gateway = await started(config: _lanConfig);
      final front = (await gateway.lanTlsFront())!;

      expect(front.facts.value.held, isFalse);
      await emit('onLanFrontFactsChanged', [facts()]);
      expect(front.facts.value.held, isTrue);
      expect(front.facts.value.address, '192.168.1.30');
      expect(front.facts.value.dnsServers, ['192.168.1.1']);

      final info = (await front.prepare())!;
      expect(info.fingerprint, 'f' * 64);
      expect(info.incomingDir, '/data/amule/Incoming');
      expect(
        await front.open(
          address: '192.168.1.30',
          port: 1234,
          relayPort: 50000,
          relaySecret: 's' * 32,
          advertise: true,
        ),
        LanTlsFrontOpen.listening,
      );
      await front.setStreaming(true);
      await front.close();

      // The service type is the app's, from the configuration.
      expect(calls, [
        ['open', '192.168.1.30', 1234, '_example._tcp', 50000, 's' * 32, true],
        ['streaming', true],
        ['close'],
      ]);
    });

    test('a broken channel is a port that did not open', () async {
      answerHost('hasLanFront', (_) => true);
      answerHost('getLanFrontFacts', (_) => facts());
      failHost('openLanFront');
      failHost('prepareLanFront');
      final gateway = await started(config: _lanConfig);
      final front = (await gateway.lanTlsFront())!;

      expect(await front.prepare(), isNull);
      expect(
        await front.open(
          address: '192.168.1.30',
          port: 1234,
          relayPort: 50000,
          relaySecret: 's' * 32,
          advertise: false,
        ),
        LanTlsFrontOpen.bindFailed,
      );
    });

    test('an attached host answers in the native side\'s place', () async {
      var nativeAsked = 0;
      for (final method in [
        'setLanSharing',
        'revokeLanClient',
        'cancelPairing',
        'beginPairing',
        'stopLanPlayback',
      ]) {
        answerHost(method, (_) {
          nativeAsked += 1;
          return null;
        });
      }
      answerHost('stopEngine', (_) => null);
      final gateway = await started(config: _lanConfig);
      final host = _FakeLanHost();
      gateway.attachLanHost(host);

      expect(gateway.lanSharing.value.available, isTrue);
      host.playbacks.value = const [
        LanPlayback(clientId: 'c', clientName: 'Desktop', fileName: 'Film.mkv'),
      ];
      expect(gateway.lanPlaybacks.value.single.fileName, 'Film.mkv');
      // A native event no longer overwrites what the host says.
      await emit('onLanSharingChanged', [
        NativeLanSharing(
          available: false,
          enabled: false,
          listening: false,
          reason: NativeLanReason.off,
          onKnownNetwork: false,
          uploadLowered: false,
        ),
      ]);
      expect(gateway.lanSharing.value.available, isTrue);

      await gateway.setLanSharing(true);
      await gateway.revokeLanClient('c');
      await gateway.stopLanPlayback('c');
      await gateway.cancelPairing();
      expect(
        await gateway.beginPairing('192.168.1.20', 53123, '5' * 32, 'Desktop'),
        PairingOutcome.paired,
      );
      // «Ferma» stops sharing too, as the Android service does.
      await gateway.stopEngine();

      expect(host.calls, [
        'set true',
        'revoke c',
        'stop c',
        'cancel',
        'pair 192.168.1.20 53123 Desktop',
        'set false',
      ]);
      expect(nativeAsked, 0);
    });
  });
}

class _FakeLanHost implements LanServeHost {
  final List<String> calls = [];

  @override
  final ValueNotifier<LanSharing> sharing = ValueNotifier(
    const LanSharing(available: true, enabled: true, listening: true),
  );

  @override
  final ValueNotifier<List<LanClient>> clients = ValueNotifier(const []);

  @override
  final ValueNotifier<List<LanPlayback>> playbacks = ValueNotifier(const []);

  @override
  Future<void> start() async {}

  @override
  Future<void> setSharing(bool enabled) async => calls.add('set $enabled');

  @override
  Future<void> revoke(String id) async => calls.add('revoke $id');

  @override
  Future<void> stopPlayback(String clientId) async =>
      calls.add('stop $clientId');

  @override
  Future<void> cancelPairing() async => calls.add('cancel');

  @override
  Future<PairingOutcome> beginPairing(
    String host,
    int port,
    String secret,
    String name,
  ) async {
    calls.add('pair $host $port $name');
    return PairingOutcome.paired;
  }
}
