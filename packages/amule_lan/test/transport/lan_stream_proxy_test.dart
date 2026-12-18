import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:amule_lan/src/transport/lan_stream_proxy.dart';
import 'package:amule_lan/src/transport/phone_api_client.dart';
import 'package:amule_lan/src/transport/pinned_http_client.dart';
import 'package:amule_lan/testing.dart';
import 'package:test/test.dart';

import '../support/tls.dart';

const _token =
    '4444444444444444444444444444444444444444444444444444444444444444';
const _fileId = '1870a8574271178938d92ccf4636f5a7';

// A raw response read from «mpv»'s socket.
class _RawResponse {
  _RawResponse(this.status, this.headers, this.body);

  final int status;
  final Map<String, List<String>> headers;
  final List<int> body;

  String? header(String name) => headers[name]?.single;
}

// Plays mpv: a hand-written request, so the `Range` line reaches the proxy
// byte for byte as in the fixture, even when it is not ASCII.
Future<_RawResponse> _get(
  Uri url, {
  String method = 'GET',
  String? range,
  String? path,
}) async {
  final socket = await Socket.connect(url.host, url.port);
  final lines = [
    '$method ${path ?? url.path} HTTP/1.1',
    'Host: ${url.host}:${url.port}',
    if (range != null) 'Range: $range',
    '',
    '',
  ];
  // In ISO-8859-1 when possible, as the phone reads headers: the fixture's
  // NBSP is the byte `A0`.
  final request = lines.join('\r\n');
  socket.add(
    request.codeUnits.every((unit) => unit <= 0xFF)
        ? latin1.encode(request)
        : utf8.encode(request),
  );
  await socket.flush();
  final bytes = await socket.fold<List<int>>([], (all, c) => all..addAll(c));
  socket.destroy();
  final split = _indexOf(bytes, const [13, 10, 13, 10]);
  final head = latin1.decode(bytes.sublist(0, split)).split('\r\n');
  final headers = <String, List<String>>{};
  for (final line in head.skip(1)) {
    final colon = line.indexOf(':');
    headers
        .putIfAbsent(line.substring(0, colon).toLowerCase(), () => [])
        .add(line.substring(colon + 1).trim());
  }
  return _RawResponse(
    int.parse(head.first.split(' ')[1]),
    headers,
    bytes.sublist(split + 4),
  );
}

// A phone in an isolate of its own: a body of [_busyBodyBytes] written as
// fast as the reader takes it. Sends its port, then serves until killed.
const int _busyBodyBytes = 1 << 30;

Future<void> _busyPhone(SendPort ready) async {
  final server = await phoneCertificate.bind();
  server.listen((request) async {
    request.response
      ..statusCode = 200
      ..contentLength = _busyBodyBytes;
    final chunk = List.filled(64 * 1024, 7);
    try {
      for (var sent = 0; sent < _busyBodyBytes; sent += chunk.length) {
        request.response.add(chunk);
        await request.response.flush();
      }
      await request.response.close();
    } on Object {
      // The reader left.
    }
  });
  ready.send(server.port);
}

// «mpv» in an isolate of its own: reads [url]'s body and answers every
// message on [marks] with how many bytes it has received so far.
Future<void> _busyReader((Uri, SendPort) message) async {
  final (url, replies) = message;
  final marks = ReceivePort();
  var received = 0;
  final socket = await Socket.connect(url.host, url.port);
  socket.add(utf8.encode('GET ${url.path} HTTP/1.1\r\nHost: x\r\n\r\n'));
  socket.listen((chunk) => received += chunk.length, onError: (Object _) {});
  marks.listen((_) => replies.send(received));
  replies.send(marks.sendPort);
}

int _indexOf(List<int> bytes, List<int> needle) {
  for (var i = 0; i + needle.length <= bytes.length; i++) {
    var match = true;
    for (var j = 0; j < needle.length; j++) {
      if (bytes[i + j] != needle[j]) {
        match = false;
        break;
      }
    }
    if (match) return i;
  }
  throw StateError('response without headers');
}

void main() {
  final ranges = readProtocolFixtureObject('content/range_vectors.json');
  final size = ranges['sizeBytes']! as int;
  final cases = (ranges['cases']! as List).cast<Map<String, Object?>>();

  late HttpServer phone;
  late PinnedHttpClient http;
  late LanStreamProxy proxy;
  // What the fake phone answers the next request with, and what it has
  // received.
  late Future<void> Function(HttpRequest request) respond;
  final received = <HttpRequest>[];

  setUp(() async {
    received.clear();
    phone = await phoneCertificate.bind();
    phone.listen((request) {
      received.add(request);
      unawaited(respond(request));
    });
    http = const PinnedHttpClientFactory().create(phoneCertificate.pin);
    proxy = LanStreamProxy();
  });

  tearDown(() async {
    await proxy.stop();
    http.close();
    await phone.close(force: true);
  });

  PhoneApiClient api() => PhoneApiClient(
    http: http,
    host: InternetAddress.loopbackIPv4.address,
    port: phone.port,
    token: _token,
  );

  test(
    'listens on the loopback, with the token and the name in the path',
    () async {
      final url = await proxy.start(api(), _fileId, extension: 'mkv');
      expect(url.host, InternetAddress.loopbackIPv4.address);
      expect(url.pathSegments, hasLength(2));
      expect(url.pathSegments.first, matches(RegExp(r'^[0-9a-f]{32}$')));
      expect(url.pathSegments.last, 'media.mkv');
    },
  );

  group('relays the phone\'s response as it is '
      '(content/range_vectors.json)', () {
    test('the fixture is not empty', () => expect(cases, isNotEmpty));

    for (final entry in cases) {
      final range = entry['range'] as String?;
      test('Range: ${jsonEncode(range)}', () async {
        final status = entry['status']! as int;
        final contentRange = entry['contentRange'] as String?;
        final length = entry['contentLength'] as int?;
        respond = (request) async {
          final response = request.response..statusCode = status;
          if (contentRange != null) {
            response.headers.set(HttpHeaders.contentRangeHeader, contentRange);
          }
          if (status == 416) {
            await sendEnvelope(response, 416, 'range_not_satisfiable');
            return;
          }
          response.headers
            ..set(HttpHeaders.acceptRangesHeader, 'bytes')
            ..contentType = ContentType('video', 'x-matroska');
          response.contentLength = length!;
          response.add(List.filled(length, 7));
          await response.close();
        };
        final url = await proxy.start(api(), _fileId, extension: 'mkv');
        final reply = await _get(url, range: range);

        if (range != null && range.codeUnits.any((unit) => unit > 0x7E)) {
          // `HttpClient` writes nothing beyond ASCII: the proxy refuses on its
          // own (see `LanStreamProxy`), without calling the phone.
          expect(reply.status, 416);
          expect(received, isEmpty);
          return;
        }
        final upstream = received.single;
        expect(upstream.uri.path, '/api/v1/files/$_fileId/content');
        expect(upstream.headers[HttpHeaders.authorizationHeader], [
          'Bearer $_token',
        ]);
        // The `Range` line reaches the phone with the same bytes mpv sent (the
        // spaces at the ends belong to HTTP, not to the value).
        expect(
          upstream.headers[HttpHeaders.rangeHeader],
          range == null ? isNull : [range.trim()],
        );
        expect(reply.status, status);
        expect(reply.header('content-range'), contentRange);
        expect(reply.header('connection'), 'close');
        if (status == 416) {
          final error = jsonDecode(utf8.decode(reply.body)) as Map;
          expect((error['error'] as Map)['code'], 'range_not_satisfiable');
        } else {
          expect(reply.header('content-length'), '$length');
          expect(reply.body, hasLength(length));
          expect(reply.header('accept-ranges'), 'bytes');
          expect(reply.header('content-type'), 'video/x-matroska');
        }
      });
    }
  });

  test('HEAD: the headers, no body', () async {
    respond = (request) async {
      request.response
        ..statusCode = 200
        ..contentLength = size
        ..headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      await request.response.close();
    };
    final url = await proxy.start(api(), _fileId, extension: 'mkv');
    final reply = await _get(url, method: 'HEAD');
    expect(received.single.method, 'HEAD');
    expect(reply.status, 200);
    expect(reply.header('content-length'), '$size');
    expect(reply.body, isEmpty);
  });

  test('a wrong token: 404, and the phone hears nothing', () async {
    respond = (request) => request.response.close();
    final url = await proxy.start(api(), _fileId, extension: 'mkv');
    final wrong = '0' * 32;
    final reply = await _get(url, path: '/$wrong/media.mkv');
    expect(reply.status, 404);
    expect(received, isEmpty);
  });

  test('another method: 405', () async {
    respond = (request) => request.response.close();
    final url = await proxy.start(api(), _fileId, extension: 'mkv');
    final reply = await _get(url, method: 'POST');
    expect(reply.status, 405);
    expect(received, isEmpty);
  });

  test('the phone is not there: 502', () async {
    final url = await proxy.start(
      PhoneApiClient(
        http: const PinnedHttpClientFactory().create(otherCertificate.pin),
        host: InternetAddress.loopbackIPv4.address,
        port: phone.port,
        token: _token,
      ),
      _fileId,
      extension: 'mkv',
    );
    final reply = await _get(url);
    expect(reply.status, 502);
  });

  test('mpv closes: the phone\'s response closes too', () async {
    final upstreamGone = Completer<void>();
    respond = (request) async {
      // A body that never ends: the phone keeps writing while the connection
      // is there. No idle limit closes it on our side.
      request.response
        ..statusCode = 206
        ..contentLength = 1 << 30
        ..headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes 0-1073741823/$size',
        );
      final socket = await request.response.detachSocket();
      socket.add(List.filled(1024, 1));
      socket.listen(
        (_) {},
        onDone: () {
          if (!upstreamGone.isCompleted) upstreamGone.complete();
        },
        onError: (Object _) {
          if (!upstreamGone.isCompleted) upstreamGone.complete();
        },
      );
    };
    final url = await proxy.start(api(), _fileId, extension: 'mkv');
    final mpv = await Socket.connect(url.host, url.port);
    mpv.add(
      utf8.encode(
        'GET ${url.path} HTTP/1.1\r\nHost: localhost\r\nRange: bytes=0-\r\n\r\n',
      ),
    );
    // The first bytes arrive: the response is in progress.
    await mpv.first;
    mpv.destroy();
    await upstreamGone.future.timeout(const Duration(seconds: 5));
  });

  test('mpv stops reading: the proxy stops reading the phone', () async {
    // How much the phone has handed to its socket: it stops growing only if
    // the proxy stops taking the bytes.
    var sent = 0;
    respond = (request) async {
      request.response
        ..statusCode = 200
        ..contentLength = 1 << 30;
      final socket = await request.response.detachSocket();
      final chunk = List.filled(64 * 1024, 1);
      try {
        while (sent < 1 << 30) {
          socket.add(chunk);
          await socket.flush();
          sent += chunk.length;
        }
      } on Object {
        // The proxy left.
      }
    };
    final url = await proxy.start(api(), _fileId, extension: 'mkv');
    final mpv = await Socket.connect(url.host, url.port);
    addTearDown(mpv.destroy);
    mpv.add(utf8.encode('GET ${url.path} HTTP/1.1\r\nHost: x\r\n\r\n'));
    // The first bytes arrive, and then «mpv» reads no more.
    final firstBytes = Completer<void>();
    final reading = mpv.listen((_) {
      if (!firstBytes.isCompleted) firstBytes.complete();
    });
    await firstBytes.future;
    reading.pause();

    // Let every buffer between the two fill up.
    await Future<void>.delayed(const Duration(seconds: 2));
    final settled = sent;
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(sent, settled, reason: 'the phone kept writing to a stalled mpv');
    // The sockets' buffers, not the file: a proxy that read on would hold
    // hundreds of MB by now.
    expect(settled, lessThan(64 * 1024 * 1024));
  });

  test('stop closes the responses in progress', () async {
    final upstreamGone = Completer<void>();
    respond = (request) async {
      request.response
        ..statusCode = 200
        ..contentLength = 1 << 30;
      final socket = await request.response.detachSocket();
      socket.add(List.filled(1024, 1));
      socket.listen(
        (_) {},
        onDone: () {
          if (!upstreamGone.isCompleted) upstreamGone.complete();
        },
        onError: (Object _) {
          if (!upstreamGone.isCompleted) upstreamGone.complete();
        },
      );
    };
    final url = await proxy.start(api(), _fileId, extension: 'mkv');
    final mpv = await Socket.connect(url.host, url.port);
    mpv.add(utf8.encode('GET ${url.path} HTTP/1.1\r\nHost: x\r\n\r\n'));
    final mpvGone = Completer<void>();
    final firstBytes = Completer<void>();
    mpv.listen(
      (_) {
        if (!firstBytes.isCompleted) firstBytes.complete();
      },
      onDone: mpvGone.complete,
      onError: (Object _) {},
    );
    // The first bytes arrive: the response is in progress.
    await firstBytes.future;
    await proxy.stop();
    await upstreamGone.future.timeout(const Duration(seconds: 5));
    await mpvGone.future.timeout(const Duration(seconds: 5));
  });

  test('stop closes the listening port', () async {
    final url = await proxy.start(api(), _fileId, extension: 'mkv');
    await proxy.stop();
    await expectLater(
      Socket.connect(url.host, url.port),
      throwsA(isA<SocketException>()),
    );
  });

  test(
    'a stop while it starts: the start fails, and a new one works',
    () async {
      respond = (request) => request.response.close();
      final starting = expectLater(
        proxy.start(api(), _fileId, extension: 'mkv'),
        throwsA(isA<StateError>()),
      );
      await proxy.stop();
      await starting;

      final url = await proxy.start(api(), _fileId, extension: 'mkv');
      final reply = await _get(url);
      expect(reply.status, 200);
    },
  );

  test('two overlapping starts: the first session is closed, not left '
      'running', () async {
    respond = (request) => request.response.close();
    final first = proxy.start(api(), _fileId, extension: 'mkv');
    final second = proxy.start(api(), _fileId, extension: 'mkv');
    final firstUrl = await first;
    final secondUrl = await second;
    await expectLater(
      Socket.connect(firstUrl.host, firstUrl.port),
      throwsA(isA<SocketException>()),
    );
    expect((await _get(secondUrl)).status, 200);
  });

  test('a stop while its isolate starts: the isolate closes and exits, '
      'not killed', () async {
    final starting = expectLater(
      proxy.start(api(), _fileId, extension: 'mkv'),
      throwsA(isA<StateError>()),
    );
    // One turn of the event loop: the session exists and its isolate is
    // being spawned, not yet listening.
    await Future<void>(() {});
    // Below the 5 s after which a session's isolate is killed: it got `stop`
    // once ready, and exited by itself.
    await proxy.stop().timeout(const Duration(seconds: 4));
    await starting;
  });

  // The TV's first frame took 18–26 s: the proxy shared Android's main thread
  // with the spinner, and read the phone at ~380 KiB/s (2026-12-06). In its
  // own isolate it relays while the owner's is busy.
  test('keeps relaying while the owner\'s isolate is busy', () async {
    final phoneReady = ReceivePort();
    final phoneIsolate = await Isolate.spawn(_busyPhone, phoneReady.sendPort);
    addTearDown(() => phoneIsolate.kill(priority: Isolate.immediate));
    final busyPort = await phoneReady.first as int;
    final url = await proxy.start(
      PhoneApiClient(
        http: http,
        host: InternetAddress.loopbackIPv4.address,
        port: busyPort,
        token: _token,
      ),
      _fileId,
      extension: 'mkv',
    );

    final replies = ReceivePort();
    final readerIsolate = await Isolate.spawn(_busyReader, (
      url,
      replies.sendPort,
    ));
    addTearDown(() => readerIsolate.kill(priority: Isolate.immediate));
    final counts = StreamIterator(replies);
    await counts.moveNext();
    final marks = counts.current as SendPort;
    // Wait for the body to flow before blocking.
    var before = 0;
    while (before == 0) {
      marks.send(null);
      await counts.moveNext();
      before = counts.current as int;
    }

    // This isolate does nothing else for four seconds: no event of its own
    // runs, as on the TV's main thread under the spinner.
    marks.send(null);
    final busy = Stopwatch()..start();
    while (busy.elapsed < const Duration(seconds: 4)) {}
    marks.send(null);

    await counts.moveNext();
    final start = counts.current as int;
    await counts.moveNext();
    final end = counts.current as int;
    await counts.cancel();
    // Over loopback the isolate moves hundreds of MB/s; on this isolate the
    // proxy moved only what the sockets' buffers held.
    expect(end - start, greaterThan(32 * 1024 * 1024));
  });

  group('a playback stopped from the phone (§10, playback_stopped)', () {
    // Completes at the signal's first `true`.
    Future<void> stoppedSignal() {
      final done = Completer<void>();
      void listener() {
        if (proxy.stoppedByPhone.value && !done.isCompleted) done.complete();
      }

      proxy.stoppedByPhone.addListener(listener);
      return done.future;
    }

    // The phone starts a 1000-byte body, sends 10 and closes: that is how it
    // closes the open streams when the playback is stopped.
    Future<void> shortBody(HttpRequest request) async {
      request.response
        ..statusCode = 206
        ..contentLength = 1000
        ..headers.set(HttpHeaders.contentRangeHeader, 'bytes 0-999/$size');
      final socket = await request.response.detachSocket();
      socket.add(List.filled(10, 1));
      await socket.flush();
      socket.destroy();
    }

    test('a 409 playback_stopped sets the signal, and mpv gets the '
        'same response', () async {
      final fixture = readProtocolFixtureObject('errors/playback_stopped.json');
      respond = (request) async {
        request.response
          ..statusCode = fixture['status']! as int
          ..headers.contentType = ContentType.json
          ..write(jsonEncode(fixture['body']));
        await request.response.close();
      };
      final url = await proxy.start(api(), _fileId, extension: 'mkv');
      expect(proxy.stoppedByPhone.value, isFalse);
      // The signal comes from the proxy's isolate, by message.
      final stopped = stoppedSignal();

      final reply = await _get(url, range: 'bytes=0-');

      await stopped.timeout(const Duration(seconds: 5));
      expect(reply.status, 409);
      final error = jsonDecode(utf8.decode(reply.body)) as Map;
      expect((error['error'] as Map)['code'], 'playback_stopped');
    });

    // A 409's body used to be read whole into memory, with no limit.
    test('a 409 with a body over 4 KiB is not read whole and does not '
        'set it', () async {
      final fixture = readProtocolFixtureObject('errors/playback_stopped.json');
      final envelope = Map<String, Object?>.of(
        fixture['body']! as Map<String, Object?>,
      );
      envelope['padding'] = 'x' * 64 * 1024;
      respond = (request) async {
        request.response
          ..statusCode = 409
          ..headers.contentType = ContentType.json
          ..write(jsonEncode(envelope));
        await request.response.close();
      };
      final url = await proxy.start(api(), _fileId, extension: 'mkv');

      final reply = await _get(url, range: 'bytes=0-');

      expect(reply.status, 409);
      expect(reply.body, isEmpty);
      expect(proxy.stoppedByPhone.value, isFalse);
    });

    test('another 409 does not set it', () async {
      respond = (request) => sendEnvelope(request.response, 409, 'future');
      final url = await proxy.start(api(), _fileId, extension: 'mkv');

      final reply = await _get(url);

      expect(reply.status, 409);
      expect(proxy.stoppedByPhone.value, isFalse);
    });

    test('a body cut short, and the HEAD probe gets 409: set', () async {
      final stopped = stoppedSignal();
      respond = (request) async {
        if (request.method == 'GET') return shortBody(request);
        // A HEAD carries no envelope: the status decides.
        request.response.statusCode = 409;
        await request.response.close();
      };
      final url = await proxy.start(api(), _fileId, extension: 'mkv');

      await _get(url, range: 'bytes=0-');
      await stopped.timeout(const Duration(seconds: 5));

      expect(received.map((request) => request.method), ['GET', 'HEAD']);
    });

    test('a body cut short, and the probe gets 206: not set, and only one '
        'probe', () async {
      final probeDiscarded = Completer<void>();
      respond = (request) async {
        if (request.method == 'GET') return shortBody(request);
        request.response
          ..statusCode = 206
          ..contentLength = 1000;
        final socket = await request.response.detachSocket();
        // The proxy closes the probe right before looking at its status: by
        // the time the socket is seen closed from here, the decision is made.
        socket.listen(
          (_) {},
          onDone: probeDiscarded.complete,
          onError: (Object _) {},
        );
      };
      final url = await proxy.start(api(), _fileId, extension: 'mkv');

      await _get(url, range: 'bytes=0-');
      await probeDiscarded.future.timeout(const Duration(seconds: 5));

      expect(proxy.stoppedByPhone.value, isFalse);
      expect(received.map((request) => request.method), ['GET', 'HEAD']);
    });

    test('a complete body sends no probe', () async {
      respond = (request) async {
        request.response
          ..statusCode = 200
          ..contentLength = 10
          ..add(List.filled(10, 1));
        await request.response.close();
      };
      final url = await proxy.start(api(), _fileId, extension: 'mkv');

      final reply = await _get(url);

      expect(reply.body, hasLength(10));
      expect(received.single.method, 'GET');
      expect(proxy.stoppedByPhone.value, isFalse);
    });
  });
}
