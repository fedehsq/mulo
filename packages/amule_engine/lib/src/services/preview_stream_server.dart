import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../repositories/preview_file_repository.dart';

/// What the server serves: a file that arrives in pieces.
abstract interface class PreviewSource {
  int get sizeBytes;

  /// True if the byte at [offset] is already on disk.
  bool isAvailable(int offset);

  /// Where the available range containing [offset] ends (exclusive).
  int availableEnd(int offset);

  /// Completes when the byte at [offset] arrives. Fails if [cancel] completes
  /// first (the player went away) or if the session closes.
  Future<void> waitFor(int offset, {required Future<void> cancel});

  /// The file, opened for one request: the path is resolved now.
  Future<PreviewFileReader> openReader();
}

/// What to do with a request's `Range` header.
sealed class RangeDecision {
  const RangeDecision();
}

/// Serve bytes `[start, end]` (inclusive). [partial]: with a `206`.
final class ServeRange extends RangeDecision {
  const ServeRange(this.start, this.end, {required this.partial});

  final int start;
  final int end;
  final bool partial;
}

/// Answer `416`.
final class RejectRange extends RangeDecision {
  const RejectRange();
}

/// Decides how to answer [rangeHeader] on a file of [sizeBytes].
///
/// A request that **starts** in a missing range gets a `416` at once: that is
/// how the player gives up on an AVI's `idx1` index or an MP4's tail and
/// starts with what is there, instead of hanging. One that starts in a
/// present range is served, and if it later runs into a gap it is held open
/// (see [PreviewStreamServer]).
///
/// Without `Range` everything is served with a `200`; a `Range` that is not a
/// single byte range (several ranges, another unit) is a `416`: no
/// `multipart/byteranges`, which no player asks for.
RangeDecision decideRange(
  String? rangeHeader,
  int sizeBytes,
  bool Function(int offset) isAvailable,
) {
  if (sizeBytes <= 0) return const RejectRange();
  final int start;
  final int end;
  if (rangeHeader == null) {
    start = 0;
    end = sizeBytes - 1;
  } else {
    final match = RegExp(
      r'^\s*bytes\s*=\s*(\d*)\s*-\s*(\d*)\s*$',
    ).firstMatch(rangeHeader);
    if (match == null) return const RejectRange();
    final first = match.group(1)!;
    final last = match.group(2)!;
    if (first.isEmpty && last.isEmpty) return const RejectRange();
    if (first.isEmpty) {
      // `bytes=-n`: the last n bytes.
      final suffix = int.tryParse(last);
      if (suffix == null || suffix == 0) return const RejectRange();
      start = max(0, sizeBytes - suffix);
      end = sizeBytes - 1;
    } else {
      final from = int.tryParse(first);
      final to = last.isEmpty ? sizeBytes - 1 : int.tryParse(last);
      if (from == null || to == null || to < from) return const RejectRange();
      start = from;
      end = min(to, sizeBytes - 1);
    }
  }
  if (start >= sizeBytes || !isAvailable(start)) return const RejectRange();
  return ServeRange(start, end, partial: rangeHeader != null);
}

/// Compares [given] with [expected] in a time that does not depend on where
/// they differ: the token cannot be guessed one character at a time.
bool tokensMatch(String given, String expected) {
  if (given.length != expected.length) return false;
  var difference = 0;
  for (var i = 0; i < given.length; i++) {
    difference |= given.codeUnitAt(i) ^ expected.codeUnitAt(i);
  }
  return difference == 0;
}

// How much is read and written at a time.
const int _chunkBytes = 64 * 1024;

// 128 bits: a token another app on the phone cannot guess.
const int _tokenBytes = 16;

/// The loopback HTTP server the player reads an arriving file from.
///
/// It listens only while a preview session is open, on `127.0.0.1` and a port
/// chosen by the system. Any app can talk on a phone's loopback: that is why
/// the path carries a random 128-bit token, compared in constant time, and
/// the server serves one file only, the session's — no path comes from the
/// request.
///
/// When a response reaches a missing range the connection stays open until
/// the range arrives: closing it makes the player retry five times and then
/// stop. No timeout on our side (the player has its own); when the player
/// closes, the wait is cancelled.
class PreviewStreamServer {
  PreviewStreamServer({Random? random}) : _random = random ?? Random.secure();

  final Random _random;
  HttpServer? _server;

  // The sockets detached from `HttpServer` (see [_sendBody]): its `close` no
  // longer knows them, and a long response kept reading the file and writing
  // to the player even after the session closed.
  final Set<Socket> _detached = {};

  /// Starts listening for [source]. [extension] (`mkv`, `mp4`...) goes into
  /// the path's name: some demuxers look at it to pick the format.
  Future<Uri> start(PreviewSource source, {required String extension}) async {
    await stop();
    final token = [
      for (var i = 0; i < _tokenBytes; i++)
        _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
    final fileName = 'media.$extension';
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    server.listen(
      (request) => unawaited(_handle(request, source, token, fileName)),
    );
    return Uri(
      scheme: 'http',
      host: InternetAddress.loopbackIPv4.address,
      port: server.port,
      pathSegments: [token, fileName],
    );
  }

  /// Stops listening and closes the open connections, detached ones included.
  Future<void> stop() async {
    final server = _server;
    _server = null;
    for (final socket in _detached.toList()) {
      socket.destroy();
    }
    _detached.clear();
    await server?.close(force: true);
  }

  Future<void> _handle(
    HttpRequest request,
    PreviewSource source,
    String token,
    String fileName,
  ) async {
    final response = request.response;
    try {
      final segments = request.uri.pathSegments;
      final authorized =
          segments.length == 2 &&
          tokensMatch(segments[0], token) &&
          segments[1] == fileName;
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
      final size = source.sizeBytes;
      final decision = decideRange(
        request.headers.value(HttpHeaders.rangeHeader),
        size,
        source.isAvailable,
      );
      response.headers
        ..set(HttpHeaders.acceptRangesHeader, 'bytes')
        ..contentType = ContentType.binary
        // One response per connection: the socket is closed at the end.
        ..persistentConnection = false;
      switch (decision) {
        case RejectRange():
          response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
          response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$size');
          await response.close();
        case ServeRange(:final start, :final end, :final partial):
          response.statusCode = partial
              ? HttpStatus.partialContent
              : HttpStatus.ok;
          response.contentLength = end - start + 1;
          if (partial) {
            response.headers.set(
              HttpHeaders.contentRangeHeader,
              'bytes $start-$end/$size',
            );
          }
          if (request.method == 'HEAD') {
            await response.close();
            return;
          }
          await _sendBody(response, source, start, end);
      }
    } on Object {
      // The player went away, or the file can no longer be read: there is
      // no one to tell, and the session stays open for the next request.
      try {
        await response.close();
      } on Object {
        // Already closed.
      }
    }
  }

  /// The body, in chunks, on the socket detached from `HttpServer`.
  ///
  /// Detached because `dart:io`'s server stops reading the connection while a
  /// response is in progress: a player that closes while held waiting would
  /// never be seen, and the wait would last forever. Listening on the socket,
  /// the close arrives and cancels the wait.
  Future<void> _sendBody(
    HttpResponse response,
    PreviewSource source,
    int start,
    int end,
  ) async {
    final server = _server;
    final socket = await response.detachSocket();
    // A [stop] that arrived while detaching has already emptied [_detached]:
    // added afterwards, the socket would stay open with the server stopped.
    if (server == null || !identical(_server, server)) {
      socket.destroy();
      return;
    }
    _detached.add(socket);
    final gone = Completer<void>();
    final subscription = socket.listen(
      (_) {},
      onDone: () {
        if (!gone.isCompleted) gone.complete();
      },
      onError: (Object _) {
        if (!gone.isCompleted) gone.complete();
      },
      cancelOnError: true,
    );
    PreviewFileReader? reader;
    try {
      reader = await source.openReader();
      var offset = start;
      while (offset <= end && !gone.isCompleted) {
        if (!source.isAvailable(offset)) {
          await source.waitFor(offset, cancel: gone.future);
          continue;
        }
        final length = min(
          _chunkBytes,
          min(end + 1, source.availableEnd(offset)) - offset,
        );
        final Uint8List bytes = await reader.read(offset, length);
        if (bytes.isEmpty) break;
        socket.add(bytes);
        await socket.flush();
        offset += bytes.length;
      }
    } finally {
      await reader?.close();
      await subscription.cancel();
      _detached.remove(socket);
      socket.destroy();
    }
  }
}
