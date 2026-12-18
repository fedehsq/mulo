import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import '../exceptions/lan_exception.dart';
import '../observable_value.dart';
import '../pairing_crypto.dart';
import 'error_envelope.dart';
import 'phone_api_client.dart';
import 'pinned_http_client.dart';

// 128 bits: a token another program on the computer cannot guess.
const int _tokenBytes = 16;

// How long a stopped session's isolate has to close its sockets and exit
// before it is killed.
const Duration _isolateExitTimeout = Duration(seconds: 5);

// A `409`'s envelope fits in a few hundred bytes: past this the body is not an
// envelope, and holding it all in memory would be the sender's choice.
const int _conflictBodyCap = 4 * 1024;

// The headers that are not relayed: they describe a connection, not what it
// carries (RFC 9110, §7.6.1). `Content-Length` is written separately.
const Set<String> _hopByHop = {
  'connection',
  'keep-alive',
  'transfer-encoding',
  'content-length',
  'proxy-connection',
  'te',
  'trailer',
  'upgrade',
};

/// The loopback proxy mpv reads a phone's file from (§13).
///
/// mpv cannot pin a certificate, and its `protocol_whitelist` stays
/// `http,tcp`: it speaks plain HTTP to this proxy, and the proxy speaks pinned
/// HTTPS to the phone. One session, one file. It listens on
/// `InternetAddress.loopbackIPv4`, on a port the system picks; the path
/// carries a 128-bit token compared in constant time, because any program can
/// talk on the loopback.
///
/// Each mpv request opens its own to the phone, with the `Range` lines as they
/// are, and the response comes back as it is — `206`, `416`, `Content-Range`
/// and the error body included: the phone decides. No idle limit on the body
/// (phase 2 holds reads open); when mpv closes its socket, the phone's
/// response is closed. One response per connection.
///
/// The playback can be stopped from the phone (§10, `playback_stopped`): the
/// proxy recognizes it and says so with [stoppedByPhone], while relaying the
/// same response to mpv.
///
/// Each session runs in an isolate of its own, which builds its own pinned
/// client from the phone's endpoint. On Android the UI isolate runs on the
/// main thread, and on the TV the spinner over the player's platform view
/// kept it busy enough (a GC every ~200 ms) that the proxy read the phone at
/// ~380 KiB/s and the first frame took 18–26 s; the same proxy unstarved moves
/// 1–2.5 MB/s (`docs/vendor/android_lan_server.md`, 2026-12-06). The phone's
/// token and the path's token cross into it by message only.
class LanStreamProxy {
  LanStreamProxy({Random? random}) : _random = random ?? Random.secure();

  final Random _random;
  _ProxySession? _session;
  // Counts the [stop]s: one that comes while [start] closes the previous
  // session, before the new one exists, still stops that start.
  int _stops = 0;
  // The last [start], done or not, failed or not.
  Future<void> _starting = Future.value();
  final MutableObservableValue<bool> _stoppedByPhone = MutableObservableValue(
    false,
  );

  /// True when the phone stopped this playback: it answered the content with
  /// `409 playback_stopped`, or closed a stream halfway and a `HEAD` probe
  /// right after got `409`. Back to false at every [start].
  ObservableValue<bool> get stoppedByPhone => _stoppedByPhone;

  /// Starts serving [phone]'s [fileId]. [extension] (`mkv`, `mp3`...) goes in
  /// the path's name: some demuxers look at it to pick the format. A previous
  /// session is closed. Throws a [StateError] if the proxy does not bind, or
  /// if [stop] is called before it is ready.
  Future<Uri> start(
    PhoneApiClient phone,
    String fileId, {
    required String extension,
  }) async {
    final stops = _stops;
    // One start at a time: two overlapping ones would both find no session
    // to close, and the first one's isolate would be left running unowned.
    final previous = _starting;
    final done = Completer<void>();
    _starting = done.future;
    try {
      await previous;
      return await _start(phone, fileId, extension, stops);
    } finally {
      done.complete();
    }
  }

  Future<Uri> _start(
    PhoneApiClient phone,
    String fileId,
    String extension,
    int stops,
  ) async {
    await _close();
    if (_stops != stops) {
      throw StateError('the stream proxy was stopped while starting');
    }
    _stoppedByPhone.value = false;
    final token = hexOf([
      for (var i = 0; i < _tokenBytes; i++) _random.nextInt(256),
    ]);
    final fileName = 'media.$extension';
    // A stopped session says nothing more: the signal is only the current
    // one's.
    final session = _session = _ProxySession(
      onStoppedByPhone: () => _stoppedByPhone.value = true,
    );
    final port = await session.open(
      _ProxyConfig(
        phone: phoneEndpointOf(phone),
        fileId: fileId,
        token: token,
        fileName: fileName,
      ),
    );
    return Uri(
      scheme: 'http',
      host: InternetAddress.loopbackIPv4.address,
      port: port,
      pathSegments: [token, fileName],
    );
  }

  /// Stops listening, closes every response in progress, to mpv and to the
  /// phone, and the session's isolate.
  Future<void> stop() {
    _stops++;
    return _close();
  }

  Future<void> _close() async {
    final session = _session;
    _session = null;
    await session?.close();
  }
}

// What the session's isolate is given: the tokens travel in this message, and
// nowhere else. [toString] prints neither.
class _ProxyConfig {
  const _ProxyConfig({
    required this.phone,
    required this.fileId,
    required this.token,
    required this.fileName,
  });

  final PhoneEndpoint phone;
  final String fileId;
  final String token;
  final String fileName;

  @override
  String toString() => '_ProxyConfig($phone, $fileName)';
}

// The isolate's messages to the session.
const String _stoppedMessage = 'stopped';
const String _failedTag = 'failed';
// The session's message to the isolate.
const String _stopMessage = 'stop';

// One session's isolate, seen from the owner's.
//
// The messages: from the isolate `(SendPort control, int port)` once it
// listens, `('failed', reason)` if it could not, `'stopped'` when the phone
// stopped the playback, and `null` (`onExit`) when it is gone; to it,
// `'stop'`, after which it closes the server, the relays and the client and
// exits. A close that arrives before `ready` sends `'stop'` as soon as the
// control port comes; one that waits more than [_isolateExitTimeout] kills it.
class _ProxySession {
  _ProxySession({required this.onStoppedByPhone}) {
    _events.listen(_onEvent);
    // [open] awaits it; a failure or an exit before [open] gets there is not
    // an uncaught error.
    _ready.future.ignore();
  }

  final void Function() onStoppedByPhone;
  final ReceivePort _events = ReceivePort();
  final Completer<int> _ready = Completer();
  final Completer<void> _exited = Completer();
  Future<Isolate?>? _spawned;
  SendPort? _control;
  bool _closing = false;

  // The loopback port the isolate listens on.
  Future<int> open(_ProxyConfig config) async {
    final spawn = Isolate.spawn<(SendPort, _ProxyConfig)>(
      _serve,
      (_events.sendPort, config),
      onExit: _events.sendPort,
      // As on the UI isolate: an error escaping one relay does not take the
      // others down.
      errorsAreFatal: false,
      debugName: 'LanStreamProxy',
    );
    _spawned = spawn.then<Isolate?>((isolate) => isolate, onError: (_) => null);
    try {
      await spawn;
    } on Object {
      _events.close();
      rethrow;
    }
    final port = await _ready.future;
    if (_closing) {
      throw StateError('the stream proxy was stopped while starting');
    }
    return port;
  }

  void _onEvent(Object? message) {
    switch (message) {
      case (final SendPort control, final int port):
        _control = control;
        if (_closing) control.send(_stopMessage);
        _ready.complete(port);
      case (_failedTag, final String reason):
        _ready.completeError(StateError('the stream proxy failed: $reason'));
      case _stoppedMessage:
        if (!_closing) onStoppedByPhone();
      case null:
        if (!_ready.isCompleted) {
          _ready.completeError(StateError('the stream proxy exited'));
        }
        if (!_exited.isCompleted) _exited.complete();
        _events.close();
    }
  }

  Future<void> close() async {
    _closing = true;
    final isolate = await _spawned;
    if (isolate == null) {
      _events.close();
      return;
    }
    _control?.send(_stopMessage);
    await _exited.future.timeout(
      _isolateExitTimeout,
      onTimeout: () {
        isolate.kill(priority: Isolate.immediate);
        // As if it had exited: a start still waiting for `ready` fails.
        _onEvent(null);
      },
    );
  }
}

// The session's isolate: its own pinned client, its own server on the
// loopback, until `'stop'`.
//
// An error that escapes a relay (the relays catch their own) is dropped on
// purpose: this package has no logger, and its text could carry a request's
// path, the token in it. One relay failing does not stop the others, as on
// the UI isolate before.
void _serve((SendPort, _ProxyConfig) message) =>
    runZonedGuarded(() => _serveGuarded(message), (_, _) {});

Future<void> _serveGuarded((SendPort, _ProxyConfig) message) async {
  final (events, config) = message;
  final control = ReceivePort();
  final phone = config.phone;
  PinnedHttpClient? http;
  final _ProxyServer server;
  final int port;
  try {
    http = PinnedHttpClientFactory(
      connectionTimeout: phone.connectionTimeout,
    ).create(phone.pin);
    server = _ProxyServer(
      PhoneApiClient(
        http: http,
        host: phone.host,
        port: phone.port,
        token: phone.token,
      ),
      config.fileId,
      config.token,
      config.fileName,
      onStoppedByPhone: () => events.send(_stoppedMessage),
    );
    port = await server.start();
  } on Object catch (error) {
    http?.close();
    control.close();
    events.send((_failedTag, '$error'));
    return;
  }
  events.send((control.sendPort, port));
  await control.first;
  await server.stop();
  http.close();
  Isolate.exit();
}

// The proxy's server, inside the session's isolate.
class _ProxyServer {
  _ProxyServer(
    this._phone,
    this._fileId,
    this._token,
    this._fileName, {
    required this.onStoppedByPhone,
  });

  final PhoneApiClient _phone;
  final String _fileId;
  final String _token;
  final String _fileName;
  final void Function() onStoppedByPhone;
  HttpServer? _server;
  final Set<_Relay> _relays = {};

  // The port the system picked.
  Future<int> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    server.listen((request) => unawaited(_handle(request, server)));
    return server.port;
  }

  Future<void> stop() async {
    final server = _server;
    _server = null;
    for (final relay in _relays.toList()) {
      await relay.finish();
    }
    await server?.close(force: true);
  }

  Future<void> _handle(HttpRequest request, HttpServer server) async {
    // One response per connection, errors included: mpv opens a new
    // connection at every reload, and keeping one alive serves no purpose.
    final response = request.response..persistentConnection = false;
    try {
      final segments = request.uri.pathSegments;
      final authorized =
          segments.length == 2 &&
          constantTimeEquals(segments[0], _token) &&
          segments[1] == _fileName;
      if (!authorized) {
        response.statusCode = HttpStatus.notFound;
        await response.close();
        return;
      }
      if (request.method != 'GET' && request.method != 'HEAD') {
        response.statusCode = HttpStatus.methodNotAllowed;
        response.headers.set(HttpHeaders.allowHeader, 'GET, HEAD');
        await response.close();
        return;
      }
      final ranges = request.headers[HttpHeaders.rangeHeader] ?? const [];
      if (!ranges.every(_isAscii)) {
        // `dart:io`'s `HttpClient` does not write a header value with bytes
        // beyond ASCII, so such a line cannot be relayed as it is. mpv sends
        // none; whoever does gets a refusal, without bothering the phone.
        response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        await response.close();
        return;
      }
      final HttpClientResponse upstream;
      try {
        upstream = await _phone.openContent(
          _fileId,
          method: request.method,
          ranges: ranges,
        );
      } on LanException {
        // The phone is not there, or not ours: mpv sees an error and reports
        // it; why is found out by whoever reloads the list.
        response.statusCode = HttpStatus.badGateway;
        await response.close();
        return;
      }
      // A `409` carries a small envelope: it is read whole, to know whether it
      // is `playback_stopped`, and then goes to mpv all the same. Only the
      // `409`: mpv handles the other errors, and a content body is not held
      // back. A body past [_conflictBodyCap] is not an envelope: it sets
      // nothing, and mpv gets the `409` without a body.
      List<int>? conflictBody;
      if (upstream.statusCode == HttpStatus.conflict) {
        final body = await _readCapped(upstream, _conflictBodyCap);
        conflictBody = body ?? const [];
        if (body != null &&
            lanErrorFromResponse(upstream.statusCode, body)
                is LanPlaybackStoppedException) {
          _markStopped(server);
        }
      }
      response.statusCode = upstream.statusCode;
      upstream.headers.forEach((name, values) {
        if (_hopByHop.contains(name.toLowerCase())) return;
        for (final value in values) {
          response.headers.add(name, value, preserveHeaderCase: true);
        }
      });
      if (conflictBody != null) {
        response.contentLength = conflictBody.length;
        if (request.method == 'GET') response.add(conflictBody);
        await response.close();
        return;
      }
      response.contentLength = upstream.contentLength;
      if (_server != server) {
        await _discard(upstream);
        response.statusCode = HttpStatus.serviceUnavailable;
        await response.close();
        return;
      }
      final socket = await response.detachSocket();
      final relay = _Relay(
        socket,
        upstream,
        _relays,
        // A `HEAD` has no body: it cannot end early.
        onShortBody: request.method == 'GET'
            ? () => unawaited(_probe(server))
            : null,
      );
      if (_server != server) {
        await relay.finish();
        return;
      }
      relay.run();
    } on Object {
      try {
        await response.close();
      } on Object {
        // Already closed.
      }
    }
  }

  // A stream ended before its `Content-Length`: the phone closes the open
  // streams when the playback is stopped, and only then refuses new requests
  // — which mpv, with up to 32 MiB buffered, may need only much later. One
  // probe per short stream, never in a loop. A `HEAD` carries no envelope: the
  // status decides, and in §10 `409` is only `playback_stopped`.
  Future<void> _probe(HttpServer server) async {
    if (_server != server) return;
    try {
      final probe = await _phone.openContent(_fileId, method: 'HEAD');
      await _discard(probe);
      if (probe.statusCode == HttpStatus.conflict) _markStopped(server);
    } on LanException {
      // The phone does not answer: nothing to say, mpv finds out on its own.
    }
  }

  // Null if [body] exceeds [cap]: leaving the loop cancels the subscription,
  // and with it the phone's response.
  static Future<List<int>?> _readCapped(Stream<List<int>> body, int cap) async {
    final all = <int>[];
    await for (final chunk in body) {
      all.addAll(chunk);
      if (all.length > cap) return null;
    }
    return all;
  }

  // Only for the current session: a response arriving after [stop] does not
  // speak for the next one.
  void _markStopped(HttpServer server) {
    if (_server == server) onStoppedByPhone();
  }
}

// A phone response going to mpv, on the socket detached from `HttpServer`.
//
// Detached, as in the preview server: while a response is in progress
// `dart:io`'s server stops reading the connection, and mpv's close would never
// be seen. Listening to the socket, it arrives, and closes the phone's
// response.
class _Relay {
  _Relay(this._socket, this._upstream, this._registry, {this.onShortBody}) {
    _registry.add(this);
  }

  final Socket _socket;
  final HttpClientResponse _upstream;
  final Set<_Relay> _registry;

  /// Called once if the phone closes the body before its `Content-Length`,
  /// and not because we closed it.
  final void Function()? onShortBody;
  int _received = 0;
  StreamSubscription<List<int>>? _downstream;
  StreamSubscription<List<int>>? _body;
  StreamController<List<int>>? _relayed;
  bool _finished = false;

  void run() {
    _downstream = _socket.listen(
      (_) {},
      onDone: () => unawaited(finish()),
      onError: (Object _) => unawaited(finish()),
      cancelOnError: true,
    );
    // The phone's bytes go to mpv through `addStream`, which pauses the body
    // only when the loopback socket does not take them: reading goes at the
    // viewer's pace. A pause and a flush per chunk instead cost extra trips
    // through the event loop for each of `dart:io`'s TLS chunks (under 8 KiB,
    // ~3 KiB on average): on the TV the relay moved ~1.3 MB/s that way, and
    // ~1.5 with the spinner up and ~2.2 playing this way (2026-12-06).
    final relayed = _relayed = StreamController<List<int>>(sync: true);
    final body = _upstream.listen(null, cancelOnError: true);
    _body = body;
    relayed
      ..onPause = body.pause
      ..onResume = body.resume;
    body
      ..onData((chunk) {
        _received += chunk.length;
        relayed.add(chunk);
      })
      ..onDone(() {
        _checkShort();
        unawaited(relayed.close());
      })
      ..onError((Object _) {
        _checkShort();
        unawaited(finish());
      });
    _socket
        .addStream(relayed.stream)
        .then((_) => _end(), onError: (Object _) => finish());
  }

  // After [finish] we closed the body ourselves (mpv left, or the stop): it
  // is not the phone that stopped.
  void _checkShort() {
    final expected = _upstream.contentLength;
    if (!_finished && expected >= 0 && _received < expected) {
      onShortBody?.call();
    }
  }

  // The body is over: deliver what is left, then close.
  Future<void> _end() async {
    try {
      await _socket.flush();
    } on Object {
      // mpv left in the meantime.
    }
    await finish();
  }

  Future<void> finish() async {
    if (_finished) return;
    _finished = true;
    _registry.remove(this);
    await _downstream?.cancel();
    final body = _body;
    if (body != null) {
      await body.cancel();
    } else {
      await _discard(_upstream);
    }
    // Detached and destroyed, not just abandoned: the phone must see the
    // connection close and free its slot among the streams (§10).
    try {
      (await _upstream.detachSocket()).destroy();
    } on Object {
      // Already closed.
    }
    _socket.destroy();
    // A body still open: `addStream` ends with it.
    unawaited(_relayed?.close());
  }
}

bool _isAscii(String value) => value.codeUnits.every(
  (unit) => unit == 0x09 || (unit >= 0x20 && unit < 0x7F),
);

Future<void> _discard(HttpClientResponse response) async {
  try {
    (await response.detachSocket()).destroy();
  } on Object {
    // Already closed.
  }
}
