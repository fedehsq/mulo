import 'dart:convert';
import 'dart:io';

import 'package:amule_lan/src/exceptions/lan_exception.dart';
import 'package:amule_lan/src/transport/phone_api_client.dart';
import 'package:amule_lan/src/transport/pinned_http_client.dart';
import 'package:amule_lan/testing.dart';
import 'package:test/test.dart';

import '../support/tls.dart';

const _token =
    '4444444444444444444444444444444444444444444444444444444444444444';

// A fake phone: a real HTTPS server on the loopback that records the
// requests and answers with [respond].
class _FakePhone {
  _FakePhone(this.server, this.respond) {
    server.listen((request) async {
      final body = await utf8.decodeStream(request);
      requests.add((
        method: request.method,
        path: request.uri.path,
        authorization: request.headers[HttpHeaders.authorizationHeader],
        body: body,
      ));
      await respond(request);
    });
  }

  static Future<_FakePhone> start(
    TestCertificate certificate,
    Future<void> Function(HttpRequest request) respond,
  ) async => _FakePhone(await certificate.bind(), respond);

  final HttpServer server;
  final Future<void> Function(HttpRequest request) respond;
  final requests =
      <
        ({String method, String path, List<String>? authorization, String body})
      >[];

  int get port => server.port;
}

Future<void> _json(HttpRequest request, Object? json) {
  request.response
    ..headers.contentType = ContentType.json
    ..write(jsonEncode(json));
  return request.response.close();
}

void main() {
  late PinnedHttpClient http;
  final servers = <HttpServer>[];

  setUp(() {
    http = const PinnedHttpClientFactory().create(phoneCertificate.pin);
  });

  tearDown(() async {
    http.close();
    for (final server in servers) {
      await server.close(force: true);
    }
    servers.clear();
  });

  Future<_FakePhone> phone(
    TestCertificate certificate,
    Future<void> Function(HttpRequest request) respond,
  ) async {
    final fake = await _FakePhone.start(certificate, respond);
    servers.add(fake.server);
    return fake;
  }

  PhoneApiClient api(int port) => PhoneApiClient(
    http: http,
    host: InternetAddress.loopbackIPv4.address,
    port: port,
    token: _token,
  );

  test(
    'with the pinned certificate the request goes through, with the token',
    () async {
      final fake = await phone(
        phoneCertificate,
        (request) => _json(request, readProtocolFixture('info_response.json')),
      );
      final info = await api(fake.port).info();
      expect(info.clientName, 'Desktop');
      expect(fake.requests.single.method, 'GET');
      expect(fake.requests.single.path, '/api/v1/info');
      expect(fake.requests.single.authorization, ['Bearer $_token']);
    },
  );

  test('the header is one of the valid ones (auth/header_vectors.json)', () {
    final cases =
        (readProtocolFixtureObject('auth/header_vectors.json')['cases']!
                as List)
            .cast<Map<String, Object?>>();
    final valid = {
      for (final entry in cases)
        if (entry['valid'] == true)
          ...(entry['headers']! as List).cast<String>(),
    };
    // Only the one-line cases: «two headers» is invalid for the count, not
    // for the value.
    final invalid = {
      for (final entry in cases)
        if (entry['valid'] != true && (entry['headers']! as List).length == 1)
          (entry['headers']! as List).single as String,
    };
    expect(cases, isNotEmpty);
    expect(valid, contains(bearerValue(_token)));
    expect(invalid, isNot(contains(bearerValue(_token))));
  });

  test('another certificate: no request, no token', () async {
    final fake = await phone(
      otherCertificate,
      (request) => _json(request, readProtocolFixture('info_response.json')),
    );
    await expectLater(
      api(fake.port).info(),
      throwsA(isA<LanWrongCertificateException>()),
    );
    expect(fake.requests, isEmpty, reason: 'the token must not be sent');
  });

  test(
    'the pin is not tied to the host: only the certificate counts',
    () async {
      // The test certificates do not name 127.0.0.1: a client that checked the
      // name would refuse them even with the right pin.
      final fake = await phone(
        phoneCertificate,
        (request) => _json(request, readProtocolFixture('info_response.json')),
      );
      final viaLocalhost = PhoneApiClient(
        http: http,
        host: 'localhost',
        port: fake.port,
        token: _token,
      );
      expect((await viaLocalhost.info()).clientId, isNotEmpty);
    },
  );

  test('a 401 is the revocation', () async {
    final fake = await phone(
      phoneCertificate,
      (request) => sendEnvelope(request.response, 401, 'unauthorized'),
    );
    await expectLater(
      api(fake.port).files(),
      throwsA(isA<LanUnauthorizedException>()),
    );
  });

  test('nobody listening: not reached', () async {
    final closed = await phoneCertificate.bind();
    final port = closed.port;
    await closed.close(force: true);
    await expectLater(
      api(port).info(),
      throwsA(isA<LanUnreachableException>()),
    );
  });

  test('files and forget', () async {
    final fake = await phone(phoneCertificate, (request) async {
      if (request.method == 'DELETE') {
        request.response.statusCode = HttpStatus.noContent;
        await request.response.close();
        return;
      }
      await _json(request, readProtocolFixture('files/list_response.json'));
    });
    expect(await api(fake.port).files(), hasLength(2));
    await api(fake.port).forget();
    expect(fake.requests.last.method, 'DELETE');
    expect(fake.requests.last.path, '/api/v1/clients/self');
  });

  test('claimPairing: POST without a token, the proof in the body', () async {
    final fake = await phone(
      phoneCertificate,
      (request) =>
          _json(request, readProtocolFixture('pairing/claim_response.json')),
    );
    final claim = await claimPairing(
      http: http,
      host: InternetAddress.loopbackIPv4.address,
      port: fake.port,
      proof: 'f' * 64,
    );
    expect(claim.token, _token);
    final request = fake.requests.single;
    expect(request.method, 'POST');
    expect(request.path, '/api/v1/pairing/claim');
    expect(request.authorization, isNull);
    expect(jsonDecode(request.body), {'proof': 'f' * 64});
  });

  test('claimPairing refused: pairing_closed', () async {
    final fake = await phone(
      phoneCertificate,
      (request) => sendEnvelope(request.response, 403, 'pairing_closed'),
    );
    await expectLater(
      claimPairing(
        http: http,
        host: InternetAddress.loopbackIPv4.address,
        port: fake.port,
        proof: 'f' * 64,
      ),
      throwsA(
        isA<LanPairingRejectedException>().having(
          (error) => error.code,
          'code',
          'pairing_closed',
        ),
      ),
    );
  });

  group('claimPairing: can be repeated only if it never left', () {
    test('nobody listening: beforeRequest', () async {
      final closed = await phoneCertificate.bind();
      final port = closed.port;
      await closed.close(force: true);
      await expectLater(
        claimPairing(
          http: http,
          host: InternetAddress.loopbackIPv4.address,
          port: port,
          proof: 'f' * 64,
        ),
        throwsA(
          isA<LanUnreachableException>().having(
            (error) => error.beforeRequest,
            'beforeRequest',
            isTrue,
          ),
        ),
      );
    });

    test('timeout: not beforeRequest', () async {
      final fake = await phone(phoneCertificate, (request) async {
        // Never answers: the timeout fires after the request arrived.
      });
      await expectLater(
        claimPairing(
          http: http,
          host: InternetAddress.loopbackIPv4.address,
          port: fake.port,
          proof: 'f' * 64,
          timeout: const Duration(milliseconds: 200),
        ),
        throwsA(
          isA<LanUnreachableException>().having(
            (error) => error.beforeRequest,
            'beforeRequest',
            isFalse,
          ),
        ),
      );
      expect(fake.requests, hasLength(1), reason: 'the request arrived');
    });

    test('connection closed after the request: not beforeRequest', () async {
      final fake = await phone(phoneCertificate, (request) async {
        final socket = await request.response.detachSocket(writeHeaders: false);
        socket.destroy();
      });
      await expectLater(
        claimPairing(
          http: http,
          host: InternetAddress.loopbackIPv4.address,
          port: fake.port,
          proof: 'f' * 64,
        ),
        throwsA(
          isA<LanUnreachableException>().having(
            (error) => error.beforeRequest,
            'beforeRequest',
            isFalse,
          ),
        ),
      );
      expect(fake.requests, hasLength(1));
    });
  });
}
