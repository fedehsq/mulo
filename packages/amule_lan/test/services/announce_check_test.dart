import 'dart:convert';

import 'package:amule_lan/src/pairing_crypto.dart';
import 'package:amule_lan/src/services/announce_check.dart';
import 'package:amule_lan/testing.dart';
import 'package:test/test.dart';

void main() {
  final fixture = readProtocolFixtureObject('pairing/announce_vectors.json');
  final secret = hexBytes(fixture['secretHex']! as String);
  final cases = (fixture['cases']! as List).cast<Map<String, Object?>>();

  test('the fixture is not empty', () => expect(cases, isNotEmpty));

  group('decideAnnounce (pairing/announce_vectors.json)', () {
    for (final entry in cases) {
      test(entry['description'], () {
        final body = entry['body'] as String?;
        final verdict = decideAnnounce(
          method: entry['method']! as String,
          path: entry['target']! as String,
          body: body == null ? const [] : utf8.encode(body),
          secret: secret,
        );
        switch (verdict) {
          case AnnounceAccepted():
            expect(entry['status'], 204);
          case AnnounceRejected(:final status, :final code):
            expect(status, entry['status']);
            expect(code, entry['code']);
        }
      });
    }
  });

  test('an accepted announce carries its fields', () {
    final valid = cases.first;
    final verdict = decideAnnounce(
      method: 'POST',
      path: announcePath,
      body: utf8.encode(valid['body']! as String),
      secret: secret,
    );
    final announce = (verdict as AnnounceAccepted).announce;
    expect(announce.host, '192.168.1.30');
    expect(announce.port, 4714);
    expect(announce.name, 'Phone');
  });
}
