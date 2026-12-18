/// The sealed hierarchy of the protocol's exceptions.
///
/// [message] is technical context for the log, never a text for the person:
/// the UI tells the subtypes apart and picks its own translated sentence.
sealed class LanException implements Exception {
  const LanException(this.message, {this.cause});

  final String message;
  final Object? cause;

  @override
  String toString() => '$runtimeType: $message';
}

/// The phone could not be reached: network, timeout, connection closed.
final class LanUnreachableException extends LanException {
  const LanUnreachableException(
    super.message, {
    super.cause,
    this.beforeRequest = false,
  });

  /// True only when the request certainly never left: connection refused, no
  /// route, a handshake that failed on the network. False when the request
  /// may have arrived and the response was lost (a timeout, a connection
  /// closed halfway), and when it is not known.
  final bool beforeRequest;
}

/// A certificate other than the pin answered at that address: not my phone
/// (§3). The token was not sent.
final class LanWrongCertificateException extends LanException {
  const LanWrongCertificateException(super.message, {super.cause});
}

/// The phone answered something that does not follow the protocol.
final class LanBadResponseException extends LanException {
  const LanBadResponseException(super.message, {super.cause});
}

/// An error response from the phone, with the envelope
/// `{"error":{code,message}}` (§10). The subtype is chosen by [code]; an
/// unknown code by the class of [status].
sealed class LanErrorResponseException extends LanException {
  const LanErrorResponseException(
    super.message, {
    required this.status,
    required this.code,
  });

  final int status;

  /// The envelope's code; empty if the response had none.
  final String code;
}

/// `401`: the pairing was revoked. Never re-paired silently.
final class LanUnauthorizedException extends LanErrorResponseException {
  const LanUnauthorizedException(
    super.message, {
    required super.status,
    required super.code,
  });
}

/// `pairing_closed` or `pairing_proof_invalid`: the `claim` did not pass.
final class LanPairingRejectedException extends LanErrorResponseException {
  const LanPairingRejectedException(
    super.message, {
    required super.status,
    required super.code,
  });
}

/// `file_not_found`: the file is no longer in the phone's list.
final class LanFileNotFoundException extends LanErrorResponseException {
  const LanFileNotFoundException(
    super.message, {
    required super.status,
    required super.code,
  });
}

/// `file_unavailable`: the phone cannot read the file.
final class LanFileUnavailableException extends LanErrorResponseException {
  const LanFileUnavailableException(
    super.message, {
    required super.status,
    required super.code,
  });
}

/// `too_many_streams`: the phone already serves the maximum of streams.
final class LanTooManyStreamsException extends LanErrorResponseException {
  const LanTooManyStreamsException(
    super.message, {
    required super.status,
    required super.code,
  });
}

/// `range_not_satisfiable`: the requested range does not exist in the file.
final class LanRangeNotSatisfiableException extends LanErrorResponseException {
  const LanRangeNotSatisfiableException(
    super.message, {
    required super.status,
    required super.code,
  });
}

/// `unsupported_version`: the phone does not speak this version.
final class LanUnsupportedVersionException extends LanErrorResponseException {
  const LanUnsupportedVersionException(
    super.message, {
    required super.status,
    required super.code,
  });
}

/// `playback_stopped`: someone stopped the playback on the phone. The phone
/// refuses content to this client until it reads the file list again.
final class LanPlaybackStoppedException extends LanErrorResponseException {
  const LanPlaybackStoppedException(
    super.message, {
    required super.status,
    required super.code,
  });
}

/// Every other error — `bad_request`, `not_found`, `method_not_allowed`,
/// `internal_error`, an unknown code: our mistake or the phone's, which
/// retrying the same request does not fix.
final class LanRequestFailedException extends LanErrorResponseException {
  const LanRequestFailedException(
    super.message, {
    required super.status,
    required super.code,
  });
}
