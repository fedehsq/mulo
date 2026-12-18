import 'package:flutter_test/flutter_test.dart';
import 'package:mule/models/http_url.dart';

void main() {
  for (final text in [
    'http://example.com/server.met',
    'https://example.com/nodes.dat',
  ]) {
    test('accepted: $text', () => expect(isHttpUrl(text), isTrue));
  }

  for (final text in [
    '',
    'example.com/server.met',
    'ftp://example.com/server.met',
    'file:///etc/passwd',
    'http://',
    'http:///server.met',
  ]) {
    test('refused, as amuleapi would: "$text"', () {
      expect(isHttpUrl(text), isFalse);
    });
  }
}
