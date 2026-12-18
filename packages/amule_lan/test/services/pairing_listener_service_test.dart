import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:amule_lan/src/models/lan_interface.dart';
import 'package:amule_lan/src/models/paired_phone.dart';
import 'package:amule_lan/src/models/pairing_listener_state.dart';
import 'package:amule_lan/src/pairing_crypto.dart';
import 'package:amule_lan/src/services/pairing_link.dart';
import 'package:amule_lan/src/services/pairing_listener_service.dart';
import 'package:amule_lan/src/transport/pinned_http_client.dart';
import 'package:test/test.dart';

import '../support/tls.dart';

const _token =
    '4444444444444444444444444444444444444444444444444444444444444444';
const _oldToken =
    '0000000000000000000000000000000000000000000000000000000000000000';

class _MemoryStore implements PairedPhoneStore {
  final phones = <String, PairedPhone>{};

  // What the store throws on save, if anything: a denied keychain, an
  // unreadable entry.
  Object? saveError;

  @override
  Future<PairedPhone?> byPin(String pin) async => phones[pin];

  @override
  Future<void> save(PairedPhone phone) async {
    if (saveError case final error?) throw error;
    phones[phone.pin] = phone;
  }
}

// A hand-driven clock: the test decides when the 120 s expire, and when the
// wait before repeating a `claim` ends.
class _ManualTimers {
  final callbacks = <void Function()>[];
  final durations = <Duration>[];
  final _created = StreamController<void>.broadcast();
  int _seen = 0;

  Timer call(Duration duration, void Function() callback) {
    callbacks.add(callback);
    durations.add(duration);
    _created.add(null);
    return Timer(const Duration(days: 1), () {});
  }

  /// The next wait before a new `claim`, even if already created: the 120 s
  /// timers are skipped.
  Future<Duration> nextRetry() async {
    while (true) {
      while (durations.length <= _seen) {
        await _created.stream.first;
      }
      final duration = durations[_seen++];
      if (duration != pairingListenerLifetime) return duration;
    }
  }
}

// The real pinned clients, counted: how many requests they open and whether
// the `claim` has already closed them, that is, whether it is over.
class _CountingClients extends PinnedHttpClientFactory {
  int opens = 0;
  int closes = 0;

  @override
  PinnedHttpClient create(String pin) =>
      _CountingClient(super.create(pin), this);
}

class _CountingClient implements PinnedHttpClient {
  _CountingClient(this._inner, this._counts);

  final PinnedHttpClient _inner;
  final _CountingClients _counts;

  @override
  String get pin => _inner.pin;

  @override
  Duration get connectionTimeout => _inner.connectionTimeout;

  @override
  Future<HttpClientRequest> open(String method, Uri url) {
    _counts.opens++;
    return _inner.open(method, url);
  }

  @override
  bool refusedCertificate(String host, int port) =>
      _inner.refusedCertificate(host, port);

  @override
  void close() {
    _counts.closes++;
    _inner.close();
  }
}

// The fake phone: answers the claim and the forget, and records what it
// receives. It listens on the listener's same private address. With
// [dropClaim] it reads the `claim` and closes the connection without
// answering: the request arrived, the response was lost.
class _FakePhone {
  _FakePhone(this.server, {required this.claimStatus, this.dropClaim = false}) {
    server.listen((request) async {
      final body = await utf8.decodeStream(request);
      requests.add((
        method: request.method,
        path: request.uri.path,
        authorization: request.headers.value(HttpHeaders.authorizationHeader),
        body: body,
      ));
      if (request.method == 'DELETE') {
        request.response.statusCode = HttpStatus.noContent;
        await request.response.close();
        return;
      }
      if (dropClaim) {
        final socket = await request.response.detachSocket(writeHeaders: false);
        socket.destroy();
        return;
      }
      if (claimStatus != 200) {
        await sendEnvelope(request.response, claimStatus, 'pairing_closed');
        return;
      }
      request.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'token': _token, 'clientId': '0' * 32}));
      await request.response.close();
    });
  }

  final HttpServer server;
  final int claimStatus;
  final bool dropClaim;
  final requests =
      <({String method, String path, String? authorization, String body})>[];
}

// A private RFC 1918 address this machine does not need to have. The listener
// picks it as in production, from `pairingHosts`, which keeps only private
// addresses; the socket layer, in the test only, moves it onto the loopback
// (the listener's bind and the test's plain-text connections), and
// `testPhoneHost` sends the `claim` there, which is TLS and does not go
// through it. So the full round runs on every machine, CI included, without
// loosening the listener's rule.
const _privateHost = '10.123.45.67';

final class _PrivateHostOnLoopback extends IOOverrides {
  Object? _map(Object? host) =>
      host == _privateHost ||
          (host is InternetAddress && host.address == _privateHost)
      ? InternetAddress.loopbackIPv4
      : host;

  @override
  Future<ServerSocket> serverSocketBind(
    dynamic address,
    int port, {
    int backlog = 0,
    bool v6Only = false,
    bool shared = false,
  }) => super.serverSocketBind(
    _map(address),
    port,
    backlog: backlog,
    v6Only: v6Only,
    shared: shared,
  );

  @override
  Future<Socket> socketConnect(
    dynamic host,
    int port, {
    dynamic sourceAddress,
    int sourcePort = 0,
    Duration? timeout,
  }) => super.socketConnect(
    _map(host),
    port,
    sourceAddress: sourceAddress,
    sourcePort: sourcePort,
    timeout: timeout,
  );

  @override
  Future<ConnectionTask<Socket>> socketStartConnect(
    dynamic host,
    int port, {
    dynamic sourceAddress,
    int sourcePort = 0,
  }) => super.socketStartConnect(
    _map(host),
    port,
    sourceAddress: sourceAddress,
    sourcePort: sourcePort,
  );
}

void testOnFakeLan(String description, Future<void> Function() body) => test(
  description,
  () => IOOverrides.runWithIOOverrides(body, _PrivateHostOnLoopback()),
);

void main() {
  late _MemoryStore store;
  late _ManualTimers timers;
  late PairingListenerService service;
  late DateTime clock;
  late _CountingClients clients;
  _FakePhone? phone;

  setUp(() {
    store = _MemoryStore();
    timers = _ManualTimers();
    clock = DateTime.fromMillisecondsSinceEpoch(1763251200000);
    clients = _CountingClients();
    service = PairingListenerService(
      scheme: 'example',
      deviceName: ' Desktop ',
      clients: clients,
      store: store,
      interfaces: () async => const [
        LanInterface(name: 'en0', index: 1, ipv4Addresses: [_privateHost]),
      ],
      timer: timers.call,
      now: () => clock,
      testPhoneHost: (host) =>
          host == _privateHost ? InternetAddress.loopbackIPv4.address : host,
    );
  });

  tearDown(() async {
    await service.close();
    await phone?.server.close(force: true);
    phone = null;
  });

  Future<_FakePhone> startPhone({
    int claimStatus = 200,
    bool dropClaim = false,
  }) async {
    final server = await phoneCertificate.bind();
    return phone = _FakePhone(
      server,
      claimStatus: claimStatus,
      dropClaim: dropClaim,
    );
  }

  // Sends the announce as the phone would, with the secret read from the QR.
  Future<int> announce({String? mac, required int phonePort}) async {
    final link = (service.state.value as PairingWaiting).link;
    final offer = parsePairingLink(link, 'example')!;
    final body = {
      'host': _privateHost,
      'port': phonePort,
      'fingerprint': phoneCertificate.pin,
      'name': 'Phone',
      'mac':
          mac ??
          announceMac(
            secret: hexBytes(offer.secret),
            host: _privateHost,
            port: phonePort,
            fingerprint: phoneCertificate.pin,
            name: 'Phone',
          ),
    };
    final client = HttpClient();
    try {
      final request = await client.post(
        offer.hosts.first,
        offer.port,
        '/api/v1/pairing/announce',
      );
      request.write(jsonEncode(body));
      final response = await request.close();
      await response.drain<void>();
      return response.statusCode;
    } finally {
      client.close(force: true);
    }
  }

  // The state pairing settles in: awaited by listening to the service, not by
  // time.
  Future<PairingListenerState> settled() {
    bool done() =>
        service.state.value is! PairingWaiting &&
        service.state.value is! PairingClaiming;
    if (done()) return Future.value(service.state.value);
    final completer = Completer<PairingListenerState>();
    void listener() {
      if (done() && !completer.isCompleted) {
        service.state.removeListener(listener);
        completer.complete(service.state.value);
      }
    }

    service.state.addListener(listener);
    return completer.future;
  }

  // A loopback port nobody listens on until the test binds the phone there:
  // the `claim` to it fails at once, as on macOS while the Local Network
  // prompt waits for an answer.
  Future<int> freePort() async {
    final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = socket.port;
    await socket.close();
    return port;
  }

  // Lets the wait before the next attempt pass: moves the clock by its
  // duration and fires it.
  Future<Duration> passRetryWait() async {
    final delay = await timers.nextRetry();
    clock = clock.add(delay);
    timers.callbacks.last();
    return delay;
  }

  group('claimRetryDelay', () {
    test('growing waits, at most 3 s', () {
      expect(
        claimRetryDelay(failures: 1, elapsed: Duration.zero),
        const Duration(seconds: 1),
      );
      expect(
        claimRetryDelay(failures: 2, elapsed: const Duration(seconds: 1)),
        const Duration(seconds: 2),
      );
      expect(
        claimRetryDelay(failures: 3, elapsed: const Duration(seconds: 3)),
        const Duration(seconds: 3),
      );
      expect(
        claimRetryDelay(failures: 9, elapsed: const Duration(seconds: 10)),
        const Duration(seconds: 3),
      );
    });

    test('stops before exceeding the budget', () {
      expect(
        claimRetryDelay(failures: 5, elapsed: const Duration(seconds: 17)),
        const Duration(seconds: 3),
      );
      expect(
        claimRetryDelay(failures: 5, elapsed: const Duration(seconds: 18)),
        isNull,
      );
      expect(
        claimRetryDelay(failures: 1, elapsed: const Duration(seconds: 20)),
        isNull,
      );
    });

    test('the last attempt leaves within 20 s of the first', () {
      var elapsed = Duration.zero;
      for (var failures = 1; ; failures++) {
        final delay = claimRetryDelay(failures: failures, elapsed: elapsed);
        if (delay == null) break;
        elapsed += delay;
      }
      expect(elapsed, lessThanOrEqualTo(claimRetryBudget));
      expect(
        elapsed,
        greaterThan(const Duration(seconds: 15)),
        reason: 'it does not give up too early',
      );
    });
  });

  test('no private address: no QR', () async {
    final empty = PairingListenerService(
      scheme: 'example',
      deviceName: 'Desktop',
      clients: const PinnedHttpClientFactory(),
      store: store,
      interfaces: () async => const [],
    );
    await empty.open();
    expect(
      empty.state.value,
      isA<PairingFailed>().having(
        (state) => state.failure,
        'failure',
        PairingFailure.noAddress,
      ),
    );
  });

  group('the full round', () {
    // Every test of the group runs with the fake private address's sockets
    // moved onto the loopback.
    void test(String description, Future<void> Function() body) =>
        testOnFakeLan(description, body);

    test('the link: address, port, secret, cleaned name', () async {
      await service.open();
      final link = (service.state.value as PairingWaiting).link;
      final offer = parsePairingLink(link, 'example')!;
      expect(offer.hosts, [_privateHost]);
      expect(offer.port, greaterThan(0));
      expect(offer.secret, matches(RegExp(r'^[0-9a-f]{32}$')));
      expect(offer.name, 'Desktop');
    });

    test('good announce, pinned claim, pairing saved', () async {
      final fake = await startPhone();
      await service.open();
      final link = (service.state.value as PairingWaiting).link;
      final secret = parsePairingLink(link, 'example')!.secret;

      expect(await announce(phonePort: fake.server.port), 204);
      final state = await settled();

      expect(state, isA<PairingSucceeded>());
      final saved = store.phones[phoneCertificate.pin]!;
      expect(saved.token, _token);
      expect(saved.name, 'Phone');
      expect(saved.lastHost, _privateHost);
      expect(saved.lastPort, fake.server.port);
      expect(saved.pairedAtMs, 1763251200000);
      final claim = fake.requests.single;
      expect(claim.path, '/api/v1/pairing/claim');
      expect(claim.authorization, isNull);
      expect(jsonDecode(claim.body), {
        'proof': claimProof(
          secret: hexBytes(secret),
          fingerprint: phoneCertificate.pin,
        ),
      });
    });

    test('after a good announce the listener is closed', () async {
      final fake = await startPhone();
      await service.open();
      final offer = parsePairingLink(
        (service.state.value as PairingWaiting).link,
        'example',
      )!;
      await announce(phonePort: fake.server.port);
      await settled();
      await expectLater(
        Socket.connect(offer.hosts.first, offer.port),
        throwsA(isA<SocketException>()),
      );
    });

    test('a wrong MAC: 403, and the listener stays open', () async {
      final fake = await startPhone();
      await service.open();
      expect(await announce(phonePort: fake.server.port, mac: '0' * 64), 403);
      expect(service.state.value, isA<PairingWaiting>());
      expect(fake.requests, isEmpty, reason: 'no claim');
      expect(await announce(phonePort: fake.server.port), 204);
      expect(await settled(), isA<PairingSucceeded>());
    });

    test('the same phone again: the old token is forgotten', () async {
      final fake = await startPhone();
      store.phones[phoneCertificate.pin] = PairedPhone(
        pin: phoneCertificate.pin,
        token: _oldToken,
        name: 'Phone',
        lastHost: _privateHost,
        lastPort: 1,
        pairedAtMs: 0,
      );
      await service.open();
      await announce(phonePort: fake.server.port);
      expect(await settled(), isA<PairingSucceeded>());
      expect(store.phones[phoneCertificate.pin]!.token, _token);
      final forget = fake.requests.last;
      expect(forget.method, 'DELETE');
      expect(forget.path, '/api/v1/clients/self');
      expect(forget.authorization, 'Bearer $_oldToken');
    });

    test('the claim refused: nothing saved', () async {
      final fake = await startPhone(claimStatus: 403);
      await service.open();
      await announce(phonePort: fake.server.port);
      expect(
        await settled(),
        isA<PairingFailed>().having(
          (state) => state.failure,
          'failure',
          PairingFailure.claimRejected,
        ),
      );
      expect(store.phones, isEmpty);
      expect(fake.requests, hasLength(1), reason: 'a refusal is not repeated');
      expect(timers.durations, [pairingListenerLifetime]);
    });

    test('a store that throws: pairing failed, not stuck', () async {
      final fake = await startPhone();
      store.saveError = const FormatException('unreadable entry');
      await service.open();
      await announce(phonePort: fake.server.port);
      expect(
        await settled(),
        isA<PairingFailed>().having(
          (state) => state.failure,
          'failure',
          PairingFailure.notSaved,
        ),
      );
      expect(store.phones, isEmpty);
      expect(fake.requests, hasLength(1), reason: 'the claim is not repeated');
      expect(timers.durations, [pairingListenerLifetime]);
    });

    test('another certificate at the announced address', () async {
      final server = await otherCertificate.bind();
      phone = _FakePhone(server, claimStatus: 200);
      await service.open();
      await announce(phonePort: server.port);
      expect(
        await settled(),
        isA<PairingFailed>().having(
          (state) => state.failure,
          'failure',
          PairingFailure.wrongCertificate,
        ),
      );
      expect(phone!.requests, isEmpty, reason: 'the proof is not sent');
      expect(timers.durations, [
        pairingListenerLifetime,
      ], reason: 'a different certificate is not retried');
    });

    test('120 s without an announce: expired, listener closed', () async {
      await service.open();
      final offer = parsePairingLink(
        (service.state.value as PairingWaiting).link,
        'example',
      )!;
      timers.callbacks.single();
      expect(service.state.value, isA<PairingExpired>());
      await expectLater(
        Socket.connect(offer.hosts.first, offer.port),
        throwsA(isA<SocketException>()),
      );
    });

    test('the phone unreachable at first: retries, and pairs', () async {
      final port = await freePort();
      await service.open();
      expect(await announce(phonePort: port), 204);

      // Two attempts fail: the Local Network prompt is waiting.
      expect(await passRetryWait(), const Duration(seconds: 1));
      expect(await timers.nextRetry(), const Duration(seconds: 2));
      expect(service.state.value, isA<PairingClaiming>());
      // The person allows Local Network access: now the phone answers, and
      // the third attempt goes through.
      phone = _FakePhone(
        await HttpServer.bindSecure(
          InternetAddress.loopbackIPv4,
          port,
          phoneCertificate.context,
        ),
        claimStatus: 200,
      );
      timers.callbacks.last();

      expect(await settled(), isA<PairingSucceeded>());
      expect(store.phones[phoneCertificate.pin]!.token, _token);
      expect(phone!.requests, hasLength(1));
    });

    test('the phone never reachable: gives up within 20 s', () async {
      final port = await freePort();
      await service.open();
      await announce(phonePort: port);
      final start = clock;
      final result = settled();
      var waits = 0;
      var done = false;
      unawaited(result.whenComplete(() => done = true));
      while (true) {
        final next = timers.nextRetry();
        await Future.any([next, result]);
        if (done) break;
        clock = clock.add(timers.durations.last);
        timers.callbacks.last();
        waits++;
      }
      expect(
        await result,
        isA<PairingFailed>().having(
          (state) => state.failure,
          'failure',
          PairingFailure.unreachable,
        ),
      );
      expect(waits, greaterThan(1));
      expect(clock.difference(start), lessThanOrEqualTo(claimRetryBudget));
    });

    test('the claim arrived and the response was lost: not repeated', () async {
      final fake = await startPhone(dropClaim: true);
      await service.open();
      await announce(phonePort: fake.server.port);
      expect(
        await settled(),
        isA<PairingFailed>().having(
          (state) => state.failure,
          'failure',
          PairingFailure.unreachable,
        ),
      );
      expect(fake.requests, hasLength(1), reason: 'a single request');
      expect(timers.durations, [pairingListenerLifetime]);
    });

    test('close while waiting to retry: stops at once', () async {
      final port = await freePort();
      await service.open();
      await announce(phonePort: port);
      await timers.nextRetry();
      final retries = timers.durations.length;
      final opens = clients.opens;
      expect(clients.closes, 0, reason: 'the claim is waiting');

      await service.close();
      await pumpEventQueue();
      expect(service.state.value, isA<PairingIdle>());
      expect(clients.closes, 1, reason: 'close ends the wait');
      expect(clients.opens, opens, reason: 'no claim after close');

      // Even a timer that fired anyway does not restart the `claim`.
      timers.callbacks.last();
      await pumpEventQueue();
      expect(clients.opens, opens);
      expect(timers.durations, hasLength(retries), reason: 'no further waits');
      expect(service.state.value, isA<PairingIdle>());
    });

    test('close: back to idle', () async {
      await service.open();
      await service.close();
      expect(service.state.value, isA<PairingIdle>());
    });
  });
}
