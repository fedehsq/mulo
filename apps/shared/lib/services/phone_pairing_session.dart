import 'dart:async';

import 'package:amule_lan/amule_lan.dart';
import 'package:flutter/foundation.dart';

/// Builds a pairing session for the QR screen. `bootstrap.dart` provides it,
/// as it holds the pinned client and the keychain.
typedef PhonePairingSessionFactory = PhonePairingSession Function();

/// The name this computer introduces itself to the phone with, from the host
/// name: without the domain (`Home-Mac.local` becomes `Home-Mac`), and
/// `Computer` if nothing is left. The phone shows it in its list.
String pairingDeviceName(String hostName) {
  final name = sanitizeDeviceName(hostName.split('.').first);
  return name.isEmpty ? 'Computer' : name;
}

/// The QR screen's state: the listener's, and the seconds the QR has left
/// while it waits.
@immutable
class PhonePairingState {
  const PhonePairingState({required this.listener, this.secondsLeft = 0});

  final PairingListenerState listener;

  /// Counted only while the listener waits ([PairingWaiting]); zero otherwise.
  final int secondsLeft;

  @override
  bool operator ==(Object other) =>
      other is PhonePairingState &&
      identical(other.listener, listener) &&
      other.secondsLeft == secondsLeft;

  @override
  int get hashCode => Object.hash(identityHashCode(listener), secondsLeft);
}

/// A pairing as the computer sees it: the QR's listener and the countdown the
/// screen shows (protocol, §6.1).
///
/// The clock lives here and not in the screen: a timer does not belong in the
/// UI (CLAUDE.md, *External Event Sources*). The one that closes the QR after
/// 120 s is the listener's; this one only counts, by the second.
class PhonePairingSession {
  PhonePairingSession({
    required this._listener,
    required this._onPaired,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now {
    _listener.state.addListener(_onListener);
  }

  final PairingListenerService _listener;
  final VoidCallback _onPaired;
  final DateTime Function() _now;

  late final ValueNotifier<PhonePairingState> _state = ValueNotifier(
    PhonePairingState(listener: _listener.state.value),
  );
  Timer? _ticker;
  DateTime? _deadline;
  bool _disposed = false;

  ValueListenable<PhonePairingState> get state => _state;

  /// Opens the listener and shows a new QR. Also after an expiry or a
  /// failure: «Mostra un nuovo codice».
  ///
  /// Does not throw: whoever opens the screen does not wait for the result.
  /// Network interfaces that cannot be read (`NetworkInterface.list`
  /// throwing) are, for the viewer, a computer with no address to put in the
  /// QR.
  Future<void> open() async {
    try {
      await _listener.open();
    } on Object {
      if (_disposed) return;
      _state.value = const PhonePairingState(
        listener: PairingFailed(PairingFailure.noAddress),
      );
    }
  }

  void _onListener() {
    if (_disposed) return;
    final listener = _listener.state.value;
    if (listener is PairingWaiting) {
      // A new QR, a new countdown: the listener closes after exactly this
      // time.
      _deadline = _now().add(pairingListenerLifetime);
      _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    } else {
      _ticker?.cancel();
      _ticker = null;
      _deadline = null;
    }
    if (listener is PairingSucceeded) _onPaired();
    _tick();
  }

  void _tick() {
    final deadline = _deadline;
    final left = deadline == null
        ? 0
        : (deadline.difference(_now()).inMilliseconds / 1000).ceil();
    _state.value = PhonePairingState(
      listener: _listener.state.value,
      secondsLeft: left < 0 ? 0 : left,
    );
  }

  /// The QR screen is gone: the listener closes, and a pairing halfway through
  /// is dropped.
  Future<void> dispose() async {
    _disposed = true;
    _ticker?.cancel();
    _ticker = null;
    _listener.state.removeListener(_onListener);
    await _listener.close();
  }
}
