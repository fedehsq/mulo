import 'dart:convert';
import 'dart:io';

import 'package:amule_lan/src/pairing_crypto.dart';
import 'package:amule_lan/src/server/lan_server_protocol.dart';
import 'package:amule_lan/testing.dart';
import 'package:test/test.dart';

List<Map<String, Object?>> _cases(Map<String, Object?> fixture) =>
    (fixture['cases']! as List).cast<Map<String, Object?>>();

void main() {
  final pairing = readProtocolFixtureObject('pairing/vectors.json');
  final token = pairing['token']! as String;
  final fingerprint = pairing['fingerprint']! as String;
  final secret = hexBytes(pairing['secretHex']! as String);

  group('routing/order_vectors.json', () {
    final cases = _cases(
      readProtocolFixtureObject('routing/order_vectors.json'),
    );
    final client = LanClientRecord(
      id: '0123456789abcdef0123456789abcdef',
      name: 'Desktop',
      tokenSha256: tokenSha256(token),
      pairedAtMs: 1,
    );

    test('the fixture is not empty', () => expect(cases, isNotEmpty));

    for (final entry in cases) {
      final method = entry['method']! as String;
      final target = entry['target']! as String;
      test(
        '$method $target ${entry['auth']} ${entry['description'] ?? ''}',
        () {
          final authorization = switch (entry['auth']) {
            'valid' => ['Bearer $token'],
            'invalid' => ['Bearer ${'0' * 64}'],
            _ => <String>[],
          };
          final route = routeLanRequest(
            method: method,
            target: target,
            authorization: authorization,
            clients: [client],
          );
          // The file index is empty: every content id is unknown.
          final (int status, String? code, String? allow) = switch (route) {
            LanRouteFail(:final code, :final allow) => (
              lanErrorStatus(code),
              code,
              allow,
            ),
            LanRouteClaim() => switch (decideClaim(
              expectedProof: entry['pendingPairing'] == true
                  ? claimProof(secret: secret, fingerprint: fingerprint)
                  : null,
              body: entry['body'] as String?,
            )) {
              null => (200, null, null),
              final code => (lanErrorStatus(code), code, null),
            },
            LanRouteInfo() || LanRouteListFiles() => (200, null, null),
            LanRouteDeleteSelf() => (204, null, null),
            LanRouteContent() => (404, 'file_not_found', null),
          };
          expect(status, entry['status']);
          expect(code, entry['code']);
          expect(allow, entry['allow']);
        },
      );
    }
  });

  group('auth/header_vectors.json', () {
    final fixture = readProtocolFixtureObject('auth/header_vectors.json');
    final cases = _cases(fixture);
    test('the fixture is not empty', () => expect(cases, isNotEmpty));
    for (final entry in cases) {
      test(entry['description'], () {
        final headers = (entry['headers']! as List).cast<String>();
        expect(bearerTokenOf(headers) != null, entry['valid']);
      });
    }
    test('token hashes', () {
      final hashes = (fixture['tokenHashes']! as List)
          .cast<Map<String, Object?>>();
      expect(hashes, isNotEmpty);
      for (final hash in hashes) {
        expect(tokenSha256(hash['token']! as String), hash['tokenSha256']);
      }
    });
  });

  group('content/range_vectors.json', () {
    final fixture = readProtocolFixtureObject('content/range_vectors.json');
    final size = fixture['sizeBytes']! as int;
    final cases = _cases(fixture);
    test('the fixture is not empty', () => expect(cases, isNotEmpty));
    for (final entry in cases) {
      test('${entry['range']}', () {
        final header = entry['range'] as String?;
        final range = decideLanRange(header == null ? [] : [header], size);
        if (range == null) {
          expect(entry['status'], 416);
          return;
        }
        expect(range.partial ? 206 : 200, entry['status']);
        expect(range.end - range.start + 1, entry['contentLength']);
        expect(
          range.partial ? 'bytes ${range.start}-${range.end}/$size' : null,
          entry['contentRange'],
        );
      });
    }
    test('two Range lines are a 416', () {
      expect(decideLanRange(['bytes=0-1', 'bytes=0-1'], size), isNull);
    });
  });

  group('files', () {
    test('id_vectors.json', () {
      final cases = _cases(readProtocolFixtureObject('files/id_vectors.json'));
      expect(cases, isNotEmpty);
      for (final entry in cases) {
        // The signature is name:length:lastModified, and a name may hold ':'.
        final signature = entry['signature']! as String;
        final parts = signature.split(':');
        final modified = int.parse(parts.removeLast());
        final size = int.parse(parts.removeLast());
        expect(lanFileId(parts.join(':'), size, modified), entry['id']);
      }
    });

    test('media_vectors.json', () {
      final cases = _cases(
        readProtocolFixtureObject('files/media_vectors.json'),
      );
      expect(cases, isNotEmpty);
      for (final entry in cases) {
        final name = entry['name']! as String;
        expect(fileExtensionOf(name), entry['extension'], reason: name);
        final media = lanMediaOf(name);
        expect(media != null, entry['listed'], reason: name);
        if (media == null) continue;
        expect(media.kind, entry['kind']);
        expect(media.mimeType, entry['mimeType']);
        expect(exportDisplayName(name), entry['displayName']);
      }
    });

    test('list_expectations.json: what the phone encodes', () {
      final fixture = readProtocolFixtureObject('files/list_expectations.json');
      final files = [
        for (final file
            in (fixture['phoneFiles']! as List).cast<Map<String, Object?>>())
          IncomingFile(
            name: file['name']! as String,
            sizeBytes: file['sizeBytes']! as int,
            lastModifiedMs: file['lastModified']! as int,
          ),
      ];
      expect(files, isNotEmpty);
      expect(
        (jsonDecode(lanFilesJson(lanFileEntries(files))) as Map)['files'],
        fixture['encodedFiles'],
      );
    });
  });

  test('info_response.json', () {
    final fixture = readProtocolFixtureObject('info_response.json');
    final client = LanClientRecord(
      id: fixture['clientId']! as String,
      name: fixture['clientName']! as String,
      tokenSha256: '',
      pairedAtMs: 0,
    );
    expect(jsonDecode(lanInfoJson(client)), fixture);
  });

  test('claim_response.json', () {
    final fixture = readProtocolFixtureObject('pairing/claim_response.json');
    expect(
      jsonDecode(
        lanClaimResponseJson(
          token: fixture['token']! as String,
          clientId: fixture['clientId']! as String,
        ),
      ),
      fixture,
    );
  });

  test('claim_request.json is the right proof', () {
    final fixture = readProtocolFixtureObject('pairing/claim_request.json');
    expect(
      decideClaim(
        expectedProof: claimProof(secret: secret, fingerprint: fingerprint),
        body: jsonEncode(fixture),
      ),
      isNull,
    );
  });

  test('the announce encodes the vectors and their mac', () {
    final announce = pairing['announce']! as Map<String, Object?>;
    final body = announceJson(
      host: announce['host']! as String,
      port: announce['port']! as int,
      fingerprint: announce['fingerprint']! as String,
      name: announce['name']! as String,
      mac: announceMac(
        secret: secret,
        host: announce['host']! as String,
        port: announce['port']! as int,
        fingerprint: announce['fingerprint']! as String,
        name: announce['name']! as String,
      ),
    );
    expect((jsonDecode(body) as Map)['mac'], announce['mac']);
  });

  test('errors/: one envelope per code, with its status', () {
    final files = Directory(
      '$protocolFixturesDir/errors',
    ).listSync().whereType<File>().toList();
    expect(files, isNotEmpty);
    for (final file in files) {
      final fixture =
          jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
      final code =
          ((fixture['body']! as Map)['error']! as Map)['code']! as String;
      expect(lanErrorStatus(code), fixture['status'], reason: code);
      final encoded =
          (jsonDecode(lanErrorJson(code)) as Map)['error']
              as Map<String, Object?>;
      expect(encoded['code'], code);
      expect(
        encoded['message'],
        isA<String>().having((m) => m, 'm', isNotEmpty),
      );
    }
  });

  test('request head: line and header parsing', () {
    expect(parseRequestLine('GET /api/v1/files HTTP/1.1')?.method, 'GET');
    expect(parseRequestLine('GET /a HTTP/2'), isNull);
    expect(parseRequestLine('GET  /a HTTP/1.1'), isNull);
    expect(parseHeaderLine('Range: bytes=0-1'), ('Range', ' bytes=0-1'));
    expect(parseHeaderLine(': x'), isNull);
    expect(parseHeaderLine('Bad Name: x'), isNull);
  });

  test('body length: Content-Length only, at most 4 KiB', () {
    LanRequestHead head(List<(String, String)> headers) => LanRequestHead(
      method: 'POST',
      target: '/',
      version: 'HTTP/1.1',
      headers: headers,
    );
    expect(lanBodyLengthOf(head(const [])), isA<LanBodyNone>());
    expect(
      (lanBodyLengthOf(head(const [('Content-Length', ' 12 ')]))
              as LanBodyExactly)
          .bytes,
      12,
    );
    expect(
      lanBodyLengthOf(head(const [('Content-Length', '4097')])),
      isA<LanBodyInvalid>(),
    );
    expect(
      lanBodyLengthOf(head(const [('Transfer-Encoding', 'chunked')])),
      isA<LanBodyInvalid>(),
    );
  });
}
