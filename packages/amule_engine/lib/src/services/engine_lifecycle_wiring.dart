import 'package:amule_api/amule_api.dart';

import 'dart:async';

import '../models/engine_lifecycle.dart';
import 'engine_gateway.dart';

/// True when the engine goes back to starting or running from another phase:
/// it is a new engine, and what was decided about the old one (the wait
/// between rejected logins) no longer holds. The initial state does not
/// count: it is not a change.
bool engineCameBack(EngineRunPhase previous, EngineRunPhase current) =>
    previous != current &&
    (current == EngineRunPhase.starting || current == EngineRunPhase.running);

/// Binds the engine's state and the app's to the services that read from it.
///
/// Outside `bootstrap.dart` so it can be tested: this is where a stopped
/// engine must silence the reads and the search, and the app coming back must
/// re-read everything.
class EngineLifecycleWiring {
  EngineLifecycleWiring._(
    this._gateway,
    this._sync,
    this._search,
    this._onEngineCameBack,
  ) : _phase = _gateway.lifecycle.value.phase;

  final EngineGateway _gateway;
  final EngineSyncService _sync;
  final SearchService _search;
  final void Function()? _onEngineCameBack;
  EngineRunPhase _phase;

  void _follow() {
    final lifecycle = _gateway.lifecycle.value;
    _sync.setNativeStarting(lifecycle.phase == EngineRunPhase.starting);
    _sync.setHeld(lifecycle.isHeld);
    _search.setHeld(lifecycle.isHeld);
    final previous = _phase;
    _phase = lifecycle.phase;
    if (engineCameBack(previous, lifecycle.phase)) _onEngineCameBack?.call();
  }

  /// The app comes back to the foreground: an event lost while nobody was
  /// looking must not leave a stale state on screen.
  void onAppResumed() {
    _sync.onAppResumed();
    unawaited(_gateway.refresh());
  }

  void onAppPaused() => _sync.onAppPaused();
}

/// Applies the engine's current state at once and then follows its changes.
///
/// Call it **before** `EngineSyncService.start()`: with the engine already
/// stopped not a single read must start.
///
/// [onEngineCameBack] is called at every restart: see [engineCameBack].
EngineLifecycleWiring wireEngineLifecycle({
  required EngineGateway gateway,
  required EngineSyncService sync,
  required SearchService search,
  void Function()? onEngineCameBack,
}) {
  final wiring = EngineLifecycleWiring._(
    gateway,
    sync,
    search,
    onEngineCameBack,
  );
  wiring._follow();
  gateway.lifecycle.addListener(wiring._follow);
  return wiring;
}
