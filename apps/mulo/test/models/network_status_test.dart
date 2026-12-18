import 'package:amule_api/amule_api.dart';
import 'package:amule_api/testing.dart';
import 'package:amule_engine/models.dart';
import 'package:mule/models/network_status.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const running = EngineLifecycle(phase: EngineRunPhase.running);

  group('from /status', () {
    test('reading, error, daemon not attached', () {
      expect(
        networkStatusOf(running, const SyncedLoading()),
        NetworkStatus.starting,
      );
      expect(
        networkStatusOf(running, const SyncedFailure(NetworkException('down'))),
        NetworkStatus.unavailable,
      );
      expect(
        networkStatusOf(
          running,
          SyncedData(anEngineStatus(ecConnected: false)),
        ),
        NetworkStatus.notReady,
      );
    });

    test('the quality of the networks', () {
      NetworkStatus of(EngineStatus status) =>
          networkStatusOf(running, SyncedData(status));

      expect(of(anEngineStatus()), NetworkStatus.optimal);
      // Connected but not reachable by everyone: for the person using the
      // app it is connected.
      expect(of(anEngineStatus(highId: false)), NetworkStatus.optimal);
      expect(of(anEngineStatus(firewalledTcp: true)), NetworkStatus.optimal);
      // Closed on both networks the quality is "limited", but the pill says
      // «Connesso» all the same: the detail is in the technical details.
      final limited = anEngineStatus(highId: false, firewalledTcp: true);
      expect(limited.quality, ConnectionQuality.limited);
      expect(of(limited), NetworkStatus.optimal);
      expect(
        of(
          anEngineStatus(
            ed2kState: Ed2kConnectionState.connecting,
            kadState: KadConnectionState.disabled,
          ),
        ),
        NetworkStatus.connecting,
      );
      expect(
        of(
          anEngineStatus(
            ed2kState: Ed2kConnectionState.disconnected,
            kadState: KadConnectionState.disabled,
          ),
        ),
        NetworkStatus.disconnected,
      );
    });
  });

  test('an engine stopped on purpose wins over any /status', () {
    final optimal = SyncedData(anEngineStatus());
    const phases = {
      EngineRunPhase.waitingForWifi: NetworkStatus.waitingForWifi,
      EngineRunPhase.stopped: NetworkStatus.stopped,
      EngineRunPhase.failed: NetworkStatus.failed,
    };
    phases.forEach((phase, expected) {
      expect(networkStatusOf(EngineLifecycle(phase: phase), optimal), expected);
    });
    expect(
      heldNetworkStatusOf(
        const EngineLifecycle(phase: EngineRunPhase.starting),
      ),
      isNull,
    );
  });

  test('only what is alive pulses', () {
    // It used to be decided by comparing a colour: changing the theme's red
    // made a failed engine pulse.

    expect(NetworkStatus.values.where((status) => !status.isAlive).toSet(), {
      NetworkStatus.waitingForWifi,
      NetworkStatus.stopped,
      NetworkStatus.failed,
      NetworkStatus.unavailable,
      NetworkStatus.disconnected,
    });
  });
}
