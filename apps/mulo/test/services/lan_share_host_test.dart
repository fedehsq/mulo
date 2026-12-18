import 'package:amule_api/testing.dart';
import 'package:amule_engine/amule_engine.dart';
import 'package:amule_lan/amule_lan.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mule/services/lan_share_host.dart';

void main() {
  group('the server\'s state as the gateway shows it', () {
    test('every pause reason keeps its meaning, and it is available', () {
      for (final (reason, expected) in [
        (null, null),
        (LanServePauseReason.off, LanSharingReason.off),
        (LanServePauseReason.serviceStopped, LanSharingReason.serviceStopped),
        (LanServePauseReason.noWifi, LanSharingReason.noWifi),
        (LanServePauseReason.noIpv4, LanSharingReason.noIpv4),
        (LanServePauseReason.unknownNetwork, LanSharingReason.unknownNetwork),
        (LanServePauseReason.bindFailed, LanSharingReason.bindFailed),
      ]) {
        final sharing = lanSharingOf(
          LanServeState(
            enabled: true,
            listening: reason == null,
            reason: reason,
            wifiPrefix: '192.168.1.0/24',
            onKnownNetwork: true,
            port: 4714,
            uploadLowered: true,
          ),
        );
        expect(sharing.available, isTrue);
        expect(sharing.reason, expected);
        expect(sharing.wifiPrefix, '192.168.1.0/24');
        expect(sharing.port, 4714);
        expect(sharing.uploadLowered, isTrue);
      }
    });

    test('every pairing outcome keeps its name', () {
      for (final outcome in LanServePairingOutcome.values) {
        expect(pairingOutcomeOf(outcome).name, outcome.name);
      }
    });
  });

  group('amuled\'s limits', () {
    test('read, and the upload written with the download as it was', () async {
      final repository = FakeEngineRepository()
        ..preferencesAnswer = anEnginePreferences(
          maxDownloadKibps: 2048,
          maxUploadKibps: 256,
        );
      final bandwidth = EngineBandwidth(repository);

      expect(
        await bandwidth.read(),
        const LanBandwidthLimits(down: 2048, up: 256),
      );
      expect(await bandwidth.setUpload(100), isTrue);
      expect(repository.bandwidthWrites, [(2048, 100)]);
    });

    test('an engine that does not answer is no limits, and no write', () async {
      final bandwidth = EngineBandwidth(FakeEngineRepository());

      expect(await bandwidth.read(), isNull);
      expect(await bandwidth.setUpload(100), isFalse);
    });
  });

  test(
    'the engine counts as active only on the networks, and says so once',
    () {
      final lifecycle = ValueNotifier(
        const EngineLifecycle(phase: EngineRunPhase.starting),
      );
      final running = EngineRunning(lifecycle);
      var told = 0;
      void listener() => told += 1;
      running.addListener(listener);

      expect(running.value, isFalse);
      lifecycle.value = const EngineLifecycle(phase: EngineRunPhase.running);
      expect(running.value, isTrue);
      // The same phase again, with another field changed: nothing to tell.
      lifecycle.value = const EngineLifecycle(
        phase: EngineRunPhase.running,
        wifiOnly: false,
      );
      lifecycle.value = const EngineLifecycle(phase: EngineRunPhase.stopped);
      expect(told, 2);

      running.removeListener(listener);
      lifecycle.value = const EngineLifecycle(phase: EngineRunPhase.running);
      expect(told, 2);
    },
  );

  test('the front\'s facts and answers, as the server reads them', () async {
    final front = _FakeFront();
    final port = TlsFrontPort(front);

    expect(port.facts.value.held, isFalse);
    front.facts.value = const LanTlsFrontFacts(
      held: true,
      wifiUp: true,
      address: '192.168.1.30',
      prefixLength: 24,
      gateway: '192.168.1.1',
      dnsServers: ['192.168.1.1'],
    );
    expect(
      port.facts.value,
      const LanFrontFacts(
        held: true,
        wifiUp: true,
        address: '192.168.1.30',
        prefixLength: 24,
        gateway: '192.168.1.1',
        dnsServers: ['192.168.1.1'],
      ),
    );
    expect((await port.prepare())!.deviceName, 'iPhone');
    expect(
      await port.open(
        address: '192.168.1.30',
        port: 4714,
        relayPort: 50000,
        relaySecret: 's' * 32,
        advertise: true,
      ),
      LanFrontOpenResult.bindFailed,
    );
  });
}

class _FakeFront implements LanTlsFront {
  @override
  final ValueNotifier<LanTlsFrontFacts> facts = ValueNotifier(
    const LanTlsFrontFacts.none(),
  );

  @override
  Future<LanTlsFrontInfo?> prepare() async => const LanTlsFrontInfo(
    fingerprint: 'ffff',
    dataDir: '/data',
    incomingDir: '/in',
    deviceName: 'iPhone',
  );

  @override
  Future<LanTlsFrontOpen> open({
    required String address,
    required int port,
    required int relayPort,
    required String relaySecret,
    required bool advertise,
  }) async => LanTlsFrontOpen.bindFailed;

  @override
  Future<void> close() async {}

  @override
  Future<void> setStreaming(bool streaming) async {}
}
