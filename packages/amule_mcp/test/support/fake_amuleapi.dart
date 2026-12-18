import 'dart:convert';
import 'dart:io';

import 'package:amule_api/testing.dart';

/// A fake `amuleapi` on a port chosen by the system: the login with the
/// password, the token on the other requests, and the answers as the real
/// server sends them (`amule_api`'s fixtures).
class FakeAmuleApi {
  FakeAmuleApi._(this._server, this.password, this.tempFreeBytes) {
    _server.listen(_handle);
  }

  static Future<FakeAmuleApi> start({
    required String password,
    int? tempFreeBytes,
  }) async => FakeAmuleApi._(
    await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    password,
    tempFreeBytes,
  );

  final HttpServer _server;
  final String password;

  /// The free space the status declares; null: the fixtures'.
  final int? tempFreeBytes;

  /// The requests received, `METHOD path`.
  final List<String> requests = [];

  String get origin => 'http://${_server.address.address}:${_server.port}';

  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    final path = request.uri.path;
    requests.add('${request.method} $path');
    final body = await utf8.decoder.bind(request).join();
    final (status, payload) = _answer(request, path, body);
    request.response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(payload));
    await request.response.close();
  }

  (int, Object?) _answer(HttpRequest request, String path, String body) {
    if (path == '/api/v1/health') return (200, healthPayload());
    if (path == '/api/v1/auth/login') {
      final sent = (jsonDecode(body) as Map)['password'];
      return sent == password
          ? (200, {'token': 'tok', 'role': 'admin'})
          : (401, _error('unauthorized'));
    }
    if (request.headers.value('authorization') != 'Bearer tok') {
      return (401, _error('unauthorized'));
    }
    return switch ('${request.method} $path') {
      'GET /api/v1/status' => (200, _status()),
      'POST /api/v1/search' => (200, {'search_id': 7}),
      'GET /api/v1/search/7/results' => (
        200,
        searchResultsPayload([searchResultPayload()]),
      ),
      'GET /api/v1/downloads' => (200, downloadsPayload([downloadPayload()])),
      'GET /api/v1/shared' => (200, sharedPayload(const [])),
      _ => (404, _error('not_found')),
    };
  }

  Map<String, dynamic> _status() {
    final free = tempFreeBytes;
    final status = statusPayload();
    if (free != null) {
      status['disk'] = {'temp_free_bytes': free, 'incoming_free_bytes': null};
    }
    return status;
  }

  Map<String, Object?> _error(String code) => {
    'error': {'code': code, 'message': code},
  };
}
