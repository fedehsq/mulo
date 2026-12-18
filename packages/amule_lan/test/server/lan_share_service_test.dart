import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:amule_lan/src/models/lan_serve.dart';
import 'package:amule_lan/src/observable_value.dart';
import 'package:amule_lan/src/pairing_crypto.dart';
import 'package:amule_lan/src/server/lan_relay_server.dart';
import 'package:amule_lan/src/server/lan_serve_ports.dart';
import 'package:amule_lan/src/server/lan_server_decisions.dart';
import 'package:amule_lan/src/server/lan_server_protocol.dart';
import 'package:amule_lan/src/server/lan_share_service.dart';
import 'package:test/test.dart';

const _fingerprint =
    'ae216c2ef5247a3782c135efa279a3e4cdc61094270f5d2be58c6204b7a612c9';

// On the loopback, so the pairing's client listener runs in the test: the
// precondition only asks that its address be in the Wi-Fi's prefix.
const _home = LanFrontFacts(
  held: true,
  wifiUp: true,
  address: '127.0.0.5',
  prefixLength: 8,
  gateway: '127.0.0.1',
  dnsServers: ['127.0.0.1'],
);

typedef _Open = ({
  String address,
  int relayPort,
  String relaySecret,
  bool advertise,
});

class _FakeFront implements LanServeFront {
  _FakeFront(this.identity);

  LanFrontIdentity? identity;
  final MutableObservableValue<LanFrontFacts> factsValue =
      MutableObservableValue(_home);
  final opens = <_Open>[];
  var closes = 0;
  var openResult = LanFrontOpenResult.listening;
  final streaming = <bool>[];
  var prepared = 0;

  @override
  Future<LanFrontIdentity?> prepare() async {
    prepared++;
    return identity;
  }

  @override
  ObservableValue<LanFrontFacts> get facts => factsValue;

  @override
  Future<LanFrontOpenResult> open({
    required String address,
    required int port,
    required int relayPort,
    required String relaySecret,
    required bool advertise,
  }) async {
    opens.add((
      address: address,
      relayPort: relayPort,
      relaySecret: relaySecret,
      advertise: advertise,
    ));
    return openResult;
  }

  @override
  Future<void> close() async => closes++;

  @override
  void setStreaming(bool streaming) => this.streaming.add(streaming);
}

class _FakeBandwidth implements LanServeBandwidth {
  LanBandwidthLimits? limits = const LanBandwidthLimits(down: 2048, up: 256);
  final uploads = <int>[];

  @override
  Future<LanBandwidthLimits?> read() async => limits;

  @override
  Future<bool> setUpload(int kibps) async {
    uploads.add(kibps);
    final current = limits;
    if (current != null) {
      limits = LanBandwidthLimits(down: current.down, up: kibps);
    }
    return true;
  }
}

/// Timers the test fires by hand: no real wait.
class _ManualTimer implements Timer {
  _ManualTimer(this.delay, this.callback);
  final Duration delay;
  final void Function() callback;
  bool _active = true;

  @override
  bool get isActive => _active;

  @override
  void cancel() => _active = false;

  @override
  int get tick => 0;

  void fire() {
    if (!_active) return;
    _active = false;
    callback();
  }
}

void main() {
  late Directory folder;
  late LanFrontIdentity identity;
  late _FakeFront front;
  late _FakeBandwidth bandwidth;
  late MutableObservableValue<bool> engineActive;
  late List<_ManualTimer> timers;
  late List<LanShareService> services;

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('lan_share_test');
    Directory('${folder.path}/data').createSync();
    Directory('${folder.path}/incoming').createSync();
    identity = LanFrontIdentity(
      fingerprint: _fingerprint,
      dataDir: '${folder.path}/data',
      incomingDir: '${folder.path}/incoming',
      deviceName: ' \u0007 ',
    );
    front = _FakeFront(identity);
    bandwidth = _FakeBandwidth();
    engineActive = MutableObservableValue(false);
    timers = [];
    services = [];
  });

  tearDown(() async {
    for (final service in services) {
      await service.setEnabled(false);
    }
    await folder.delete(recursive: true);
  });

  LanShareService build() {
    final service = LanShareService(
      front: front,
      bandwidth: bandwidth,
      engineActive: engineActive,
      port: 4714,
      streamUploadCapKibps: 100,
      timer: (delay, callback) {
        final timer = _ManualTimer(delay, callback);
        timers.add(timer);
        return timer;
      },
    );
    services.add(service);
    return service;
  }

  // Real sockets move on their own time: the state is looked at again until
  // it holds, a bounded number of times.
  Future<void> until(bool Function() condition) async {
    for (var i = 0; i < 500 && !condition(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
    expect(condition(), isTrue);
  }

  String networkId() => iosWifiNetworkOf(_home)!.networkId;

  void writeData(String name, String text) =>
      File('${identity.dataDir}/$name').writeAsStringSync(text);

  void pairOne(String token) {
    writeData(
      'clients.json',
      serializeLanClients([
        LanClientRecord(
          id: '0123456789abcdef0123456789abcdef',
          name: 'Desktop',
          tokenSha256: tokenSha256(token),
          pairedAtMs: 1,
        ),
      ]),
    );
    writeData(
      'networks.json',
      serializeKnownNetworks([KnownNetwork(id: networkId(), addedAtMs: 1)]),
    );
    writeData('identity.json', jsonEncode({'fingerprint': _fingerprint}));
  }

  test('off until the person turns it on; the choice is kept', () async {
    final service = build();
    await service.start();
    expect(service.state.value.enabled, isFalse);
    expect(service.state.value.reason, LanServePauseReason.off);
    expect(front.opens, isEmpty);

    await service.setEnabled(true);
    // No pairing on this network yet: paused, nothing opened.
    expect(service.state.value.reason, LanServePauseReason.unknownNetwork);
    expect(front.opens, isEmpty);

    final again = build();
    await again.start();
    expect(again.state.value.enabled, isTrue);
  });

  test('a known network listens and advertises; hidden, it closes', () async {
    pairOne('1' * 64);
    writeData('sharing.json', jsonEncode({'enabled': true}));
    final service = build();
    await service.start();
    expect(service.state.value.listening, isTrue);
    expect(front.opens.single.advertise, isTrue);
    expect(front.opens.single.address, '127.0.0.5');
    expect(service.clients.value.single.name, 'Desktop');

    front.factsValue.value = const LanFrontFacts(
      held: false,
      wifiUp: true,
      address: '127.0.0.5',
      prefixLength: 8,
      gateway: '127.0.0.1',
      dnsServers: ['127.0.0.1'],
    );
    await until(() => !service.state.value.listening);
    expect(service.state.value.reason, LanServePauseReason.serviceStopped);
    expect(front.closes, 1);
  });

  test('a port that does not open is bindFailed', () async {
    pairOne('1' * 64);
    writeData('sharing.json', jsonEncode({'enabled': true}));
    front.openResult = LanFrontOpenResult.bindFailed;
    final service = build();
    await service.start();
    expect(service.state.value.listening, isFalse);
    expect(service.state.value.reason, LanServePauseReason.bindFailed);
  });

  test('a new identity forgets the clients and the networks', () async {
    pairOne('1' * 64);
    writeData('identity.json', jsonEncode({'fingerprint': '0' * 64}));
    final service = build();
    await service.start();
    expect(service.clients.value, isEmpty);
    expect(File('${identity.dataDir}/clients.json').existsSync(), isFalse);
    expect(File('${identity.dataDir}/networks.json').existsSync(), isFalse);
  });

  group('pairing', () {
    late HttpServer listener;
    late int announceStatus;
    late Completer<Map<String, Object?>> announced;

    setUp(() async {
      announceStatus = 204;
      announced = Completer();
      // The client's pairing listener: a test stand-in on the loopback.
      listener = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      listener.listen((request) async {
        final body = await utf8.decoder.bind(request).join();
        if (!announced.isCompleted) {
          announced.complete(jsonDecode(body) as Map<String, Object?>);
        }
        request.response.statusCode = announceStatus;
        await request.response.close();
      });
    });

    tearDown(() => listener.close(force: true));

    Future<int> claim(_Open open, String proof) async {
      final socket = await Socket.connect(
        InternetAddress.loopbackIPv4,
        open.relayPort,
      );
      final body = jsonEncode({'proof': proof});
      socket.add(
        latin1.encode(
          '$lanRelayPreamblePrefix${open.relaySecret} 127.0.0.1\r\n'
          'POST /api/v1/pairing/claim HTTP/1.1\r\n'
          'Content-Length: ${body.length}\r\n\r\n$body',
        ),
      );
      final response = await utf8.decoder.bind(socket).join();
      socket.destroy();
      return int.parse(response.split(' ')[1]);
    }

    test('announce, claim, paired: the network becomes known', () async {
      final service = build();
      await service.start();
      await service.setEnabled(true);
      final secret = '55' * 16;
      final outcome = service.beginPairing(
        host: '127.0.0.1',
        port: listener.port,
        secretHex: secret,
        name: 'Desktop',
      );
      final body = await announced.future;
      // An unknown network: listening for the pairing only, no record.
      expect(front.opens.single.advertise, isFalse);
      expect(body['host'], '127.0.0.5');
      expect(body['port'], 4714);
      expect(body['fingerprint'], _fingerprint);
      // A device name empty after cleaning falls back to a fixed one.
      expect(body['name'], 'iPhone');
      expect(
        body['mac'],
        announceMac(
          secret: hexBytes(secret),
          host: '127.0.0.5',
          port: 4714,
          fingerprint: _fingerprint,
          name: 'iPhone',
        ),
      );

      final open = front.opens.single;
      expect(await claim(open, '0' * 64), 403);
      expect(
        await claim(
          open,
          claimProof(secret: hexBytes(secret), fingerprint: _fingerprint),
        ),
        200,
      );
      expect(await outcome, LanServePairingOutcome.paired);
      expect(service.clients.value.single.name, 'Desktop');
      await until(() => front.opens.length == 2);
      expect(front.opens.last.advertise, isTrue);
      expect(service.state.value.onKnownNetwork, isTrue);
      final stored = parseLanClients(
        File('${identity.dataDir}/clients.json').readAsStringSync(),
      );
      // The phone keeps only the token's hash.
      expect(stored.single.tokenSha256, hasLength(64));
    });

    test('an announce refused is announceFailed', () async {
      announceStatus = 403;
      final service = build();
      await service.start();
      await service.setEnabled(true);
      final outcome = await service.beginPairing(
        host: '127.0.0.1',
        port: listener.port,
        secretHex: '55' * 16,
        name: 'Desktop',
      );
      expect(outcome, LanServePairingOutcome.announceFailed);
      await until(() => !service.state.value.listening);
    });

    test('a pairing nobody claims expires', () async {
      final service = build();
      await service.start();
      await service.setEnabled(true);
      final outcome = service.beginPairing(
        host: '127.0.0.1',
        port: listener.port,
        secretHex: '55' * 16,
        name: 'Desktop',
      );
      await announced.future;
      // After the announce the expiry is moved to 30 s from it.
      await until(
        () => timers.any(
          (timer) =>
              timer.isActive &&
              timer.delay <= pairingAfterAnnounce &&
              timer.delay > Duration.zero,
        ),
      );
      timers.lastWhere((timer) => timer.isActive).fire();
      expect(await outcome, LanServePairingOutcome.expired);
    });

    test('preconditions answer at once', () async {
      final service = build();
      await service.start();
      expect(
        await service.beginPairing(
          host: '127.0.0.1',
          port: listener.port,
          secretHex: '55' * 16,
          name: 'Desktop',
        ),
        LanServePairingOutcome.sharingOff,
      );
      await service.setEnabled(true);
      expect(
        await service.beginPairing(
          host: '10.0.0.2',
          port: listener.port,
          secretHex: '55' * 16,
          name: 'Desktop',
        ),
        LanServePairingOutcome.notSameNetwork,
      );
      expect(announced.isCompleted, isFalse);
    });
  });

  // The re-review: «Interrompi» while the server's isolate was spawning went
  // to no isolate, and the stopped device played on.
  test('a playback stopped while the server spawns stays stopped', () async {
    final token = '1' * 64;
    pairOne(token);
    writeData('sharing.json', jsonEncode({'enabled': true}));
    File('${identity.incomingDir}/film.mkv').writeAsBytesSync([1, 2, 3]);
    final service = build();
    final starting = service.start();
    // Inside the spawn's await: the identity is prepared, and the spawn
    // started, in one run of microtasks, while the isolate's answer needs
    // more turns of the event loop. So one turn at a time, no timer: the
    // first turn after the preparation is inside.
    while (front.prepared == 0) {
      await Future<void>(() {});
    }
    await Future<void>(() {});
    expect(front.opens, isEmpty, reason: 'the stop must land before the open');
    service.stopPlayback('0123456789abcdef0123456789abcdef');
    await starting;
    final open = front.opens.single;

    // Straight to the content, without listing first (a list lifts the
    // block): the id is the file's, worked out as the server does.
    final id = lanFileEntries([
      IncomingFile(
        name: 'film.mkv',
        sizeBytes: 3,
        lastModifiedMs: File(
          '${identity.incomingDir}/film.mkv',
        ).lastModifiedSync().millisecondsSinceEpoch,
      ),
    ]).single.id;
    final socket = await Socket.connect(
      InternetAddress.loopbackIPv4,
      open.relayPort,
    );
    addTearDown(socket.destroy);
    socket.add(
      latin1.encode(
        '$lanRelayPreamblePrefix${open.relaySecret} 127.0.0.1\r\n'
        'GET /api/v1/files/$id/content HTTP/1.1\r\n'
        'Authorization: Bearer $token\r\n\r\n',
      ),
    );
    final first = await socket.map(latin1.decode).first;
    expect(first, startsWith('HTTP/1.1 409'));
  });

  test('a stream lowers the upload; 60 s after it, it goes back', () async {
    final token = '1' * 64;
    pairOne(token);
    writeData('sharing.json', jsonEncode({'enabled': true}));
    final file = File('${identity.incomingDir}/film.mkv');
    file.openSync(mode: FileMode.write)
      ..truncateSync(256 * 1024 * 1024)
      ..closeSync();
    engineActive.value = true;
    final service = build();
    await service.start();
    final open = front.opens.single;

    final socket = await Socket.connect(
      InternetAddress.loopbackIPv4,
      open.relayPort,
    );
    unawaited(socket.done.then<void>((_) {}, onError: (Object _) {}));
    final input = StreamIterator<List<int>>(socket);
    socket.add(
      latin1.encode(
        '$lanRelayPreamblePrefix${open.relaySecret} 127.0.0.1\r\n'
        'GET /api/v1/files HTTP/1.1\r\nAuthorization: Bearer $token\r\n\r\n',
      ),
    );
    expect(await input.moveNext(), isTrue);
    final text = utf8.decode(input.current);
    final id = RegExp(r'"id":"([0-9a-f]{32})"').firstMatch(text)!.group(1);
    socket.add(
      latin1.encode(
        'GET /api/v1/files/$id/content HTTP/1.1\r\n'
        'Authorization: Bearer $token\r\n\r\n',
      ),
    );

    await until(() => bandwidth.uploads.isNotEmpty);
    expect(bandwidth.uploads, [100]);
    expect(front.streaming, [true]);
    expect(service.state.value.uploadLowered, isTrue);
    expect(service.playbacks.value.single.fileName, 'film.mkv');
    expect(File('${identity.dataDir}/upload.json').existsSync(), isTrue);

    socket.destroy();
    await input.cancel();
    await until(
      () => timers.any(
        (timer) => timer.isActive && timer.delay == uploadIdleRestore,
      ),
    );
    timers
        .where((timer) => timer.isActive && timer.delay == uploadIdleRestore)
        .toList()
        .forEach((timer) => timer.fire());
    await until(() => bandwidth.uploads.length == 2);
    expect(bandwidth.uploads.last, 256);
    expect(service.state.value.uploadLowered, isFalse);
    expect(File('${identity.dataDir}/upload.json').existsSync(), isFalse);
  });
}
