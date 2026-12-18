import 'dart:io';

import '../pairing_crypto.dart';

/// True if [der] is the certificate pinned by [pin] (protocol, §3): the
/// SHA-256 of the DER, compared in constant time. Not tied to the host.
bool certificateMatchesPin(List<int> der, String pin) =>
    constantTimeEquals(certificateFingerprint(der), pin);

/// The HTTPS client for a paired phone, pinned to its certificate.
///
/// One per phone. It remembers the addresses where the certificate was
/// refused, because that is how a `HandshakeException` is told apart from a
/// network error (§3): «this address is not my phone», and the search goes
/// on.
class PinnedHttpClient {
  PinnedHttpClient._(this.pin, this.connectionTimeout, this._client);

  /// The fingerprint of the phone's certificate, 64 hex digits.
  final String pin;

  /// The factory's [PinnedHttpClientFactory.connectionTimeout]: the stream
  /// proxy builds its own client in its isolate, with the same.
  final Duration connectionTimeout;
  final HttpClient _client;

  // `host:port` where the last handshake saw another certificate.
  final Set<String> _refused = {};

  /// Opens a request. The token, if the request carries one, leaves only after
  /// the handshake accepted the pin: the headers are written on the already
  /// verified TLS socket.
  Future<HttpClientRequest> open(String method, Uri url) =>
      _client.openUrl(method, url);

  /// True if the last handshake with [host]:[port] refused the certificate.
  bool refusedCertificate(String host, int port) =>
      _refused.contains('$host:$port');

  /// Closes the client and its connections.
  void close() => _client.close(force: true);

  bool _check(X509Certificate certificate, String host, int port) {
    final matches = certificateMatchesPin(certificate.der, pin);
    if (matches) {
      _refused.remove('$host:$port');
    } else {
      _refused.add('$host:$port');
    }
    return matches;
  }
}

/// Builds the [PinnedHttpClient]s: the one place that creates an `HttpClient`
/// for the phone. The app builds it in `bootstrap()` and passes it to the
/// services.
class PinnedHttpClientFactory {
  const PinnedHttpClientFactory({
    this.connectionTimeout = const Duration(seconds: 5),
  });

  /// How long to wait for the TCP connection to an address: the search tries
  /// more than one, and one that does not answer must not hold it for long.
  final Duration connectionTimeout;

  /// A client pinned to [pin].
  ///
  /// - `withTrustedRoots: false`: no root is trusted, validation always fails
  ///   and `badCertificateCallback` is always called — the pin is the only
  ///   judge.
  /// - `findProxy` direct: a system proxy would at least see whom we talk to,
  ///   and a proxy that terminates TLS would not pass the pin anyway.
  /// - `autoUncompress` off: the proxy for mpv relays the bytes as they are.
  PinnedHttpClient create(String pin) {
    final client = HttpClient(
      context: SecurityContext(withTrustedRoots: false),
    );
    final pinned = PinnedHttpClient._(pin, connectionTimeout, client);
    client
      ..badCertificateCallback = pinned._check
      ..findProxy = ((_) => 'DIRECT')
      ..autoUncompress = false
      ..connectionTimeout = connectionTimeout;
    return pinned;
  }
}
