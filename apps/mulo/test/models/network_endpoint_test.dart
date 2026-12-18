import 'package:flutter_test/flutter_test.dart';
import 'package:mule/models/network_endpoint.dart';

void main() {
  test('an IPv4 with the port, even with the spaces of a copy and paste', () {
    final endpoint = NetworkEndpoint.tryParse(' 203.0.113.5:4661 ');

    expect(endpoint?.ip, '203.0.113.5');
    expect(endpoint?.port, 4661);
    expect(endpoint?.address, '203.0.113.5:4661');
  });

  test('leading zeros go away: `010` would be ambiguous', () {
    expect(NetworkEndpoint.tryParse('010.0.0.1:80')?.ip, '10.0.0.1');
  });

  for (final text in [
    '',
    '203.0.113.5',
    '203.0.113.5:',
    '203.0.113:4661',
    '256.0.0.1:4661',
    '203.0.113.5:0',
    '203.0.113.5:65536',
    'server.example.org:4661',
    'ed2k://|server|203.0.113.5|4661|/',
  ]) {
    test('«$text» is not an address', () {
      expect(NetworkEndpoint.tryParse(text), isNull);
    });
  }
}
