import 'dart:convert';

import '../exceptions/lan_exception.dart';

/// The typed exception for an error response from the phone (protocol, §10):
/// chosen by the envelope's `code`, and for an unknown code — or a response
/// without an envelope — by the class of [status].
LanErrorResponseException lanErrorFromResponse(int status, List<int> body) {
  var code = '';
  var message = 'HTTP $status';
  try {
    final json = jsonDecode(utf8.decode(body));
    if (json is Map<String, Object?>) {
      final error = json['error'];
      if (error is Map<String, Object?>) {
        final readCode = error['code'];
        final readMessage = error['message'];
        if (readCode is String) code = readCode;
        if (readMessage is String && readMessage.isNotEmpty) {
          message = readMessage;
        }
      }
    }
  } on FormatException {
    // No envelope: the status decides.
  }
  switch (code) {
    case 'unauthorized':
      return LanUnauthorizedException(message, status: status, code: code);
    case 'pairing_closed' || 'pairing_proof_invalid':
      return LanPairingRejectedException(message, status: status, code: code);
    case 'file_not_found':
      return LanFileNotFoundException(message, status: status, code: code);
    case 'file_unavailable':
      return LanFileUnavailableException(message, status: status, code: code);
    case 'too_many_streams':
      return LanTooManyStreamsException(message, status: status, code: code);
    case 'range_not_satisfiable':
      return LanRangeNotSatisfiableException(
        message,
        status: status,
        code: code,
      );
    case 'unsupported_version':
      return LanUnsupportedVersionException(
        message,
        status: status,
        code: code,
      );
    case 'playback_stopped':
      return LanPlaybackStoppedException(message, status: status, code: code);
    case 'bad_request' ||
        'not_found' ||
        'method_not_allowed' ||
        'internal_error':
      return LanRequestFailedException(message, status: status, code: code);
  }
  // A `401` means «revoked» whatever code it carries (§7).
  if (status == 401) {
    return LanUnauthorizedException(message, status: status, code: code);
  }
  return LanRequestFailedException(message, status: status, code: code);
}
