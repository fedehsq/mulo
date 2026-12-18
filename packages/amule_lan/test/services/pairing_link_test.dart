import 'package:amule_lan/src/services/pairing_link.dart';
import 'package:amule_lan/testing.dart';
import 'package:test/test.dart';

void main() {
  final links = readProtocolFixtureObject('pairing/links.json');
  final scheme = links['scheme']! as String;
  final parseCases = (links['parse']! as List).cast<Map<String, Object?>>();
  final buildCases = (links['build']! as List).cast<Map<String, Object?>>();
  final names =
      (readProtocolFixtureObject('pairing/name_vectors.json')['cases']! as List)
          .cast<Map<String, Object?>>();

  test('the fixtures are not empty', () {
    expect(parseCases, isNotEmpty);
    expect(buildCases, isNotEmpty);
    expect(names, isNotEmpty);
  });

  group('parsePairingLink (pairing/links.json)', () {
    for (final entry in parseCases) {
      test(entry['description'], () {
        final offer = parsePairingLink(entry['link']! as String, scheme);
        if (entry['valid'] != true) {
          expect(offer, isNull, reason: 'the link must be rejected');
          return;
        }
        final parsed = entry['parsed']! as Map<String, Object?>;
        expect(offer, isNotNull);
        expect(offer!.version, parsed['version']);
        expect(offer.hosts, parsed['hosts']);
        expect(offer.port, parsed['port']);
        expect(offer.secret, parsed['secret']);
        expect(offer.name, parsed['name']);
      });
    }

    test('parsePairingQuery reads the raw query like the link', () {
      for (final entry in parseCases.where((e) => e['valid'] == true)) {
        final link = entry['link']! as String;
        final query = link.substring(link.indexOf('?') + 1);
        expect(
          parsePairingQuery(query)?.secret,
          (entry['parsed']! as Map)['secret'],
          reason: link,
        );
      }
    });

    test('the scheme is the given one, not any scheme', () {
      final link = parseCases.first['link']! as String;
      expect(parsePairingLink(link, 'other'), isNull);
    });
  });

  group('buildPairingLink (pairing/links.json)', () {
    for (final entry in buildCases) {
      test(entry['link'], () {
        final built = buildPairingLink(
          scheme: scheme,
          hosts: (entry['hosts']! as List).cast<String>(),
          port: entry['port']! as int,
          secret: entry['secret']! as String,
          name: entry['name']! as String,
        );
        expect(built, entry['link'], reason: 'byte for byte');
        expect(
          parsePairingLink(built, scheme)?.name,
          entry['name'],
          reason: 'what is written reads back unchanged',
        );
      });
    }
  });

  group('sanitizeDeviceName (pairing/name_vectors.json)', () {
    for (final (index, entry) in names.indexed) {
      test('case $index: ${entry['raw']}', () {
        expect(sanitizeDeviceName(entry['raw']! as String), entry['sanitized']);
      });
    }
  });

  test('the worked example\'s link (pairing/vectors.json) parses', () {
    final vectors = readProtocolFixtureObject('pairing/vectors.json');
    final offer = parsePairingLink(
      vectors['link']! as String,
      vectors['scheme']! as String,
    );
    expect(offer?.secret, vectors['secretHex']);
  });
}
