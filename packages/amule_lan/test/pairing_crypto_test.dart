import 'dart:convert';

import 'package:amule_lan/src/pairing_crypto.dart';
import 'package:amule_lan/testing.dart';
import 'package:test/test.dart';

void main() {
  final vectors = readProtocolFixtureObject('pairing/vectors.json');
  final secret = hexBytes(vectors['secretHex']! as String);

  test('the fingerprint is the SHA-256 of the DER (pairing/vectors.json)', () {
    expect(
      certificateFingerprint(hexBytes(vectors['certificateDerHex']! as String)),
      vectors['fingerprint'],
    );
  });

  for (final key in ['announce', 'announceNonAscii']) {
    test('the announce\'s MAC: $key', () {
      final announce = vectors[key]! as Map<String, Object?>;
      expect(
        announceMac(
          secret: secret,
          host: announce['host']! as String,
          port: announce['port']! as int,
          fingerprint: announce['fingerprint']! as String,
          name: announce['name']! as String,
        ),
        announce['mac'],
      );
    });
  }

  test('the MAC is over macInput, byte for byte', () {
    // The same HMAC over the contract's bytes: if the composed string changed
    // (one `\n` fewer, the port in hex), the comparison above would say so,
    // but this one says where.
    final announce = vectors['announce']! as Map<String, Object?>;
    final input = utf8.encode(announce['macInput']! as String);
    expect(
      utf8.encode(
        'amule-lan-announce-v1\n${announce['host']}\n${announce['port']}\n'
        '${announce['fingerprint']}\n${announce['name']}',
      ),
      input,
    );
  });

  test('the claim\'s proof', () {
    final claim = vectors['claim']! as Map<String, Object?>;
    expect(
      claimProof(
        secret: secret,
        fingerprint: vectors['fingerprint']! as String,
      ),
      claim['proof'],
    );
  });

  test(
    'the tokens\' hash (pairing/vectors.json, auth/header_vectors.json)',
    () {
      expect(tokenSha256(vectors['token']! as String), vectors['tokenSha256']);
      final hashes =
          (readProtocolFixtureObject('auth/header_vectors.json')['tokenHashes']!
                  as List)
              .cast<Map<String, Object?>>();
      expect(hashes, isNotEmpty);
      for (final entry in hashes) {
        expect(tokenSha256(entry['token']! as String), entry['tokenSha256']);
      }
    },
  );

  test('constantTimeEquals', () {
    expect(constantTimeEquals('abc', 'abc'), isTrue);
    expect(constantTimeEquals('abc', 'abd'), isFalse);
    expect(constantTimeEquals('abc', 'ab'), isFalse);
  });
}
