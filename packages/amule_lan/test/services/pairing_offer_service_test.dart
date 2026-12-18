import 'package:amule_lan/src/models/pairing_offer.dart';
import 'package:amule_lan/src/models/pairing_offer_state.dart';
import 'package:amule_lan/src/services/pairing_offer_service.dart';
import 'package:fake_async/fake_async.dart';
import 'package:test/test.dart';

PairingOffer _offer(String secret) => PairingOffer(
  version: 1,
  hosts: const ['192.168.1.20'],
  port: 53123,
  secret: secret,
  name: 'Desktop',
);

final _first = _offer('5' * 32);
final _second = _offer('6' * 32);

void main() {
  late int cancels;
  late PairingOfferService service;

  setUp(() {
    cancels = 0;
  });

  PairingOfferService build() =>
      service = PairingOfferService(cancelPairing: () async => cancels++);

  test('a valid offer is active', () {
    fakeAsync((async) {
      build().receive(_first);
      expect(service.state.value.status, PairingOfferStatus.active);
      expect(service.state.value.offer, same(_first));
    });
  });

  test('expires after 120 s and cancels the pairing in progress', () {
    fakeAsync((async) {
      build().receive(_first);
      async.elapse(pairingOfferLifetime - const Duration(seconds: 1));
      expect(service.state.value.status, PairingOfferStatus.active);
      async.elapse(const Duration(seconds: 1));
      expect(service.state.value.status, PairingOfferStatus.expired);
      expect(cancels, 1);
    });
  });

  test('the same secret neither restarts the clock nor cancels', () {
    fakeAsync((async) {
      build().receive(_first);
      async.elapse(const Duration(seconds: 100));
      service.receive(_offer('5' * 32));
      async.elapse(const Duration(seconds: 20));
      expect(service.state.value.status, PairingOfferStatus.expired);
      expect(service.state.value.offer, same(_first));
      expect(cancels, 1, reason: 'only the expiry, not the second shot');
    });
  });

  test('a different secret replaces, cancels and restarts from 120 s', () {
    fakeAsync((async) {
      build().receive(_first);
      async.elapse(const Duration(seconds: 100));
      service.receive(_second);
      expect(cancels, 1);
      expect(service.state.value.offer, same(_second));
      async.elapse(const Duration(seconds: 100));
      expect(service.state.value.status, PairingOfferStatus.active);
    });
  });

  test('a rejected link, with no active offer, shows it as invalid', () {
    fakeAsync((async) {
      build().receive(null);
      expect(service.state.value.status, PairingOfferStatus.invalid);
      expect(cancels, 0);
      service.receive(_first);
      async.elapse(pairingOfferLifetime);
      service.receive(null);
      expect(
        service.state.value.status,
        PairingOfferStatus.invalid,
        reason: 'after the expiry there is nothing left to protect',
      );
    });
  });

  test('a rejected link touches neither the active offer nor the '
      'pairing in progress', () {
    fakeAsync((async) {
      build().receive(_first);
      async.elapse(const Duration(seconds: 100));
      service.receive(null);
      expect(service.state.value.status, PairingOfferStatus.active);
      expect(service.state.value.offer, same(_first));
      expect(cancels, 0, reason: 'a page does not cancel the pairing');
      async.elapse(const Duration(seconds: 20));
      expect(
        service.state.value.status,
        PairingOfferStatus.expired,
        reason: 'the clock is the first offer\'s',
      );
    });
  });

  test('dismiss drops the offer and cancels', () {
    fakeAsync((async) {
      build().receive(_first);
      service.dismiss();
      expect(service.state.value.status, PairingOfferStatus.none);
      expect(cancels, 1);
      async.elapse(pairingOfferLifetime);
      expect(cancels, 1, reason: 'the clock is stopped');
    });
  });

  test('listeners are notified', () {
    fakeAsync((async) {
      var calls = 0;
      build().state.addListener(() => calls++);
      service.receive(_first);
      expect(calls, 1);
    });
  });
}
