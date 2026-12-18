import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:amule_lan/src/pairing_crypto.dart';
import 'package:amule_lan/src/server/lan_relay_isolate.dart';
import 'package:amule_lan/src/server/lan_relay_server.dart';
import 'package:amule_lan/src/server/lan_server_decisions.dart';
import 'package:amule_lan/src/server/lan_server_protocol.dart';
import 'package:test/test.dart';

const String _secret = '0123456789abcdef0123456789abcdef';
final String _token = '7' * 64;

// The TLS front's connection, in an isolate of its own: the relay line, one
// request, and on every message on [marks] how many bytes have arrived.
Future<void> _reader((int, String, SendPort) message) async {
  final (port, request, replies) = message;
  final marks = ReceivePort();
  var received = 0;
  final socket = await Socket.connect(InternetAddress.loopbackIPv4, port);
  socket.add(
    latin1.encode('$lanRelayPreamblePrefix$_secret 192.168.1.20\r\n$request'),
  );
  socket.listen((chunk) => received += chunk.length, onError: (Object _) {});
  marks.listen((_) => replies.send(received));
  replies.send(marks.sendPort);
}

void main() {
  late Directory incoming;
  late LanRelayIsolate relay;
  late List<String> claims;
  late List<List<LanStreamFact>> streams;
  late Map<String, LanServedFile> index;

  setUp(() async {
    incoming = await Directory.systemTemp.createTemp('lan_relay_isolate');
    // Sparse and large: the stream outlasts the busy seconds.
    File('${incoming.path}/film.mkv').openSync(mode: FileMode.write)
      ..truncateSync(1 << 30)
      ..closeSync();
    claims = [];
    streams = [];
    index = {};
    relay = await LanRelayIsolate.spawn(
      secret: _secret,
      incomingDir: incoming.path,
      clients: [
        LanClientRecord(
          id: 'a',
          name: 'Desktop',
          tokenSha256: tokenSha256(_token),
          pairedAtMs: 1,
        ),
      ],
      blocked: const {},
      events: LanRelayEvents(
        claim: (body) {
          claims.add(body ?? '');
          return (const LanClaimFailed('pairing_closed'), const []);
        },
        revoke: (_) {},
        streamsChanged: streams.add,
        filesListed: (_) {},
        indexChanged: (byId) => index = byId,
      ),
    );
  });

  tearDown(() async {
    await relay.close();
    await incoming.delete(recursive: true);
  });

  // On iOS the service's isolate is the main thread's: a busy screen there
  // slowed the TV's proxy to ~380 KiB/s (`8cce3d6`). In its own isolate the
  // server keeps serving while the service's isolate does nothing else.
  test('keeps serving while the service\'s isolate is busy', () async {
    // The list first: the index is the only way to an id.
    final listed = ReceivePort();
    final lister = await Isolate.spawn(_reader, (
      relay.port,
      'GET /api/v1/files HTTP/1.1\r\nAuthorization: Bearer $_token\r\n\r\n',
      listed.sendPort,
    ));
    addTearDown(() => lister.kill(priority: Isolate.immediate));
    await listed.first;
    while (index.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    final id = index.keys.single;

    final replies = ReceivePort();
    final reader = await Isolate.spawn(_reader, (
      relay.port,
      'GET /api/v1/files/$id/content HTTP/1.1\r\n'
          'Authorization: Bearer $_token\r\n\r\n',
      replies.sendPort,
    ));
    addTearDown(() => reader.kill(priority: Isolate.immediate));
    final counts = StreamIterator(replies);
    await counts.moveNext();
    final marks = counts.current as SendPort;
    var before = 0;
    while (before == 0) {
      marks.send(null);
      await counts.moveNext();
      before = counts.current as int;
    }

    marks.send(null);
    final busy = Stopwatch()..start();
    while (busy.elapsed < const Duration(seconds: 4)) {}
    marks.send(null);

    await counts.moveNext();
    final start = counts.current as int;
    await counts.moveNext();
    final end = counts.current as int;
    await counts.cancel();
    expect(end - start, greaterThan(32 * 1024 * 1024));
    // The stream reached the service, by message.
    expect(streams.where((facts) => facts.isNotEmpty), isNotEmpty);
  });

  // The re-review's repro: a claim that threw on the service's side was
  // never answered, and its connection waited forever.
  test('a claim that throws is answered 500 at once', () async {
    final throwing = await LanRelayIsolate.spawn(
      secret: _secret,
      incomingDir: incoming.path,
      clients: const [],
      blocked: const {},
      events: LanRelayEvents(
        claim: (_) => throw StateError('boom'),
        revoke: (_) {},
        streamsChanged: (_) {},
        filesListed: (_) {},
        indexChanged: (_) {},
      ),
    );
    addTearDown(throwing.close);
    final socket = await Socket.connect(
      InternetAddress.loopbackIPv4,
      throwing.port,
    );
    addTearDown(socket.destroy);
    socket.add(
      latin1.encode(
        '$lanRelayPreamblePrefix$_secret 192.168.1.20\r\n'
        'POST /api/v1/pairing/claim HTTP/1.1\r\n'
        'Content-Length: 76\r\n\r\n'
        '{"proof":"${'0' * 64}"}',
      ),
    );
    final first = await socket
        .map(latin1.decode)
        .first
        .timeout(const Duration(seconds: 3));
    expect(first, startsWith('HTTP/1.1 500'));
  });

  test('a claim is the service\'s to decide, by message', () async {
    final replies = ReceivePort();
    final claimer = await Isolate.spawn(_reader, (
      relay.port,
      'POST /api/v1/pairing/claim HTTP/1.1\r\nContent-Length: 2\r\n\r\n{}',
      replies.sendPort,
    ));
    addTearDown(() => claimer.kill(priority: Isolate.immediate));
    await replies.first;
    while (claims.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(claims, ['{}']);
  });
}
