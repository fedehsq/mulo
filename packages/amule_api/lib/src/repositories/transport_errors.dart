import 'dart:async';

import 'package:dio/dio.dart';
import 'package:logger/logger.dart';

import '../exceptions/amule_exception.dart';

// It lives here and not next to the exceptions: translating the transport is
// the repositories' job, and `src/exceptions/` stays free of dio.

/// Translates a raw error (a `DioException` or anything else) into an
/// [AmuleException].
///
/// An [AmuleException] passes through unchanged. A `DioException` is mapped by
/// the error envelope's code first (`amuled_rejected` becomes
/// [EngineRejectedException] whatever the status), then by the status, then by
/// the kind of transport failure.
AmuleException translateException(
  Object error,
  StackTrace stackTrace, {
  Logger? logger,
}) {
  if (error is AmuleException) {
    return error;
  }

  if (error is DioException) {
    logger?.w(
      'HTTP error on ${error.requestOptions.method} ${error.requestOptions.path}',
      error: error,
    );
    final statusCode = error.response?.statusCode;
    // Narrow on purpose: only the engine's refusal. Any other `400` is our own
    // mistake, and calling it "rejected" would hide it.
    // Before the statuses: the envelope's code holds whatever status it comes
    // with (a `404` or a `409` from amuled saying no is still a refusal).
    // A `401` the interceptor can recover never gets here: this function only
    // reads the error that leaves dio's chain, after the interceptor.
    // The envelope's message rather than dio's: it is amuled's own sentence,
    // which the UI shows as it is (it is not ours, and translating it would
    // mean inventing it).
    if (_errorCodeOf(error) == 'amuled_rejected') {
      return EngineRejectedException(
        _errorMessageOf(error) ?? 'The engine rejected the request',
        code: 'amuled_rejected',
        cause: error,
      );
    }
    if (statusCode == 401 || statusCode == 403) {
      return UnauthorizedException(
        error.message ?? 'Authentication rejected ($statusCode)',
        cause: error,
      );
    }
    if (statusCode == 503) {
      return DaemonUnavailableException(
        error.message ?? 'aMule daemon not ready yet (503)',
        cause: error,
      );
    }
    if (statusCode == 404) {
      return NotFoundException(
        error.message ?? 'Resource not found (404)',
        cause: error,
      );
    }
    if (statusCode == 409) {
      return ConflictException(
        error.message ?? 'Conflict with the engine state (409)',
        code: _errorCodeOf(error) ?? 'conflict',
        cause: error,
      );
    }
    switch (error.type) {
      case DioExceptionType.connectionError:
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return NetworkException(
          error.message ?? 'Cannot reach the local daemon',
          cause: error,
        );
      case DioExceptionType.badCertificate:
      case DioExceptionType.badResponse:
      case DioExceptionType.cancel:
      case DioExceptionType.unknown:
        return UnexpectedException(
          error.message ?? 'Invalid response from the daemon',
          cause: error,
        );
    }
  }

  // From the `timeout`s set by hand on the stream: the engine is not answering.
  if (error is TimeoutException) {
    return NetworkException(
      error.message ?? 'The local daemon is not answering',
      cause: error,
    );
  }

  logger?.e('Unexpected error', error: error, stackTrace: stackTrace);
  return UnexpectedException(error.toString(), cause: error);
}

// `error.code` of the error envelope (docs/vendor/amule.md). A streamed
// response was never decoded, and there the body cannot be read.
String? _errorCodeOf(DioException error) {
  final body = error.response?.data;
  if (body is! Map<String, dynamic>) return null;
  final envelope = body['error'];
  if (envelope is! Map<String, dynamic>) return null;
  final code = envelope['code'];
  return code is String ? code : null;
}

// `error.message` of the error envelope: for `amuled_rejected` it is the
// reason the daemon wrote.
String? _errorMessageOf(DioException error) {
  final body = error.response?.data;
  if (body is! Map<String, dynamic>) return null;
  final envelope = body['error'];
  if (envelope is! Map<String, dynamic>) return null;
  final message = envelope['message'];
  return message is String && message.isNotEmpty ? message : null;
}
