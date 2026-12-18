import 'dart:async';

import 'package:dio/dio.dart';
import 'package:amule_api/src/exceptions/amule_exception.dart';
import 'package:amule_api/src/repositories/transport_errors.dart';
import 'package:amule_api/testing.dart';
import 'package:test/test.dart';

/// amuleapi's error envelope (docs/vendor/amule.md).
FakeResponse _envelope(int statusCode, String code) => FakeResponse(
  statusCode: statusCode,
  body: {
    'error': {'code': code, 'message': 'no'},
  },
);

/// The error as a real Dio throws it over the fake transport: the shape of the
/// `DioException` (response, decoded body, type) is part of what the translator
/// reads.
Future<AmuleException> _translated(FakeResponse response) async {
  final dio = dioWith(FakeTransport((_) => response));
  try {
    await dio.get<Object?>('/api/v1/status');
  } on Object catch (error, stackTrace) {
    return translateException(error, stackTrace);
  }
  fail('the request should have failed');
}

void main() {
  group('translateException', () {
    final cases = <String, (FakeResponse, Matcher)>{
      '401': (_envelope(401, 'unauthorized'), isA<UnauthorizedException>()),
      '403': (_envelope(403, 'forbidden'), isA<UnauthorizedException>()),
      '404': (_envelope(404, 'not_found'), isA<NotFoundException>()),
      '503': (
        _envelope(503, 'ec_unavailable'),
        isA<DaemonUnavailableException>(),
      ),
      '400 amuled_rejected': (
        _envelope(400, 'amuled_rejected'),
        isA<EngineRejectedException>().having(
          (e) => e.code,
          'code',
          'amuled_rejected',
        ),
      ),
      // The code decides, not the status: amuleapi sends the refusal with a
      // `502` too, and read from the status it became a generic error.
      '502 amuled_rejected': (
        _envelope(502, 'amuled_rejected'),
        isA<EngineRejectedException>().having(
          (e) => e.code,
          'code',
          'amuled_rejected',
        ),
      ),
      // Not even the statuses that otherwise have a translation of their own
      // lose the refusal: "whatever status it comes with".
      for (final status in [404, 409, 503])
        '$status amuled_rejected': (
          _envelope(status, 'amuled_rejected'),
          isA<EngineRejectedException>().having(
            (e) => e.code,
            'code',
            'amuled_rejected',
          ),
        ),
      // Any other `400` is our own mistake: calling it "rejected by the engine"
      // would hide it.
      '400 bad_request': (
        _envelope(400, 'bad_request'),
        isA<UnexpectedException>(),
      ),
      '409 selection_changed': (
        _envelope(409, 'selection_changed'),
        isA<ConflictException>().having(
          (e) => e.code,
          'code',
          'selection_changed',
        ),
      ),
      '409 download_completed': (
        _envelope(409, 'download_completed'),
        isA<ConflictException>().having(
          (e) => e.code,
          'code',
          'download_completed',
        ),
      ),
      '409 download_hashing': (
        _envelope(409, 'download_hashing'),
        isA<ConflictException>().having(
          (e) => e.code,
          'code',
          'download_hashing',
        ),
      ),
      // A `409` without an envelope is still a conflict, with a stable code.
      '409 without envelope': (
        const FakeResponse(statusCode: 409, body: {}),
        isA<ConflictException>().having((e) => e.code, 'code', 'conflict'),
      ),
      'connectionError': (
        FakeResponse.failure(DioExceptionType.connectionError),
        isA<NetworkException>(),
      ),
      'receiveTimeout': (
        FakeResponse.failure(DioExceptionType.receiveTimeout),
        isA<NetworkException>(),
      ),
    };

    cases.forEach((name, testCase) {
      final (response, matcher) = testCase;
      test(name, () async {
        expect(await _translated(response), matcher);
      });
    });

    test('the engine refusal keeps the DioException as its cause', () async {
      final error = await _translated(_envelope(400, 'amuled_rejected'));

      expect(error.cause, isA<DioException>());
    });

    test('a timeout set by hand on the stream is a network error', () {
      expect(
        translateException(TimeoutException('stalled'), StackTrace.current),
        isA<NetworkException>(),
      );
    });
  });
}
