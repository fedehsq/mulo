import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../exceptions/lan_exception.dart';
import '../lan_protocol.dart';
import '../models/pairing_claim.dart';
import '../models/phone_file.dart';
import '../models/phone_info.dart';
import 'error_envelope.dart';
import 'phone_json.dart';
import 'pinned_http_client.dart';

/// How long to wait for a whole JSON response. Not for file bodies, which have
/// no idle limit (§9: phase 2 holds reads).
const Duration jsonResponseTimeout = Duration(seconds: 10);

/// The API of a paired phone at one address (protocol, §9), over its pinned
/// client. A new address, a new client: it is cheap.
class PhoneApiClient {
  PhoneApiClient({
    required this._http,
    required this.host,
    required this.port,
    required this._token,
  });

  final PinnedHttpClient _http;
  final String host;
  final int port;
  final String _token;

  /// `GET /api/v1/info`: also the proof that the phone is there.
  Future<PhoneInfo> info() async =>
      phoneInfoFromJson(await _json('GET', '/info'));

  /// `GET /api/v1/files`: complete, already without the entries it does not know.
  Future<List<PhoneFile>> files() async =>
      phoneFilesFromJson(await _json('GET', '/files'));

  /// `DELETE /api/v1/clients/self`: the phone forgets this client.
  Future<void> forget({Duration timeout = jsonResponseTimeout}) =>
      _json('DELETE', '/clients/self', timeout: timeout);

  /// Opens the content of [fileId] with [method] (`GET` or `HEAD`) and the
  /// `Range` lines as they arrived. Returns the response whatever its status:
  /// the proxy for mpv relays it as it is.
  Future<HttpClientResponse> openContent(
    String fileId, {
    required String method,
    List<String> ranges = const [],
  }) => _guard(() async {
    final request = await _open(method, '/files/$fileId/content');
    for (final range in ranges) {
      request.headers.add(HttpHeaders.rangeHeader, range);
    }
    return request.close();
  });

  Future<HttpClientRequest> _open(String method, String path) async {
    final request = await _http.open(method, _url(host, port, path));
    request.headers.set(HttpHeaders.authorizationHeader, bearerValue(_token));
    return request;
  }

  Future<Object?> _json(
    String method,
    String path, {
    Duration timeout = jsonResponseTimeout,
  }) => _guard(
    () => _readJson(() => _open(method, path), null),
  ).timeout(timeout, onTimeout: () => throw _timedOut(path));

  Future<T> _guard<T>(Future<T> Function() body) =>
      guardTransport(_http, host, port, body);
}

/// What a client in another isolate needs to talk to a phone: a
/// [PinnedHttpClient] holds sockets and cannot cross, so the stream proxy's
/// isolate builds its own from these. Not exported: the token stays inside the
/// package, and [toString] does not print it.
class PhoneEndpoint {
  const PhoneEndpoint({
    required this.pin,
    required this.host,
    required this.port,
    required this.token,
    required this.connectionTimeout,
  });

  final String pin;
  final String host;
  final int port;
  final String token;
  final Duration connectionTimeout;

  @override
  String toString() => 'PhoneEndpoint($host:$port)';
}

/// [api]'s [PhoneEndpoint].
PhoneEndpoint phoneEndpointOf(PhoneApiClient api) => PhoneEndpoint(
  pin: api._http.pin,
  host: api.host,
  port: api.port,
  token: api._token,
  connectionTimeout: api._http.connectionTimeout,
);

/// The `Authorization` header for [token] (§7): `Bearer`, a space, the token
/// in lowercase hex.
String bearerValue(String token) => 'Bearer $token';

/// `POST /api/v1/pairing/claim` to [host]:[port] (§6.5), with a client pinned
/// to the announced fingerprint. The only call without a token.
///
/// A network error before the TLS connection was open is a
/// [LanUnreachableException] with `beforeRequest`: the phone received nothing,
/// and the `claim` can be repeated. A timeout cannot: the request may have
/// left anyway.
Future<PairingClaim> claimPairing({
  required PinnedHttpClient http,
  required String host,
  required int port,
  required String proof,
  Duration timeout = jsonResponseTimeout,
}) async {
  var opened = false;
  Future<Object?> exchange() async {
    try {
      return await guardTransport(
        http,
        host,
        port,
        () => _readJson(() async {
          final request = await http.open(
            'POST',
            _url(host, port, '/pairing/claim'),
          );
          opened = true;
          return request;
        }, claimRequestJson(proof)),
      );
    } on LanUnreachableException catch (error) {
      if (opened) rethrow;
      throw LanUnreachableException(
        error.message,
        cause: error.cause,
        beforeRequest: true,
      );
    }
  }

  final json = await exchange().timeout(
    timeout,
    onTimeout: () => throw _timedOut('claim'),
  );
  return pairingClaimFromJson(json);
}

Uri _url(String host, int port, String path) => Uri(
  scheme: 'https',
  host: host,
  port: port,
  path: '${LanProtocol.apiPrefix}$path',
);

LanUnreachableException _timedOut(String path) =>
    LanUnreachableException('no response for $path');

// Sends the request and reads the whole body. A `204` is `null`; a status
// that is not `2xx` becomes the typed exception of its envelope.
Future<Object?> _readJson(
  Future<HttpClientRequest> Function() open,
  Map<String, Object?>? body,
) async {
  final request = await open();
  if (body != null) {
    final bytes = utf8.encode(jsonEncode(body));
    request.headers.contentType = ContentType.json;
    request.contentLength = bytes.length;
    request.add(bytes);
  }
  final response = await request.close();
  final bytes = await response.fold<List<int>>(
    [],
    (all, chunk) => all..addAll(chunk),
  );
  if (response.statusCode < 200 || response.statusCode > 299) {
    throw lanErrorFromResponse(response.statusCode, bytes);
  }
  if (bytes.isEmpty) return null;
  try {
    return jsonDecode(utf8.decode(bytes));
  } on FormatException catch (error) {
    throw LanBadResponseException('unreadable JSON', cause: error);
  }
}

/// Translates [body]'s transport errors into the protocol's exceptions: a
/// certificate refused by the pin is [LanWrongCertificateException], every
/// other network error [LanUnreachableException].
Future<T> guardTransport<T>(
  PinnedHttpClient http,
  String host,
  int port,
  Future<T> Function() body,
) async {
  try {
    return await body();
  } on LanException {
    rethrow;
  } on HandshakeException catch (error) {
    if (http.refusedCertificate(host, port)) {
      throw LanWrongCertificateException(
        '$host:$port does not present the pinned certificate',
        cause: error,
      );
    }
    throw LanUnreachableException('handshake failed', cause: error);
  } on IOException catch (error) {
    throw LanUnreachableException('$host:$port not reached', cause: error);
  }
}
