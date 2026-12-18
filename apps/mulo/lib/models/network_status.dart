import 'package:amule_api/models.dart';
import 'package:amule_engine/models.dart';

/// What to say about the network, without the words or colours yet: those are
/// the UI's.
///
/// One value for the header pill and for the technical details, which must say
/// the same thing. And it is a value that changes rarely: whoever observes it
/// with a `select` does not rebuild at every read of the speeds.
enum NetworkStatus {
  waitingForWifi,
  stopped,
  failed,
  starting,
  unavailable,
  notReady,
  optimal,
  connecting,
  disconnected;

  /// The engine is alive and trying: the dot pulses. A stop, a failure or a
  /// network down do not pulse, because on their own they do not change.
  bool get isAlive => switch (this) {
    NetworkStatus.starting ||
    NetworkStatus.notReady ||
    NetworkStatus.optimal ||
    NetworkStatus.connecting => true,
    NetworkStatus.waitingForWifi ||
    NetworkStatus.stopped ||
    NetworkStatus.failed ||
    NetworkStatus.unavailable ||
    NetworkStatus.disconnected => false,
  };
}

/// The network state as the person using the app sees it.
NetworkStatus networkStatusOf(
  EngineLifecycle lifecycle,
  SyncedValue<EngineStatus> status,
) => heldNetworkStatusOf(lifecycle) ?? reportedNetworkStatusOf(status);

/// The state of an engine stopped on purpose; `null` if it runs or is starting.
///
/// It wins over `/status`: stopped, nobody answers, and its silence would say
/// «non risponde» of an engine that is not supposed to answer.
NetworkStatus? heldNetworkStatusOf(EngineLifecycle lifecycle) =>
    switch (lifecycle.phase) {
      EngineRunPhase.waitingForWifi => NetworkStatus.waitingForWifi,
      EngineRunPhase.stopped => NetworkStatus.stopped,
      EngineRunPhase.failed => NetworkStatus.failed,
      EngineRunPhase.starting || EngineRunPhase.running => null,
    };

/// The network state as `/status` tells it, without looking at the engine's phase.
NetworkStatus reportedNetworkStatusOf(SyncedValue<EngineStatus> status) =>
    switch (status) {
      SyncedLoading() => NetworkStatus.starting,
      SyncedFailure() => NetworkStatus.unavailable,
      // It is not a matter of Internet: the daemon behind `amuleapi` is not
      // attached yet.
      SyncedData(value: EngineStatus(ecConnected: false)) =>
        NetworkStatus.notReady,
      // A limited connection is connected: the pill says «Connesso», and the
      // technical details show the difference (`QualityBadge`).
      SyncedData(:final value) => switch (value.quality) {
        ConnectionQuality.optimal ||
        ConnectionQuality.limited => NetworkStatus.optimal,
        ConnectionQuality.connecting => NetworkStatus.connecting,
        ConnectionQuality.disconnected => NetworkStatus.disconnected,
      },
    };
