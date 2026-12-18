import 'dart:convert';
import 'dart:io';

import 'package:amule_lan/src/exceptions/lan_exception.dart';
import 'package:amule_lan/src/transport/error_envelope.dart';
import 'package:amule_lan/testing.dart';
import 'package:test/test.dart';

// The expected subtype for each §10 code.
final Map<String, TypeMatcher<LanErrorResponseException>> _expected = {
  'bad_request': isA<LanRequestFailedException>(),
  'unauthorized': isA<LanUnauthorizedException>(),
  'unsupported_version': isA<LanUnsupportedVersionException>(),
  'not_found': isA<LanRequestFailedException>(),
  'method_not_allowed': isA<LanRequestFailedException>(),
  'pairing_closed': isA<LanPairingRejectedException>(),
  'pairing_proof_invalid': isA<LanPairingRejectedException>(),
  'file_not_found': isA<LanFileNotFoundException>(),
  'file_unavailable': isA<LanFileUnavailableException>(),
  'range_not_satisfiable': isA<LanRangeNotSatisfiableException>(),
  'too_many_streams': isA<LanTooManyStreamsException>(),
  'internal_error': isA<LanRequestFailedException>(),
  'playback_stopped': isA<LanPlaybackStoppedException>(),
};

void main() {
  final files =
      Directory('$protocolFixturesDir/errors')
          .listSync()
          .whereType<File>()
          .where((file) => file.path.endsWith('.json'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

  test('there is a fixture for every code, and no extra one', () {
    expect(files, isNotEmpty);
    final codes = files
        .map((file) => file.uri.pathSegments.last.replaceAll('.json', ''))
        .toSet();
    expect(codes, _expected.keys.toSet());
  });

  for (final file in files) {
    final name = file.uri.pathSegments.last;
    test('errors/$name', () {
      final fixture = readProtocolFixtureObject('errors/$name');
      final status = fixture['status']! as int;
      final error = (fixture['body']! as Map)['error']! as Map;
      final exception = lanErrorFromResponse(
        status,
        utf8.encode(jsonEncode(fixture['body'])),
      );
      expect(exception, _expected[error['code']]);
      expect(exception.code, error['code']);
      expect(exception.status, status);
      expect(exception.message, isNotEmpty);
    });
  }

  test('an unknown code is decided by the status class', () {
    List<int> body(String code) => utf8.encode(
      jsonEncode({
        'error': {'code': code, 'message': 'x'},
      }),
    );
    expect(
      lanErrorFromResponse(401, body('future')),
      isA<LanUnauthorizedException>(),
    );
    expect(
      lanErrorFromResponse(503, body('future')),
      isA<LanRequestFailedException>(),
    );
    expect(
      lanErrorFromResponse(502, utf8.encode('<html>')),
      isA<LanRequestFailedException>(),
    );
  });
}
