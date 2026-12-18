import 'dart:convert';
import 'dart:io';

import 'package:amule_lan/src/lan_protocol.dart';
import 'package:amule_lan/src/models/lan_service_address.dart';
import 'package:amule_lan/src/models/paired_phone.dart';
import 'package:amule_lan/src/models/phone_location.dart';
import 'package:amule_lan/src/services/phone_discovery_service.dart';
import 'package:amule_lan/src/transport/multicast_dns_browser.dart';
import 'package:amule_lan/src/transport/pinned_http_client.dart';
import 'package:amule_lan/testing.dart';
import 'package:test/test.dart';

import '../support/tls.dart';

class _FakeBrowser implements LanServiceBrowser {
  _FakeBrowser(this.addresses);

  final List<LanServiceAddress> addresses;
  final browsed = <String>[];

  @override
  Future<List<LanServiceAddress>> browse(String serviceType) async {
    browsed.add(serviceType);
    return addresses;
  }
}

final _loopback = InternetAddress.loopbackIPv4.address;

void main() {
  final servers = <HttpServer>[];

  tearDown(() async {
    for (final server in servers) {
      await server.close(force: true);
    }
    servers.clear();
  });

  // A server that answers `info` like the phone, or with [status].
  Future<LanServiceAddress> serve(
    TestCertificate certificate, {
    int status = 200,
  }) async {
    final server = await certificate.bind();
    servers.add(server);
    server.listen((request) async {
      if (status != 200) {
        await sendEnvelope(request.response, status, 'unauthorized');
        return;
      }
      request.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(readProtocolFixture('info_response.json')));
      await request.response.close();
    });
    return LanServiceAddress(_loopback, server.port);
  }

  Future<LanServiceAddress> closedPort() async {
    final server = await phoneCertificate.bind();
    final port = server.port;
    await server.close(force: true);
    return LanServiceAddress(_loopback, port);
  }

  PairedPhone phoneAt(LanServiceAddress address) => PairedPhone(
    pin: phoneCertificate.pin,
    token: '4' * 64,
    name: 'Phone',
    lastHost: address.host,
    lastPort: address.port,
    pairedAtMs: 0,
  );

  PhoneDiscoveryService service(_FakeBrowser browser) => PhoneDiscoveryService(
    clients: const PinnedHttpClientFactory(),
    browser: browser,
  );

  test('the last address answers: no browse', () async {
    final phone = await serve(phoneCertificate);
    final browser = _FakeBrowser([]);
    final location = await service(browser).locate(phoneAt(phone));
    expect(
      location,
      isA<PhoneFound>().having((l) => l.port, 'port', phone.port),
    );
    expect(browser.browsed, isEmpty);
  });

  test('address change: another device is skipped, the phone '
      'found', () async {
    final stale = await closedPort();
    final stranger = await serve(otherCertificate);
    final phone = await serve(phoneCertificate);
    final browser = _FakeBrowser([stranger, phone]);
    final location = await service(browser).locate(phoneAt(stale));
    expect(browser.browsed, [LanProtocol.serviceType]);
    expect(
      location,
      isA<PhoneFound>()
          .having((l) => l.port, 'port', phone.port)
          .having((l) => l.info.clientName, 'clientName', 'Desktop'),
    );
  });

  test('another certificate at the last address: browse', () async {
    final stranger = await serve(otherCertificate);
    final phone = await serve(phoneCertificate);
    final location = await service(
      _FakeBrowser([phone]),
    ).locate(phoneAt(stranger));
    expect(location, isA<PhoneFound>());
  });

  test('nobody with the pinned certificate: phone not found', () async {
    final stale = await closedPort();
    final stranger = await serve(otherCertificate);
    final location = await service(
      _FakeBrowser([stranger]),
    ).locate(phoneAt(stale));
    expect(location, isA<PhoneNotFound>());
  });

  test('the phone answers 401: revoked, not «not found»', () async {
    final phone = await serve(phoneCertificate, status: 401);
    final location = await service(_FakeBrowser([])).locate(phoneAt(phone));
    expect(location, isA<PhoneRevoked>());
  });

  test('discoveryCandidates: without duplicates and without the last one', () {
    const last = LanServiceAddress('10.0.0.2', 4714);
    expect(
      discoveryCandidates(last, const [
        LanServiceAddress('10.0.0.3', 4714),
        last,
        LanServiceAddress('10.0.0.3', 4714),
        LanServiceAddress('10.0.0.4', 4714),
      ]),
      const [
        LanServiceAddress('10.0.0.3', 4714),
        LanServiceAddress('10.0.0.4', 4714),
      ],
    );
  });
}
