import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../pairing_crypto.dart';
import 'lan_server_decisions.dart';
import 'lan_server_protocol.dart';

/// What the server asks of whoever holds the state: clients, pending pairing,
/// files, streams. The Dart twin of the Kotlin `LanBackend`.
abstract interface class LanServerBackend {
  List<LanClientRecord> clients();

  /// Decides the claim and, if accepted, issues the token: in one step, on
  /// the side that holds the pending pairing (across isolates, so a future).
  Future<LanClaimReply> claim(String? body);

  void revoke(String clientId);

  /// The whole list, rebuilt: it is also the index of the ids.
  List<LanServedFile> listFiles();

  /// An id from the index, rebuilt if missing. Never a name or a path from
  /// the request.
  LanServedFile? fileOf(String id);

  /// The streams, in the order they change. [source] tells a server already
  /// closed from the current one.
  void onStreamsChanged(LanRelayServer source, List<LanStreamFact> streams);

  /// False for a client whose playback the phone stopped.
  bool contentAllowed(String clientId);

  /// The client asked for the list: its block goes away.
  void onFilesListed(String clientId);
}

sealed class LanClaimReply {
  const LanClaimReply();
}

class LanClaimFailed extends LanClaimReply {
  const LanClaimFailed(this.code);
  final String code;
}

class LanClaimIssued extends LanClaimReply {
  const LanClaimIssued({required this.token, required this.clientId});
  final String token;
  final String clientId;
}

/// A file the server may send: its list entry and where it is on disk.
class LanServedFile {
  const LanServedFile({required this.entry, required this.path});
  final LanFileEntry entry;
  final String path;
}

/// A relay secret: 128 random bits, 32 lowercase hex.
String newRelaySecret(Random random) =>
    hexOf([for (var i = 0; i < 16; i++) random.nextInt(256)]);

/// The first line every relayed connection opens with: the native front's
/// proof that it is the front (the loopback is reachable by every app on the
/// device) and the peer's address, which the per-address limit needs.
const String lanRelayPreamblePrefix = 'AMULE-LAN-RELAY ';
const int _maxPreambleBytes = 128;

/// The front writes the first line as soon as it opens the connection: a
/// connection silent for longer is not the front's, and must not hold one of
/// the slots kept for those waiting for their line.
const Duration lanRelayPreambleDeadline = Duration(seconds: 2);

/// The loopback half of the iPhone's server (docs/plans/ios.md, phase 6):
/// the native front terminates TLS 1.3 on the Wi-Fi and relays each
/// connection here, byte for byte, after a first line with [secret] and the
/// peer's address. HTTP/1.1 written by hand, as the Kotlin
/// `AmuleLanServer`: the decisions are in lan_server_protocol.dart and
/// lan_server_decisions.dart.
///
/// Bound on `InternetAddress.loopbackIPv4` only, on a port the system
/// chooses: a connection without the secret is closed without a word.
class LanRelayServer {
  LanRelayServer._(this._server, this.secret, this._backend, this._nowMs);

  /// Binds a new server with [secret], or a new 128-bit one. [nowMs] is a
  /// monotonic clock, for the stalled-write watchdog.
  static Future<LanRelayServer> bind(
    LanServerBackend backend, {
    String? secret,
    int Function()? nowMs,
    Random? random,
  }) async {
    secret ??= newRelaySecret(random ?? Random.secure());
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final clock = Stopwatch()..start();
    final relay = LanRelayServer._(
      server,
      secret,
      backend,
      nowMs ?? () => clock.elapsedMilliseconds,
    );
    relay._start();
    return relay;
  }

  final ServerSocket _server;

  /// What the front sends first: 32 lowercase hex.
  final String secret;
  final LanServerBackend _backend;
  final int Function() _nowMs;

  final List<_Connection> _connections = [];
  final List<_Stream> _streams = [];
  int _awaitingPreamble = 0;
  Timer? _watchdog;
  bool _closed = false;

  int get port => _server.port;

  void _start() {
    _watchdog = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _closeStalledStreams(),
    );
    _server.listen(
      (socket) => unawaited(_accept(socket)),
      onError: (Object _) {},
    );
  }

  /// Closes the port and every connection.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _watchdog?.cancel();
    await _server.close();
    for (final connection in List.of(_connections)) {
      connection.socket.destroy();
    }
  }

  /// A revoked or stopped client: its connections close at once.
  void closeClient(String clientId) {
    for (final connection in List.of(_connections)) {
      if (connection.clientId == clientId) connection.socket.destroy();
    }
  }

  Future<void> _accept(Socket socket) async {
    // The front opens one connection per client connection, right after the
    // handshake: more than a few waiting for their first line is not it.
    if (_closed || _awaitingPreamble >= lanMaxAuthenticated) {
      socket.destroy();
      return;
    }
    final reader = _Reader(socket);
    _awaitingPreamble++;
    final deadline = Timer(lanHandshakeAndHead, socket.destroy);
    final preambleDeadline = Timer(lanRelayPreambleDeadline, socket.destroy);
    String? address;
    try {
      address = await _readPreamble(reader);
    } finally {
      preambleDeadline.cancel();
      _awaitingPreamble--;
    }
    if (address == null || _closed) {
      deadline.cancel();
      socket.destroy();
      await reader.cancel();
      return;
    }
    final connection = _Connection(socket, reader, address);
    final unauthenticated = _connections.where((c) => c.clientId == null);
    if (!admitUnauthenticated(
      total: unauthenticated.length,
      fromSameAddress: unauthenticated
          .where((c) => c.address == address)
          .length,
    )) {
      deadline.cancel();
      socket.destroy();
      await reader.cancel();
      return;
    }
    _connections.add(connection);
    try {
      await _serve(connection, deadline);
    } finally {
      _connections.remove(connection);
      socket.destroy();
      await reader.cancel();
    }
  }

  // The peer's address if the line is the front's, null otherwise.
  Future<String?> _readPreamble(_Reader reader) async {
    final line = await reader.readLine(_maxPreambleBytes);
    if (line == null || !line.startsWith(lanRelayPreamblePrefix)) return null;
    final parts = line.substring(lanRelayPreamblePrefix.length).split(' ');
    if (parts.length != 2 || !constantTimeEquals(parts[0], secret)) {
      return null;
    }
    return parseIpv4(parts[1]) == null ? null : parts[1];
  }

  Future<void> _serve(_Connection connection, Timer firstDeadline) async {
    final reader = connection.reader;
    var deadline = firstDeadline;
    var first = true;
    LanRequestHead? pending;
    try {
      while (!_closed) {
        if (!first) {
          // Between two requests: an idle authenticated client may wait 30 s.
          if (!await reader.waitForData(lanIdleKeepAlive)) return;
          deadline = Timer(lanHandshakeAndHead, connection.socket.destroy);
        }
        first = false;
        pending = null;
        connection.started = false;
        final read = await _readHead(reader);
        if (read == null) return;
        final head = switch (read) {
          _HeadMalformed() => null,
          _HeadOk(:final head) => head,
        };
        if (head == null) {
          await _sendError(
            connection,
            'bad_request',
            headOnly: false,
            close: true,
          );
          return;
        }
        pending = head;
        String? body;
        switch (lanBodyLengthOf(head)) {
          case LanBodyInvalid():
            await _sendError(
              connection,
              'bad_request',
              headOnly: head.method == 'HEAD',
              close: true,
            );
            return;
          case LanBodyNone():
            body = null;
          case LanBodyExactly(:final bytes):
            final read = await reader.readExact(bytes);
            if (read == null) return;
            body = utf8.decode(read, allowMalformed: true);
        }
        deadline.cancel();
        if (!await _handle(connection, head, body)) return;
      }
    } on SocketException {
      // A client gone, a timeout: nothing to say.
    } on Object {
      // Never a crash of the isolate for one request: a 500 if nothing of the
      // response went out, then the close.
      if (lanInternalErrorWanted(
        requestRead: pending != null,
        responseStarted: connection.started,
      )) {
        try {
          await _sendError(
            connection,
            'internal_error',
            headOnly: pending?.method == 'HEAD',
            close: true,
          );
        } on Object {
          // The client is gone as well.
        }
      }
    } finally {
      deadline.cancel();
    }
  }

  // §10: request line at most 2 KiB, headers 8 KiB and 50 lines. Null: the
  // connection closed before a byte.
  Future<_HeadRead?> _readHead(_Reader reader) async {
    if (!await reader.waitForData(null)) return null;
    final requestLine = await reader.readLine(maxRequestLineBytes);
    if (requestLine == null) return const _HeadMalformed();
    final parsed = parseRequestLine(requestLine);
    if (parsed == null) return const _HeadMalformed();
    final headers = <(String, String)>[];
    var headerBytes = 0;
    while (true) {
      final line = await reader.readLine(maxHeaderBytes - headerBytes);
      if (line == null) return const _HeadMalformed();
      if (line.isEmpty) break;
      headerBytes += line.length + 2;
      if (headers.length >= maxHeaderLines) return const _HeadMalformed();
      final header = parseHeaderLine(line);
      if (header == null) return const _HeadMalformed();
      headers.add(header);
    }
    return _HeadOk(
      LanRequestHead(
        method: parsed.method,
        target: parsed.target,
        version: parsed.version,
        headers: headers,
      ),
    );
  }

  // False if the connection must close after this response.
  Future<bool> _handle(
    _Connection connection,
    LanRequestHead head,
    String? body,
  ) async {
    final headOnly = head.method == 'HEAD';
    final route = routeLanRequest(
      method: head.method,
      target: head.target,
      authorization: head.values('Authorization'),
      clients: _backend.clients(),
    );
    final client = switch (route) {
      LanRouteInfo(:final client) ||
      LanRouteDeleteSelf(:final client) ||
      LanRouteListFiles(:final client) ||
      LanRouteContent(:final client) => client,
      _ => null,
    };
    // A connection that cannot authenticate (the budget full, or a second
    // client's token) closes without a response: §10.
    if (client != null && !_authenticate(connection, client.id)) return false;
    final keepAlive = lanKeepsConnection(
      requestWantsClose: lanRequestWantsClose(head),
      authenticated: connection.clientId != null,
    );
    switch (route) {
      case LanRouteFail(:final code, :final allow):
        await _sendError(
          connection,
          code,
          headOnly: headOnly,
          close: !keepAlive,
          allow: allow,
        );
      case LanRouteClaim():
        switch (await _backend.claim(body)) {
          case LanClaimFailed(:final code):
            await _sendError(
              connection,
              code,
              headOnly: headOnly,
              close: !keepAlive,
            );
          case LanClaimIssued(:final token, :final clientId):
            await _sendJson(
              connection,
              200,
              lanClaimResponseJson(token: token, clientId: clientId),
              headOnly: headOnly,
              close: !keepAlive,
            );
        }
      case LanRouteInfo(:final client):
        await _sendJson(
          connection,
          200,
          lanInfoJson(client),
          headOnly: headOnly,
          close: !keepAlive,
        );
      case LanRouteDeleteSelf(:final client):
        // The response first: the revocation closes the client's
        // connections, this one included.
        await _write(
          connection,
          _headBytes(204, const [
            ('Content-Length', '0'),
            ('Connection', 'close'),
          ]),
        );
        _backend.revoke(client.id);
        return false;
      case LanRouteListFiles(:final client):
        // Before the response: whoever reopens asks for the content at once,
        // and must find it unblocked.
        _backend.onFilesListed(client.id);
        final files = [for (final file in _backend.listFiles()) file.entry];
        await _sendJson(
          connection,
          200,
          lanFilesJson(files),
          headOnly: headOnly,
          close: !keepAlive,
        );
      case LanRouteContent():
        return _serveContent(connection, route, head, keepAlive);
    }
    return keepAlive;
  }

  // The first authenticated request moves the connection from the small
  // budget to the clients' one.
  bool _authenticate(_Connection connection, String clientId) {
    if (connection.clientId == clientId) return true;
    if (connection.clientId != null) return false;
    final authenticated = _connections.where((c) => c.clientId != null).length;
    if (!admitAuthenticated(authenticated)) return false;
    connection.clientId = clientId;
    return true;
  }

  Future<bool> _serveContent(
    _Connection connection,
    LanRouteContent route,
    LanRequestHead head,
    bool keepAlive,
  ) async {
    // GET and HEAD: the client's probe after a truncated stream must also
    // learn why.
    if (!_backend.contentAllowed(route.client.id)) {
      await _sendError(
        connection,
        'playback_stopped',
        headOnly: route.head,
        close: !keepAlive,
      );
      return keepAlive;
    }
    final found = _backend.fileOf(route.fileId);
    if (found == null) {
      await _sendError(
        connection,
        'file_not_found',
        headOnly: route.head,
        close: !keepAlive,
      );
      return keepAlive;
    }
    final size = found.entry.source.sizeBytes;
    final range = decideLanRange(head.values('Range'), size);
    if (range == null) {
      await _sendError(
        connection,
        'range_not_satisfiable',
        headOnly: route.head,
        close: !keepAlive,
        extra: [('Content-Range', 'bytes */$size')],
      );
      return keepAlive;
    }
    final RandomAccessFile source;
    try {
      source = await File(found.path).open();
    } on FileSystemException {
      await _sendError(
        connection,
        'file_unavailable',
        headOnly: route.head,
        close: !keepAlive,
      );
      return keepAlive;
    }
    _Stream? stream;
    try {
      if (!route.head) {
        stream = _admit(connection, route.client.id, route.fileId);
        if (stream == null) {
          await _sendError(
            connection,
            'too_many_streams',
            headOnly: false,
            close: !keepAlive,
            extra: const [('Retry-After', '1')],
          );
          return keepAlive;
        }
      }
      await _write(
        connection,
        _headBytes(range.partial ? 206 : 200, [
          ('Content-Type', found.entry.media.mimeType),
          ('Content-Length', '${range.end - range.start + 1}'),
          ('Accept-Ranges', 'bytes'),
          ('Cache-Control', 'no-store'),
          ('Connection', 'close'),
          if (range.partial)
            ('Content-Range', 'bytes ${range.start}-${range.end}/$size'),
        ]),
      );
      if (stream != null) {
        await _copyRange(source, range.start, range.end, connection, stream);
      }
    } finally {
      if (stream != null) _release(stream);
      await source.close();
    }
    return false;
  }

  // Null with four streams already; a third from the same client closes its
  // oldest.
  _Stream? _admit(_Connection connection, String clientId, String fileId) {
    final ofClient = _streams.where((s) => s.clientId == clientId).toList();
    _Stream? oldest;
    switch (admitStream(ofClient: ofClient.length, total: _streams.length)) {
      case StreamAdmission.tooMany:
        return null;
      case StreamAdmission.admit:
        break;
      case StreamAdmission.admitClosingOldest:
        oldest = ofClient.first;
        _streams.remove(oldest);
    }
    final stream = _Stream(connection, clientId, fileId);
    _streams.add(stream);
    _backend.onStreamsChanged(this, _streamFacts());
    oldest?.connection.socket.destroy();
    return stream;
  }

  void _release(_Stream stream) {
    if (!_streams.remove(stream)) return;
    _backend.onStreamsChanged(this, _streamFacts());
  }

  List<LanStreamFact> _streamFacts() => [
    for (final stream in _streams)
      (clientId: stream.clientId, fileId: stream.fileId),
  ];

  Future<void> _copyRange(
    RandomAccessFile source,
    int start,
    int end,
    _Connection connection,
    _Stream stream,
  ) async {
    await source.setPosition(start);
    var remaining = end - start + 1;
    while (remaining > 0 && !_closed) {
      final chunk = await source.read(
        remaining < _copyChunkBytes ? remaining : _copyChunkBytes,
      );
      // The file was truncated underneath: the headers are out, so close.
      if (chunk.isEmpty) return;
      // A stalled write is «no byte accepted for 60 s»: the flush waits for
      // the front, which reads again only after the client took the bytes.
      stream.writingSinceMs = _nowMs();
      await _write(connection, chunk);
      stream.writingSinceMs = null;
      remaining -= chunk.length;
    }
  }

  void _closeStalledStreams() {
    final now = _nowMs();
    for (final stream in List.of(_streams)) {
      if (writeStalled(writingSinceMs: stream.writingSinceMs, nowMs: now)) {
        stream.connection.socket.destroy();
      }
    }
  }

  Future<void> _sendError(
    _Connection connection,
    String code, {
    required bool headOnly,
    required bool close,
    String? allow,
    List<(String, String)> extra = const [],
  }) => _sendJson(
    connection,
    lanErrorStatus(code),
    lanErrorJson(code),
    headOnly: headOnly,
    close: close,
    extra: [
      if (code == 'unauthorized') ('WWW-Authenticate', 'Bearer'),
      if (allow != null) ('Allow', allow),
      ...extra,
    ],
  );

  Future<void> _sendJson(
    _Connection connection,
    int status,
    String json, {
    required bool headOnly,
    required bool close,
    List<(String, String)> extra = const [],
  }) async {
    final body = utf8.encode(json);
    final head = _headBytes(status, [
      ...extra,
      ('Content-Type', 'application/json; charset=utf-8'),
      ('Content-Length', '${body.length}'),
      ('Connection', close ? 'close' : 'keep-alive'),
    ]);
    await _write(connection, headOnly ? head : [...head, ...body]);
  }

  Future<void> _write(_Connection connection, List<int> bytes) async {
    connection.started = true;
    connection.socket.add(bytes);
    await connection.socket.flush();
  }

  static List<int> _headBytes(int status, List<(String, String)> headers) {
    final text = StringBuffer('HTTP/1.1 $status ${_reasons[status]}\r\n');
    for (final (name, value) in headers) {
      text.write('$name: $value\r\n');
    }
    text.write('\r\n');
    return latin1.encode(text.toString());
  }

  static const int _copyChunkBytes = 64 * 1024;

  static const Map<int, String> _reasons = {
    200: 'OK',
    204: 'No Content',
    206: 'Partial Content',
    400: 'Bad Request',
    401: 'Unauthorized',
    403: 'Forbidden',
    404: 'Not Found',
    405: 'Method Not Allowed',
    409: 'Conflict',
    416: 'Range Not Satisfiable',
    500: 'Internal Server Error',
    503: 'Service Unavailable',
  };
}

class _Connection {
  _Connection(this.socket, this.reader, this.address);
  final Socket socket;
  final _Reader reader;
  final String address;
  String? clientId;

  /// A byte of the current response is out: a `500` after it would be read
  /// as part of that response.
  bool started = false;
}

class _Stream {
  _Stream(this.connection, this.clientId, this.fileId);
  final _Connection connection;
  final String clientId;
  final String fileId;
  int? writingSinceMs;
}

sealed class _HeadRead {
  const _HeadRead();
}

class _HeadMalformed extends _HeadRead {
  const _HeadMalformed();
}

class _HeadOk extends _HeadRead {
  const _HeadOk(this.head);
  final LanRequestHead head;
}

/// A socket read as lines and exact lengths, with what was read past them
/// kept for the next call.
class _Reader {
  _Reader(Socket socket) : _chunks = StreamIterator(socket);

  final StreamIterator<Uint8List> _chunks;
  List<int> _buffer = const [];
  bool _done = false;

  Future<bool> _fill() async {
    if (_done) return false;
    try {
      if (await _chunks.moveNext()) {
        _buffer = [..._buffer, ..._chunks.current];
        return true;
      }
    } on SocketException {
      // Reset or destroyed: the end of the stream.
    }
    _done = true;
    return false;
  }

  /// True when a byte is there; false at the end, or after [timeout].
  Future<bool> waitForData(Duration? timeout) async {
    if (_buffer.isNotEmpty) return true;
    final filled = timeout == null
        ? _fill()
        : _fill().timeout(timeout, onTimeout: () => false);
    return filled;
  }

  /// The line up to LF (a CR before it dropped), as ISO-8859-1; null past
  /// [limit] bytes or at the end of the stream.
  Future<String?> readLine(int limit) async {
    while (true) {
      final newline = _buffer.indexOf(0x0A);
      if (newline >= 0) {
        if (newline > limit) return null;
        var end = newline;
        if (end > 0 && _buffer[end - 1] == 0x0D) end--;
        final line = latin1.decode(_buffer.sublist(0, end));
        _buffer = _buffer.sublist(newline + 1);
        return line;
      }
      if (_buffer.length > limit) return null;
      if (!await _fill()) return null;
    }
  }

  /// Exactly [length] bytes; null if the stream ends first.
  Future<List<int>?> readExact(int length) async {
    while (_buffer.length < length) {
      if (!await _fill()) return null;
    }
    final bytes = _buffer.sublist(0, length);
    _buffer = _buffer.sublist(length);
    return bytes;
  }

  Future<void> cancel() => _chunks.cancel();
}
