import 'dart:convert';
import 'dart:io';

import 'package:amule_lan/src/pairing_crypto.dart';

/// A test certificate (`test/support/certs/`), self-signed like the phone's:
/// `phone` is the «right» one, `other` any other device.
class TestCertificate {
  TestCertificate(this.name);

  final String name;

  List<int> get _certificatePem =>
      File('test/support/certs/${name}_cert.pem').readAsBytesSync();

  List<int> get _keyPem =>
      File('test/support/certs/${name}_key.pem').readAsBytesSync();

  /// The leaf's DER, read from the PEM.
  List<int> get der {
    final pem = utf8.decode(_certificatePem);
    final body = pem
        .split('\n')
        .where((line) => line.isNotEmpty && !line.startsWith('-----'))
        .join();
    return base64.decode(body);
  }

  /// This certificate's pin.
  String get pin => certificateFingerprint(der);

  SecurityContext get context => SecurityContext()
    ..useCertificateChainBytes(_certificatePem)
    ..usePrivateKeyBytes(_keyPem);

  /// An HTTPS server with this certificate on [address], on a port the system
  /// picks.
  Future<HttpServer> bind([InternetAddress? address]) => HttpServer.bindSecure(
    address ?? InternetAddress.loopbackIPv4,
    0,
    context,
  );
}

final phoneCertificate = TestCertificate('phone');
final otherCertificate = TestCertificate('other');

/// Writes [status] with [code]'s error envelope.
Future<void> sendEnvelope(HttpResponse response, int status, String code) {
  response
    ..statusCode = status
    ..headers.contentType = ContentType.json
    ..write(
      jsonEncode({
        'error': {'code': code, 'message': 'test'},
      }),
    );
  return response.close();
}
