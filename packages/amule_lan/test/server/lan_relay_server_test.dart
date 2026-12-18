import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:amule_lan/src/pairing_crypto.dart';
import 'package:amule_lan/src/server/lan_relay_server.dart';
import 'package:amule_lan/src/server/lan_server_decisions.dart';
import 'package:amule_lan/src/server/lan_server_protocol.dart';
import 'package:test/test.dart';

/// A response as read from the socket: status, headers (names lowercased)
/// and body, or `closed` when the server closed without a byte.
class _Response {
  _Response(this.status, this.headers, this.body);
  final int status;
  final Map<String, String> headers;
  final List<int> body;

  String get code =>
      ((jsonDecode(utf8.decode(body)) as Map)['error'] as Map)['code']!
          as String;
}

class _FakeBackend implements LanServerBackend {
  _FakeBackend(this.files);

  final List<LanServedFile> files;
  final clientsList = <LanClientRecord>[];
  final blocked = <String>{};
  final revoked = <String>[];
  final streamChanges = StreamController<int>.broadcast();

  @override
  List<LanClientRecord> clients() => clientsList;

  @override
  Future<LanClaimReply> claim(String? body) async =>
      const LanClaimFailed('pairing_closed');

  @override
  void revoke(String clientId) => revoked.add(clientId);

  @override
  List<LanServedFile> listFiles() => files;

  @override
  LanServedFile? fileOf(String id) {
    for (final file in files) {
      if (file.entry.id == id) return file;
    }
    return null;
  }

  @override
  void onStreamsChanged(LanRelayServer source, List<LanStreamFact> streams) =>
      streamChanges.add(streams.length);

  @override
  bool contentAllowed(String clientId) => !blocked.contains(clientId);

  @override
  void onFilesListed(String clientId) => blocked.remove(clientId);
}

String _token(String digit) => digit * 64;

void main() {
  late Directory folder;
  late _FakeBackend backend;
  late LanRelayServer server;
  late LanServedFile small;
  late LanServedFile big;

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('lan_relay_test');
    final smallFile = File('${folder.path}/clip.mkv')
      ..writeAsBytesSync(List.generate(1000, (i) => i % 251));
    // Sparse and large: a stream that is not read stays open, the socket's
    // buffers full, so the limits on open streams can be seen.
    final bigFile = File('${folder.path}/film.mkv');
    final handle = bigFile.openSync(mode: FileMode.write)
      ..truncateSync(256 * 1024 * 1024);
    handle.closeSync();
    LanServedFile served(File file, String name) {
      final source = IncomingFile(
        name: name,
        sizeBytes: file.lengthSync(),
        lastModifiedMs: 1,
      );
      return LanServedFile(
        entry: lanFileEntries([source]).single,
        path: file.path,
      );
    }

    small = served(smallFile, 'clip.mkv');
    big = served(bigFile, 'film.mkv');
    backend = _FakeBackend([small, big]);
    for (final (id, digit) in [('a', '1'), ('b', '2'), ('c', '3')]) {
      backend.clientsList.add(
        LanClientRecord(
          id: id,
          name: 'Desktop $id',
          tokenSha256: tokenSha256(_token(digit)),
          pairedAtMs: 1,
        ),
      );
    }
    server = await LanRelayServer.bind(backend);
  });

  tearDown(() async {
    await server.close();
    await folder.delete(recursive: true);
  });

  Future<Socket> connect({String? secret, String peer = '192.168.1.20'}) async {
    final socket = await Socket.connect(
      InternetAddress.loopbackIPv4,
      server.port,
    );
    // A server that resets the connection on purpose (the limits, a close)
    // reports it on the socket's sink too: not a failure of the test.
    unawaited(socket.done.then<void>((_) {}, onError: (Object _) {}));
    socket.add(
      latin1.encode(
        '$lanRelayPreamblePrefix${secret ?? server.secret} $peer\r\n',
      ),
    );
    return socket;
  }

  // Reads one response; null if the server closed without a byte.
  Future<_Response?> readResponse(
    StreamIterator<List<int>> input, {
    bool headOnly = false,
  }) async {
    final received = <int>[];
    int headEnd() {
      for (var i = 0; i + 3 < received.length; i++) {
        if (received[i] == 13 &&
            received[i + 1] == 10 &&
            received[i + 2] == 13 &&
            received[i + 3] == 10) {
          return i;
        }
      }
      return -1;
    }

    while (headEnd() < 0) {
      if (!await input.moveNext()) return null;
      received.addAll(input.current);
    }
    final end = headEnd();
    final lines = latin1.decode(received.sublist(0, end)).split('\r\n');
    final headers = {
      for (final line in lines.skip(1))
        line.substring(0, line.indexOf(':')).toLowerCase(): line
            .substring(line.indexOf(':') + 1)
            .trim(),
    };
    final length = headOnly ? 0 : int.parse(headers['content-length'] ?? '0');
    final body = received.sublist(end + 4);
    while (body.length < length) {
      if (!await input.moveNext()) break;
      body.addAll(input.current);
    }
    return _Response(int.parse(lines.first.split(' ')[1]), headers, body);
  }

  Future<_Response?> request(
    String method,
    String target, {
    String? token,
    List<String> extra = const [],
  }) async {
    final socket = await connect();
    final input = StreamIterator<List<int>>(socket);
    socket.add(
      latin1.encode(
        '$method $target HTTP/1.1\r\n'
        '${token == null ? '' : 'Authorization: Bearer $token\r\n'}'
        '${extra.map((line) => '$line\r\n').join()}'
        '\r\n',
      ),
    );
    final response = await readResponse(input, headOnly: method == 'HEAD');
    socket.destroy();
    await input.cancel();
    return response;
  }

  test('a connection without the secret is closed without a word', () async {
    final socket = await connect(secret: '0' * 32);
    socket.add(latin1.encode('GET /api/v1/files HTTP/1.1\r\n\r\n'));
    expect(await socket.isEmpty, isTrue);
  });

  test('a connection silent past the preamble deadline is closed', () async {
    // The front writes its line at once: a silent connection is another
    // app holding one of the slots kept for the line.
    final socket = await Socket.connect(
      InternetAddress.loopbackIPv4,
      server.port,
    );
    unawaited(socket.done.then<void>((_) {}, onError: (Object _) {}));
    final elapsed = Stopwatch()..start();
    expect(await socket.isEmpty, isTrue);
    expect(elapsed.elapsed, lessThan(const Duration(seconds: 4)));
    expect(
      elapsed.elapsed,
      greaterThanOrEqualTo(
        lanRelayPreambleDeadline - const Duration(milliseconds: 100),
      ),
    );
  });

  test('a stranger gets 401 with WWW-Authenticate', () async {
    final response = await request('GET', '/api/v1/files');
    expect(response!.status, 401);
    expect(response.headers['www-authenticate'], 'Bearer');
    expect(response.code, 'unauthorized');
  });

  test('a paired client lists the files', () async {
    final response = await request('GET', '/api/v1/files', token: _token('1'));
    expect(response!.status, 200);
    final files =
        (jsonDecode(utf8.decode(response.body)) as Map)['files'] as List;
    expect(files, hasLength(2));
  });

  test('content: a range, HEAD without a body, 416', () async {
    final target = '/api/v1/files/${small.entry.id}/content';
    final partial = await request(
      'GET',
      target,
      token: _token('1'),
      extra: ['Range: bytes=10-19'],
    );
    expect(partial!.status, 206);
    expect(partial.headers['content-range'], 'bytes 10-19/1000');
    expect(partial.headers['cache-control'], 'no-store');
    expect(partial.headers['connection'], 'close');
    expect(partial.body, [for (var i = 10; i < 20; i++) i % 251]);

    final head = await request('HEAD', target, token: _token('1'));
    expect(head!.status, 200);
    expect(head.headers['content-length'], '1000');
    expect(head.body, isEmpty);

    final refused = await request(
      'GET',
      target,
      token: _token('1'),
      extra: ['Range: bytes=1000-'],
    );
    expect(refused!.status, 416);
    expect(refused.headers['content-range'], 'bytes */1000');
  });

  test(
    'a stopped playback gets 409 until the client lists the files',
    () async {
      backend.blocked.add('a');
      final target = '/api/v1/files/${small.entry.id}/content';
      final stopped = await request('GET', target, token: _token('1'));
      expect(stopped!.status, 409);
      expect(stopped.code, 'playback_stopped');
      await request('GET', '/api/v1/files', token: _token('1'));
      final again = await request('GET', target, token: _token('1'));
      expect(again!.status, 200);
    },
  );

  test('DELETE self answers 204, then revokes', () async {
    final response = await request(
      'DELETE',
      '/api/v1/clients/self',
      token: _token('2'),
    );
    expect(response!.status, 204);
    expect(backend.revoked, ['b']);
  });

  group('streams', () {
    Future<(Socket, StreamIterator<List<int>>)> openStream(String token) async {
      final socket = await connect();
      final input = StreamIterator<List<int>>(socket);
      socket.add(
        latin1.encode(
          'GET /api/v1/files/${big.entry.id}/content HTTP/1.1\r\n'
          'Authorization: Bearer $token\r\n\r\n',
        ),
      );
      // The head arrives; the body is left unread, so the stream stays open.
      expect(await input.moveNext(), isTrue);
      return (socket, input);
    }

    Future<bool> endsBeforeTheEnd(StreamIterator<List<int>> input) async {
      var received = 0;
      while (await input.moveNext()) {
        received += input.current.length;
      }
      return received < big.entry.source.sizeBytes;
    }

    test('a third stream from one client closes its oldest', () async {
      final counts = <int>[];
      final subscription = backend.streamChanges.stream.listen(counts.add);
      final (first, firstInput) = await openStream(_token('1'));
      final (second, _) = await openStream(_token('1'));
      final (third, _) = await openStream(_token('1'));
      expect(await endsBeforeTheEnd(firstInput), isTrue);
      expect(counts.last, 2);
      for (final socket in [first, second, third]) {
        socket.destroy();
      }
      await subscription.cancel();
    });

    test('a fifth stream in all gets 503 too_many_streams', () async {
      final sockets = <Socket>[];
      for (final digit in ['1', '1', '2', '2']) {
        sockets.add((await openStream(_token(digit))).$1);
      }
      final refused = await request(
        'GET',
        '/api/v1/files/${big.entry.id}/content',
        token: _token('3'),
      );
      expect(refused!.status, 503);
      expect(refused.code, 'too_many_streams');
      expect(refused.headers['retry-after'], '1');
      for (final socket in sockets) {
        socket.destroy();
      }
    });
  });

  test('closing the server closes its connections', () async {
    final socket = await connect();
    final input = StreamIterator<List<int>>(socket);
    await server.close();
    // Closed, or reset: either way nothing more comes.
    final more = await input.moveNext().catchError(
      (Object _) => false,
      test: (error) => error is SocketException,
    );
    expect(more, isFalse);
  });
}
