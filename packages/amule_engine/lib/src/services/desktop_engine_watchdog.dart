import 'dart:async';
import 'dart:convert';

/// How often the watchdog asks `GET /api/v1/health`.
const Duration engineWatchdogInterval = Duration(seconds: 15);

/// How long a probe waits for an answer: past it, the probe has failed.
const Duration engineHealthProbeTimeout = Duration(seconds: 5);

/// How long the engine must go without a healthy answer, with amuled alive,
/// after having been healthy, before it is called hung. One minute: a single
/// lost probe (a heavy read, a moment of load) is not enough.
const Duration engineHangThreshold = Duration(seconds: 60);

/// [engineHangThreshold] in failed probes in a row: four, and the last
/// healthy probe was a minute earlier. Probes are counted, not hours: a Mac
/// asleep between two probes does not make them look hours apart.
final int engineHangProbes =
    engineHangThreshold.inSeconds ~/ engineWatchdogInterval.inSeconds;

/// After an automatic restart, how long a new hang means restarting does not
/// help: it stops and reports the failure, instead of killing and restarting
/// amuled in an endless loop. Measured on a monotonic clock, like the probes.
const Duration engineAutoRestartWindow = Duration(minutes: 10);

/// True if a `GET /api/v1/health` answer says the engine is healthy: `200`
/// and `ec_connected` true, i.e. amuleapi up **and** connected to amuled.
/// With amuled hung, amuleapi stays up for 30 s with the EC channel silent:
/// the status alone is not enough.
bool engineHealthAnswerIsHealthy({
  required int statusCode,
  required String body,
}) {
  if (statusCode != 200) return false;
  try {
    final decoded = jsonDecode(body);
    return decoded is Map && decoded['ec_connected'] == true;
  } on FormatException {
    return false;
  }
}

/// What to do with the desktop engine after a probe.
enum DesktopWatchdogAction {
  /// Healthy, or not unhealthy for long enough yet: keep watching.
  keepWatching,

  /// Hung: kill it and restart it.
  restart,

  /// Hung again shortly after an automatic restart: stop.
  giveUp,
}

/// The watchdog's decision, with no I/O.
///
/// [seenHealthy] is a healthy probe since the last start: an engine that
/// never became healthy, or becomes healthy slowly (a slow start), is the
/// start path's business, and the watchdog does not kill it.
/// [failedProbesInARow] are the probes failed since the last healthy one.
/// [daemonAlive] says whether amuled, ours, is still alive: an amuled that
/// exited is already reported by whoever watches its exit, and an adopted
/// one that cannot be proven alive is not touched. [sinceAutoRestart] is how
/// long ago the last restart made from here was, null if none.
///
/// Born on 2026-11-18: amuled hit a SIGSEGV inside
/// `CPreferences::GetServerListURLs()`, its signal handler crashed again and
/// the process stayed alive at 900% CPU, not answering; amuleapi exited
/// after 30 s, and the app retried «Connection refused» forever
/// (docs/vendor/amule.md).
DesktopWatchdogAction desktopWatchdogAction({
  required bool seenHealthy,
  required int failedProbesInARow,
  required bool daemonAlive,
  required Duration? sinceAutoRestart,
}) {
  if (!seenHealthy || !daemonAlive || failedProbesInARow < engineHangProbes) {
    return DesktopWatchdogAction.keepWatching;
  }
  if (_autoRestartSpent(sinceAutoRestart)) return DesktopWatchdogAction.giveUp;
  return DesktopWatchdogAction.restart;
}

/// What to do with an amuled of ours that exited by itself, without us
/// stopping it (not [DesktopDaemonService.stop], not the watchdog killing
/// it): restart it, with the same cap as hangs — one automatic restart every
/// [engineAutoRestartWindow], whatever the cause — and an exit within that
/// window is reported as a failure, so an amuled that crashes at every start
/// does not go round in circles. Never [DesktopWatchdogAction.keepWatching]:
/// a daemon that exited is no longer there to watch.
///
/// Born on 2026-11-18: amuled 3.2.0 on macOS, deleting a downloading file
/// with writes still queued, terminated by itself with
/// `mutex lock failed: Invalid argument` (docs/vendor/amule.md), and the app
/// stayed stuck until it was closed and reopened.
DesktopWatchdogAction desktopUnexpectedExitAction({
  required Duration? sinceAutoRestart,
}) => _autoRestartSpent(sinceAutoRestart)
    ? DesktopWatchdogAction.giveUp
    : DesktopWatchdogAction.restart;

// An automatic restart made less than [engineAutoRestartWindow] ago: the
// budget, a single one for hangs and exits.
bool _autoRestartSpent(Duration? sinceAutoRestart) =>
    sinceAutoRestart != null && sinceAutoRestart < engineAutoRestartWindow;

/// The shell of [desktopWatchdogAction]: probes at intervals, and applies the
/// decision with the functions of whoever creates it ([DesktopDaemonService]).
///
/// One probe at a time: a restart (stop, start again) takes longer than an
/// interval, and no probe runs meanwhile. After [stop] it does nothing more,
/// even with a probe already in flight.
class DesktopEngineWatchdog {
  DesktopEngineWatchdog({
    required this._probeHealthy,
    required this._daemonAlive,
    required this._restart,
    required this._giveUp,
    Duration Function()? elapsed,
  }) : _elapsed = elapsed ?? _monotonicClock();

  static Duration Function() _monotonicClock() {
    final watch = Stopwatch()..start();
    return () => watch.elapsed;
  }

  /// True if `GET /api/v1/health` answers healthy.
  final Future<bool> Function() _probeHealthy;

  /// True if amuled, ours, can still be proven alive.
  final Future<bool> Function() _daemonAlive;

  /// Kills amuled and restarts it; true if the engine started again and is
  /// to be watched further.
  final Future<bool> Function() _restart;

  /// Hung again after the restart: report the failure.
  final void Function() _giveUp;

  /// The elapsed time, monotonic: the system clock jumps (sleep, a corrected
  /// clock) and would make a recent restart look long ago.
  final Duration Function() _elapsed;

  Timer? _timer;
  bool _stopped = false;
  bool _busy = false;
  bool _seenHealthy = false;
  int _failedProbesInARow = 0;
  Duration? _lastAutoRestartAt;

  void start() {
    if (_stopped) return;
    _timer ??= Timer.periodic(engineWatchdogInterval, (_) => _tick());
  }

  void stop() {
    _stopped = true;
    _timer?.cancel();
    _timer = null;
  }

  /// amuled, ours, exited by itself: [desktopUnexpectedExitAction] with the
  /// same budget as hangs. With [DesktopWatchdogAction.restart] it counts it
  /// as an automatic restart and keeps watching the new engine, which the
  /// caller restarts; with [DesktopWatchdogAction.giveUp] it stops, and the
  /// caller reports the failure. Already stopped (after a failure, a restart
  /// that did not succeed) it restarts nothing more.
  DesktopWatchdogAction daemonExited() {
    if (_stopped) return DesktopWatchdogAction.giveUp;
    final lastRestart = _lastAutoRestartAt;
    final action = desktopUnexpectedExitAction(
      sinceAutoRestart: lastRestart == null ? null : _elapsed() - lastRestart,
    );
    if (action == DesktopWatchdogAction.restart) {
      _lastAutoRestartAt = _elapsed();
      // The new engine must become healthy before it can be called hung.
      _seenHealthy = false;
      _failedProbesInARow = 0;
    } else {
      stop();
    }
    return action;
  }

  Future<void> _tick() async {
    if (_busy || _stopped) return;
    _busy = true;
    try {
      final healthy = await _probeHealthy();
      // Only when unhealthy: on Windows asking costs a PowerShell.
      final alive = !healthy && await _daemonAlive();
      if (_stopped) return;
      if (healthy) _seenHealthy = true;
      _failedProbesInARow = healthy ? 0 : _failedProbesInARow + 1;
      final lastRestart = _lastAutoRestartAt;
      switch (desktopWatchdogAction(
        seenHealthy: _seenHealthy,
        failedProbesInARow: _failedProbesInARow,
        daemonAlive: alive,
        sinceAutoRestart: lastRestart == null ? null : _elapsed() - lastRestart,
      )) {
        case DesktopWatchdogAction.keepWatching:
          return;
        case DesktopWatchdogAction.giveUp:
          stop();
          _giveUp();
        case DesktopWatchdogAction.restart:
          _lastAutoRestartAt = _elapsed();
          // The new engine must become healthy before it can be called hung.
          _seenHealthy = false;
          _failedProbesInARow = 0;
          if (!await _restart()) stop();
      }
    } finally {
      _busy = false;
    }
  }
}
