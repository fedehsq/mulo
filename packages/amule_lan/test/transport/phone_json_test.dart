import 'dart:convert';

import 'package:amule_lan/src/models/phone_file.dart';
import 'package:amule_lan/src/pairing_crypto.dart';
import 'package:amule_lan/src/transport/phone_json.dart';
import 'package:amule_lan/testing.dart';
import 'package:test/test.dart';

void main() {
  test('info_response.json', () {
    final fixture = readProtocolFixtureObject('info_response.json');
    final info = phoneInfoFromJson(fixture);
    expect(info.protocolVersions, fixture['protocolVersions']);
    expect(info.clientId, fixture['clientId']);
    expect(info.clientName, fixture['clientName']);
    expect(info.maxStreamsPerClient, fixture['maxStreamsPerClient']);
  });

  test('files/list_response.json: keptIds are kept, in order', () {
    final files = phoneFilesFromJson(
      readProtocolFixture('files/list_response.json'),
    );
    final expectations = readProtocolFixtureObject(
      'files/list_expectations.json',
    );
    expect(expectations['keptIds'], isNotEmpty);
    expect(files.map((file) => file.id), expectations['keptIds']);
    // The kept entries are the ones the phone encodes: same fields.
    final encoded = (expectations['encodedFiles']! as List)
        .cast<Map<String, Object?>>();
    for (final (index, file) in files.indexed) {
      final entry = encoded[index];
      expect(file.name, entry['name']);
      expect(file.sizeBytes, entry['sizeBytes']);
      expect(file.mimeType, entry['mimeType']);
      expect(file.kind.name, entry['kind']);
      expect(file.completedAtMs, entry['completedAtMs']);
    }
    expect(files.first.kind, PhoneFileKind.video);
  });

  test('pairing/claim_request.json: the claim\'s body', () {
    final vectors = readProtocolFixtureObject('pairing/vectors.json');
    final proof = claimProof(
      secret: hexBytes(vectors['secretHex']! as String),
      fingerprint: vectors['fingerprint']! as String,
    );
    // Structural comparison (§12): encode and read back.
    expect(
      jsonDecode(jsonEncode(claimRequestJson(proof))),
      readProtocolFixture('pairing/claim_request.json'),
    );
  });

  test('pairing/claim_response.json', () {
    final fixture = readProtocolFixtureObject('pairing/claim_response.json');
    final claim = pairingClaimFromJson(fixture);
    expect(claim.token, fixture['token']);
    expect(claim.clientId, fixture['clientId']);
  });

  test('a token that is not 64 lowercase hex digits is rejected', () {
    final fixture = readProtocolFixtureObject('pairing/claim_response.json');
    expect(
      () => pairingClaimFromJson({
        ...fixture,
        'token': (fixture['token']! as String).toUpperCase().replaceAll(
          '4',
          'A',
        ),
      }),
      throwsA(anything),
    );
  });
}
