import 'dart:async';

import 'package:amule_api/amule_api.dart';
import 'package:logger/logger.dart';

import 'engine_launcher.dart';
import 'mcp_tool_exception.dart';

/// How often to probe again while waiting for the engine.
const Duration readinessPollInterval = Duration(seconds: 1);

/// What the `/health` probe answered.
enum EngineProbe {
  /// Connected to `amuled`, with the first snapshot.
  ready,

  /// `amuleapi` answers, but the engine is still starting.
  warming,

  /// Nobody listens: the engine is not there.
  unreachable,
}

/// What to do after a probe read.
sealed class ReadinessStep {
  const ReadinessStep();
}

final class ReadinessReady extends ReadinessStep {
  const ReadinessReady();
}

final class ReadinessLaunch extends ReadinessStep {
  const ReadinessLaunch();
}

final class ReadinessWait extends ReadinessStep {
  const ReadinessWait();
}

/// Stop waiting: [message] tells the person what to do.
final class ReadinessGiveUp extends ReadinessStep {
  const ReadinessGiveUp(this.message);

  final String message;
}

/// The decision, pure: the shell carries it out.
///
/// An absent engine with nothing to launch is not waited for: it will not
/// start by itself, and a minute of waiting would only say the same thing
/// later. It is launched once per absence: an open app that does not start
/// the engine will not start it by being opened again, but an engine seen
/// ready and then gone (the app quit by the person) is launched again. A
/// launch that itself failed opened nothing, so the next call tries again; a
/// call that gives up after a launch that succeeded does not: on Windows a
/// second launch starts a second copy of the app, whose runner need not
/// guard against running twice.
ReadinessStep decideReadiness({
  required EngineProbe probe,
  required bool launched,
  required bool canLaunch,
  required Duration elapsed,
  required Duration timeout,
}) {
  if (probe == EngineProbe.ready) return const ReadinessReady();
  if (probe == EngineProbe.unreachable && !launched) {
    return canLaunch
        ? const ReadinessLaunch()
        : const ReadinessGiveUp(
            'The aMule engine is not running: open the app that runs it, '
            'then try again.',
          );
  }
  if (elapsed >= timeout) {
    return ReadinessGiveUp(
      launched
          ? 'The app was opened but the engine was not ready within '
                '${timeout.inSeconds} s: check the app, then try again.'
          : 'The engine was not ready within ${timeout.inSeconds} s: '
                'check the app, then try again.',
    );
  }
  return const ReadinessWait();
}

/// Waits for the engine to answer, opening the app if needed and possible.
///
/// It reads only `/health`, which needs no login: while the engine is down
/// the keychain is not touched, and the person sees no prompt for nothing.
class EngineReadinessService {
  EngineReadinessService({
    required this._repository,
    required this.timeout,
    this._launcher,
    DateTime Function()? now,
    Logger? logger,
  }) : _now = now ?? DateTime.now,
       _logger = logger ?? silentLogger();

  final P2pEngineRepository _repository;
  final EngineLauncher? _launcher;
  final Duration timeout;
  final DateTime Function() _now;
  final Logger _logger;

  bool _launched = false;

  // Concurrent calls share the same wait: one launch only.
  Future<void>? _pending;

  /// Returns when the engine is ready; otherwise throws [McpToolException]
  /// with `engine_unavailable`.
  Future<void> ensureReady() =>
      _pending ??= _waitUntilReady().whenComplete(() => _pending = null);

  Future<void> _waitUntilReady() async {
    final startedAt = _now();
    while (true) {
      final step = decideReadiness(
        probe: await _probe(),
        launched: _launched,
        canLaunch: _launcher != null,
        elapsed: _now().difference(startedAt),
        timeout: timeout,
      );
      switch (step) {
        case ReadinessReady():
          // The earlier launch did its job: if the app is quit later, the next
          // absence opens it again.
          _launched = false;
          return;
        case ReadinessGiveUp(:final message):
          throw McpToolException(McpErrorCode.engineUnavailable, message);
        case ReadinessLaunch():
          _launched = true;
          _logger.i('The engine does not answer: opening the app');
          try {
            await _launcher!.launch();
          } on Exception catch (error) {
            // Nothing was opened: left set, every later call would wait the
            // whole timeout for an app that never started.
            _launched = false;
            _logger.w('Opening the app failed', error: error);
            throw const McpToolException(
              McpErrorCode.engineUnavailable,
              'The engine is not running and the app could not be opened: '
              'open it by hand, then try again.',
            );
          }
        case ReadinessWait():
          await Future<void>.delayed(readinessPollInterval);
      }
    }
  }

  Future<EngineProbe> _probe() async {
    try {
      final health = await _repository.fetchHealth();
      return health.isReady ? EngineProbe.ready : EngineProbe.warming;
    } on NetworkException {
      return EngineProbe.unreachable;
    } on AmuleException catch (error) {
      // An odd answer comes from an `amuleapi` that is there: wait for it.
      _logger.d('Engine probe failed', error: error);
      return EngineProbe.warming;
    }
  }
}
