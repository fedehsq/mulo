import 'package:amule_lan/src/models/lan_interface.dart';
import 'package:amule_lan/src/services/lan_interfaces.dart';
import 'package:amule_lan/testing.dart';
import 'package:test/test.dart';

void main() {
  final fixture = readProtocolFixtureObject('pairing/interface_vectors.json');
  final cases = (fixture['cases']! as List).cast<Map<String, Object?>>();

  test('the name fragments are the contract\'s', () {
    expect(virtualInterfaceMarkers, fixture['substrings']);
  });

  group('isVirtualInterface (pairing/interface_vectors.json)', () {
    test('the fixture is not empty', () => expect(cases, isNotEmpty));
    for (final entry in cases) {
      test(entry['name'], () {
        expect(isVirtualInterface(entry['name']! as String), entry['excluded']);
      });
    }
  });

  group('pairingHosts', () {
    test(
      'keeps the private IPv4 addresses, in index order, without the virtual ones',
      () {
        final hosts = pairingHosts(const [
          LanInterface(name: 'en1', index: 7, ipv4Addresses: ['10.0.0.5']),
          LanInterface(
            name: 'docker0',
            index: 1,
            ipv4Addresses: ['172.17.0.1'],
          ),
          LanInterface(
            name: 'en0',
            index: 4,
            ipv4Addresses: ['192.168.1.20', '8.8.8.8', '169.254.3.4'],
          ),
          LanInterface(name: 'lo0', index: 0, ipv4Addresses: ['127.0.0.1']),
        ]);
        expect(hosts, ['192.168.1.20', '10.0.0.5']);
      },
    );

    test('at most six, without duplicates', () {
      final hosts = pairingHosts([
        for (var i = 1; i <= 8; i++)
          LanInterface(
            name: 'en$i',
            index: i,
            ipv4Addresses: ['10.0.0.$i', '10.0.0.1'],
          ),
      ]);
      expect(hosts, [for (var i = 1; i <= 6; i++) '10.0.0.$i']);
    });
  });
}
