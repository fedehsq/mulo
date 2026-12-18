import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// A fake HTTP adapter: it replaces the transport and keeps the rest of the
/// Dio chain real, the deserialization of the generated DTOs included.
///
/// It is the right seam for repositories: serialization is part of what can
/// break, so the generated client has to stay the real one.
class FakeTransport implements HttpClientAdapter {
  FakeTransport(this._handler);

  /// Always answers with the same JSON body.
  factory FakeTransport.json(Object? body, {int statusCode = 200}) =>
      FakeTransport((_) => FakeResponse(body: body, statusCode: statusCode));

  final FakeResponse Function(RequestOptions options) _handler;

  /// The requests received, in order: this is how a test checks what really
  /// went on the wire.
  final List<RequestOptions> requests = [];

  /// The request bodies, decoded from the bytes actually sent.
  ///
  /// Not from `RequestOptions.data`: that still holds the object graph, and
  /// `jsonEncode` calls `toJson()` only later. Asserting on the object rather
  /// than on the bytes would let through a DTO that does not serialize.
  final List<Object?> requestBodies = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (requestStream != null) {
      final bytes = <int>[];
      await for (final chunk in requestStream) {
        bytes.addAll(chunk);
      }
      final body = utf8.decode(bytes);
      // Not everything a client sends is JSON: an upload endpoint wants a
      // multipart. The raw body beats an exception inside the fake transport,
      // which would hide what was sent.
      requestBodies.add(
        body.trimLeft().startsWith(RegExp(r'[{\[]')) ? jsonDecode(body) : body,
      );
    }
    final response = _handler(options);
    final failure = response.error;
    if (failure != null) {
      // Rethrown with the **real** options, not the factory's placeholder
      // ones: Dio does the same, and whoever reads the error — a log, an
      // exception translator — needs to know which request failed.
      throw DioException(
        requestOptions: options,
        type: failure.type,
        error: failure.error,
        message: failure.message,
      );
    }
    final chunks = response.chunks;
    if (chunks != null) {
      // Separate chunks, like a socket's: that is how an SSE stream is tested,
      // because chunks do not respect character boundaries.
      return ResponseBody(
        Stream.fromIterable(chunks.map(Uint8List.fromList)),
        response.statusCode,
        headers: {
          Headers.contentTypeHeader: ['text/event-stream'],
        },
      );
    }
    final raw = response.rawBytes;
    if (raw != null) {
      // Bytes, not JSON: a media file's content is not a document, and
      // passing it through `jsonEncode` would change exactly what the test
      // wants to check — the bytes that reach the caller.
      return ResponseBody.fromBytes(
        raw,
        response.statusCode,
        headers: {
          Headers.contentTypeHeader: ['application/octet-stream'],
        },
      );
    }
    return ResponseBody.fromString(
      jsonEncode(response.body),
      response.statusCode,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class FakeResponse {
  const FakeResponse({
    this.body,
    this.statusCode = 200,
    this.error,
    this.rawBytes,
    this.chunks,
  });

  /// Simulates a transport error (no network, a timeout).
  factory FakeResponse.failure(DioExceptionType type) => FakeResponse(
    error: DioException(requestOptions: RequestOptions(), type: type),
  );

  final Object? body;
  final int statusCode;
  final DioException? error;

  /// A body returned **as is**, without going through `jsonEncode`.
  final List<int>? rawBytes;

  /// A streamed body, one element per chunk.
  final List<List<int>>? chunks;
}

/// A Dio ready for tests, with the fake transport in place of the real one.
///
/// Pass [baseUrl] when the test is about **how** an address is composed: a
/// base with a path of its own shows a concatenation bug (a doubled or lost
/// `/api/v1`) that the bare origin would hide.
Dio dioWith(
  FakeTransport transport, {
  String baseUrl = 'https://example.test',
}) => Dio(BaseOptions(baseUrl: baseUrl))..httpClientAdapter = transport;
