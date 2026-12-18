/// Where the engine stands, seen from the side that starts it: what `/status`
/// cannot say, because with the engine stopped nobody answers.
enum EngineRunPhase { stopped, starting, running, waitingForWifi, failed }

/// Why the engine did not start.
enum EngineFailure {
  missingBinaries,
  gaveUp,
  storageUnavailable,
  serviceRefused,

  /// Desktop: `amuleapi`'s port is held by another program, which is left
  /// alone. Distinct from [serviceRefused] because here there is something to
  /// do: close that program.
  portInUse,

  /// Desktop, on Windows: there is a `muleLock` left by another start, and
  /// there it cannot be proven whose it is. The engine does not delete it
  /// (an amuled could be alive) and does not start until someone deletes it
  /// by hand: [serviceRefused]'s «close and reopen» would do nothing.
  staleLock,
}

/// Whether the person can be notified when a file is ready, and whether it can still be asked.
enum NotificationAccess { granted, canAsk, denied }

class EngineLifecycle {
  const EngineLifecycle({
    required this.phase,
    this.failure,
    this.wifiOnly = true,
    this.nativeControlAvailable = true,
    this.onMeteredWifi = false,
    this.notifications = NotificationAccess.granted,
    this.restartable = true,
    this.backgroundKeepAliveAvailable = false,
    this.backgroundKeepAlive = false,
  });

  final EngineRunPhase phase;
  final EngineFailure? failure;
  final bool wifiOnly;

  /// The side that starts the engine takes commands: stop it, restart it,
  /// «Wi-Fi only». False where nobody commands it (the desktop, where the
  /// daemon is a child process): those controls are not shown, rather than
  /// showing controls that do nothing.
  final bool nativeControlAvailable;

  /// The current network is a metered Wi-Fi: waiting for «the Wi-Fi» is not
  /// enough here, the phone already has one and it will not change on its
  /// own.
  final bool onMeteredWifi;

  final NotificationAccess notifications;

  /// A failed engine can be started again from the app. False where only a
  /// new launch of the app starts it again (iOS: the engine runs in the
  /// app's process): there a failure advises closing and reopening the app,
  /// as on the desktop, and «Riavvia» is not offered.
  final bool restartable;

  /// The person can ask the engine to keep running in the background, and
  /// the switch is offered (iOS: a silent audio session while downloading).
  /// False where nothing would change: Android's foreground service always
  /// keeps it, the desktop's app always runs.
  final bool backgroundKeepAliveAvailable;

  /// That switch, as the native side keeps it; false where not available.
  final bool backgroundKeepAlive;

  /// «Riavvia»/«Avvia» does something here: the native side takes commands,
  /// and the engine is not a failure only a new launch undoes.
  bool get canRestart =>
      nativeControlAvailable && (phase != EngineRunPhase.failed || restartable);

  /// The engine is not there, and that is known: there is no point asking it
  /// anything, and its silence is not an error.
  bool get isHeld => switch (phase) {
    EngineRunPhase.stopped ||
    EngineRunPhase.waitingForWifi ||
    EngineRunPhase.failed => true,
    EngineRunPhase.starting || EngineRunPhase.running => false,
  };

  @override
  bool operator ==(Object other) =>
      other is EngineLifecycle &&
      other.phase == phase &&
      other.failure == failure &&
      other.wifiOnly == wifiOnly &&
      other.nativeControlAvailable == nativeControlAvailable &&
      other.onMeteredWifi == onMeteredWifi &&
      other.notifications == notifications &&
      other.restartable == restartable &&
      other.backgroundKeepAliveAvailable == backgroundKeepAliveAvailable &&
      other.backgroundKeepAlive == backgroundKeepAlive;

  @override
  int get hashCode => Object.hash(
    phase,
    failure,
    wifiOnly,
    nativeControlAvailable,
    onMeteredWifi,
    notifications,
    restartable,
    backgroundKeepAliveAvailable,
    backgroundKeepAlive,
  );
}
