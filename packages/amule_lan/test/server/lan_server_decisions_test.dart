import 'package:amule_lan/src/models/lan_serve.dart';
import 'package:amule_lan/src/server/lan_server_decisions.dart';
import 'package:amule_lan/src/server/lan_server_protocol.dart';
import 'package:amule_lan/testing.dart';
import 'package:test/test.dart';

void main() {
  group('network/ios_id_vectors.json', () {
    final cases =
        (readProtocolFixtureObject('network/ios_id_vectors.json')['cases']!
                as List)
            .cast<Map<String, Object?>>();
    test('the fixture is not empty', () => expect(cases, isNotEmpty));
    for (final entry in cases) {
      test(entry['description'], () {
        final facts = entry['facts']! as Map<String, Object?>;
        final network = iosWifiNetworkOf(
          LanFrontFacts(
            held: true,
            wifiUp: true,
            address: facts['address'] as String?,
            prefixLength: facts['prefixLength'] as int?,
            gateway: facts['gateway'] as String?,
            dnsServers: (facts['dnsServers']! as List).cast<String>(),
          ),
        );
        final expected = entry['expected'] as Map<String, Object?>?;
        if (expected == null) {
          expect(network, isNull);
          return;
        }
        expect(network!.wifiPrefix, expected['wifiPrefix']);
        expect(network.canonical, expected['canonical']);
        expect(network.networkId, expected['networkId']);
      });
    }
  });

  group('upload/policy_vectors.json', () {
    final fixture = readProtocolFixtureObject('upload/policy_vectors.json');
    final cap = fixture['capKibps']! as int;
    final cases = (fixture['cases']! as List).cast<Map<String, Object?>>();
    LanBandwidthLimits? limits(Object? json) => switch (json) {
      {'down': final int down, 'up': final int up} => LanBandwidthLimits(
        down: down,
        up: up,
      ),
      _ => null,
    };
    UploadRecord? parseRecord(Object? json) => switch (json) {
      {'previousUp': final int previousUp, 'applied': final Object applied} =>
        UploadRecord(previousUp: previousUp, applied: limits(applied)!),
      _ => null,
    };
    test('the fixture is not empty', () => expect(cases, isNotEmpty));
    for (final entry in cases) {
      test(entry['description'], () {
        final action = decideUpload(
          trigger: UploadTrigger.values.byName(entry['trigger']! as String),
          activeStreams: entry['activeStreams']! as int,
          engineActive: entry['engineActive']! as bool,
          prefs: limits(entry['prefs']),
          record: parseRecord(entry['record']),
          capKibps: cap,
        );
        final expected = entry['expected']! as Map<String, Object?>;
        switch (action) {
          case UploadNone():
            expect(expected['type'], 'none');
          case UploadLower(:final record, :final patchUp):
            expect(expected['type'], 'lower');
            expect(patchUp, expected['patchUp']);
            expect(record, parseRecord(expected['record']));
          case UploadRestore(:final patchUp):
            expect(expected['type'], 'restore');
            expect(patchUp, expected['patchUp']);
          case UploadForget():
            expect(expected['type'], 'forget');
        }
      });
    }
  });

  group('decideLanListener', () {
    final network = iosWifiNetworkOf(
      const LanFrontFacts(
        held: true,
        wifiUp: true,
        address: '192.168.1.37',
        prefixLength: 24,
      ),
    );
    LanListenerFacts facts({
      bool wanted = true,
      bool held = true,
      bool wifiUp = true,
      bool withNetwork = true,
      bool known = true,
      bool pending = false,
      bool bindFailed = false,
    }) => LanListenerFacts(
      sharingWanted: wanted,
      held: held,
      wifiUp: wifiUp,
      network: withNetwork ? network : null,
      known: known,
      pairingPending: pending,
      bindFailed: bindFailed,
    );

    test('listens on a known network, advertised', () {
      expect(
        decideLanListener(facts()),
        const LanListen('192.168.1.37', advertise: true),
      );
    });
    test('an unknown network only for a pending pairing, not advertised', () {
      expect(
        decideLanListener(facts(known: false)),
        const LanOff(LanServePauseReason.unknownNetwork),
      );
      expect(
        decideLanListener(facts(known: false, pending: true)),
        const LanListen('192.168.1.37', advertise: false),
      );
    });
    test('off, in order: choice, held, Wi-Fi, IPv4, port', () {
      expect(
        decideLanListener(facts(wanted: false, held: false)),
        const LanOff(LanServePauseReason.off),
      );
      expect(
        decideLanListener(facts(held: false, wifiUp: false)),
        const LanOff(LanServePauseReason.serviceStopped),
      );
      expect(
        decideLanListener(facts(wifiUp: false)),
        const LanOff(LanServePauseReason.noWifi),
      );
      expect(
        decideLanListener(facts(withNetwork: false)),
        const LanOff(LanServePauseReason.noIpv4),
      );
      expect(
        decideLanListener(facts(bindFailed: true)),
        const LanOff(LanServePauseReason.bindFailed),
      );
    });
    test('a decision to listen without an open server is bindFailed', () {
      expect(
        lanReasonOf(
          listening: false,
          decision: const LanListen('192.168.1.37', advertise: true),
        ),
        LanServePauseReason.bindFailed,
      );
      expect(
        lanReasonOf(
          listening: true,
          decision: const LanListen('192.168.1.37', advertise: true),
        ),
        isNull,
      );
    });
  });

  test('pairing preconditions', () {
    final network = iosWifiNetworkOf(
      const LanFrontFacts(
        held: true,
        wifiUp: true,
        address: '192.168.1.37',
        prefixLength: 24,
      ),
    );
    expect(
      pairingPreconditionFailure(
        sharingWanted: true,
        held: true,
        wifiUp: true,
        network: network,
        host: '192.168.1.20',
      ),
      isNull,
    );
    expect(
      pairingPreconditionFailure(
        sharingWanted: true,
        held: true,
        wifiUp: true,
        network: network,
        host: '10.0.0.2',
      ),
      LanServePairingOutcome.notSameNetwork,
    );
    expect(
      pairingPreconditionFailure(
        sharingWanted: false,
        held: true,
        wifiUp: true,
        network: network,
        host: '192.168.1.20',
      ),
      LanServePairingOutcome.sharingOff,
    );
    expect(
      pairingExpiryAfterAnnounce(expiresAtMs: 120000, announcedAtMs: 10000),
      40000,
    );
    expect(
      pairingExpiryAfterAnnounce(expiresAtMs: 120000, announcedAtMs: 100000),
      120000,
    );
  });

  test('stream admission: two per client closing the oldest, four in all', () {
    expect(admitStream(ofClient: 0, total: 0), StreamAdmission.admit);
    expect(admitStream(ofClient: 1, total: 3), StreamAdmission.admit);
    expect(
      admitStream(ofClient: 2, total: 4),
      StreamAdmission.admitClosingOldest,
    );
    expect(admitStream(ofClient: 0, total: 4), StreamAdmission.tooMany);
    expect(admitUnauthenticated(total: 3, fromSameAddress: 1), isTrue);
    expect(admitUnauthenticated(total: 3, fromSameAddress: 2), isFalse);
    expect(admitUnauthenticated(total: 4, fromSameAddress: 0), isFalse);
    expect(admitAuthenticated(7), isTrue);
    expect(admitAuthenticated(8), isFalse);
  });

  test('a stalled write is 60 s without a byte accepted', () {
    expect(writeStalled(writingSinceMs: null, nowMs: 100000), isFalse);
    expect(writeStalled(writingSinceMs: 0, nowMs: 59999), isFalse);
    expect(writeStalled(writingSinceMs: 0, nowMs: 60000), isTrue);
  });

  test('the keep-alive holds for 60 s after the last stream', () {
    expect(
      lanStreamingHeld(activeStreams: 1, lastStreamEndedMs: null, nowMs: 0),
      isTrue,
    );
    expect(
      lanStreamingHeld(activeStreams: 0, lastStreamEndedMs: null, nowMs: 0),
      isFalse,
    );
    expect(
      lanStreamingHeld(activeStreams: 0, lastStreamEndedMs: 0, nowMs: 59999),
      isTrue,
    );
    expect(
      lanStreamingHeld(activeStreams: 0, lastStreamEndedMs: 0, nowMs: 60000),
      isFalse,
    );
  });

  group('playbacks', () {
    const a = (clientId: 'a', fileId: 'f1');
    const a2 = (clientId: 'a', fileId: 'f2');
    test('a tail of 10 s after the last stream', () {
      final ended = lanPlaybacksOf(
        previous: [a],
        streams: const [],
        lingering: const {},
        blocked: const {},
        nowMs: 1000,
      );
      expect(ended.shown, [a]);
      expect(ended.nextExpiryMs, 11000);
      final expired = lanPlaybacksOf(
        previous: const [],
        streams: const [],
        lingering: ended.lingering,
        blocked: const {},
        nowMs: 11000,
      );
      expect(expired.shown, isEmpty);
    });
    test('a client on another file has no tail', () {
      final moved = lanPlaybacksOf(
        previous: [a],
        streams: [a2],
        lingering: const {},
        blocked: const {},
        nowMs: 0,
      );
      expect(moved.shown, [a2]);
    });
    test('a stopped client is not shown, tail included', () {
      final stopped = lanPlaybacksOf(
        previous: [a],
        streams: [a],
        lingering: const {},
        blocked: const {'a'},
        nowMs: 0,
      );
      expect(stopped.shown, isEmpty);
      expect(lanBlockedAfter({'a'}, 'a', LanBlockEvent.filesListed), isEmpty);
    });
  });

  test('stored files round-trip; an unreadable one is empty', () {
    const client = LanClientRecord(
      id: 'c',
      name: 'Desktop',
      tokenSha256:
          'f435f2420b50c70ec80865cf8e20b169874165fb8576b48633caf2a8176d2e4a',
      pairedAtMs: 5,
    );
    final clients = parseLanClients(serializeLanClients([client]));
    expect(clients.single.tokenSha256, client.tokenSha256);
    expect(parseLanClients('nope'), isEmpty);
    final networks = withKnownNetwork(
      withKnownNetwork(const [], 'n', 1),
      'n',
      2,
    );
    expect(networks.single.addedAtMs, 1);
    expect(parseKnownNetworks(serializeKnownNetworks(networks)).single.id, 'n');
    const record = UploadRecord(
      previousUp: 256,
      applied: LanBandwidthLimits(down: 2048, up: 100),
    );
    expect(parseUploadRecord(serializeUploadRecord(record)), record);
    expect(parseUploadRecord('{'), isNull);
  });
}
