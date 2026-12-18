import 'dart:async';
import 'dart:io';

import 'package:amule_lan/amule_lan.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mulo_shared/services/phone_pairing_session.dart';

import 'package:mulo_shared/testing.dart';

void main() {
  test('the computer name, without the domain', () {
    expect(pairingDeviceName('Home-Mac.local'), 'Home-Mac');
    expect(pairingDeviceName('DESKTOP-AB12'), 'DESKTOP-AB12');
    expect(pairingDeviceName(''), 'Computer');
  });

  test('counts the QR seconds, and stops when it no longer waits', () {
    fakeAsync((async) {
      final listener = FakePairingListener();
      var paired = 0;
      final session = PhonePairingSession(
        listener: listener,
        onPaired: () => paired += 1,
        now: () => DateTime(2026).add(async.elapsed),
      );

      unawaited(session.open());
      async.flushMicrotasks();
      expect(session.state.value.listener, isA<PairingWaiting>());
      expect(session.state.value.secondsLeft, 120);

      async.elapse(const Duration(seconds: 15));
      expect(session.state.value.secondsLeft, 105);

      listener.emit(const PairingClaiming('Galaxy'));
      expect(session.state.value.secondsLeft, 0);
      async.elapse(const Duration(seconds: 5));
      expect(async.periodicTimerCount, 0, reason: 'no clock outside the QR');

      listener.emit(PairingSucceeded(testPhone()));
      expect(paired, 1);
    });
  });

  test('a new code restarts from 120, and dispose closes the listener', () {
    fakeAsync((async) {
      final listener = FakePairingListener();
      final session = PhonePairingSession(
        listener: listener,
        onPaired: () {},
        now: () => DateTime(2026).add(async.elapsed),
      );
      unawaited(session.open());
      async.flushMicrotasks();
      async.elapse(const Duration(seconds: 120));
      listener.emit(const PairingExpired());
      expect(session.state.value.listener, isA<PairingExpired>());

      unawaited(session.open());
      async.flushMicrotasks();
      expect(session.state.value.secondsLeft, 120);

      unawaited(session.dispose());
      async.flushMicrotasks();
      expect(listener.closes, 1);
      expect(async.periodicTimerCount, 0);
    });
  });

  test('unreadable network interfaces: no QR, not an endless '
      'wait', () async {
    final listener = FakePairingListener()
      ..openError = const SocketException('interfaces');
    final session = PhonePairingSession(listener: listener, onPaired: () {});
    addTearDown(session.dispose);

    await session.open();

    expect(
      session.state.value.listener,
      isA<PairingFailed>().having(
        (failed) => failed.failure,
        'failure',
        PairingFailure.noAddress,
      ),
    );

    listener.openError = null;
    await session.open();
    expect(session.state.value.listener, isA<PairingWaiting>());
  });
}
