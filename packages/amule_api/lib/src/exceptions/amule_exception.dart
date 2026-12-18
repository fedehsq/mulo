/// The sealed hierarchy of domain exceptions.
///
/// [message] carries technical context for logs and diagnostics: it is not
/// meant to be shown to the user as is, with one exception,
/// [EngineRejectedException], whose message is amuled's own sentence. A UI
/// tells the subtypes apart with a `switch` and picks its own translated text
/// for each.
sealed class AmuleException implements Exception {
  const AmuleException(this.message, {this.cause});

  final String message;
  final Object? cause;

  // Without it a logger passed one as `error:` printed "Instance of
  // 'NetworkException'", and the message was lost.
  @override
  String toString() => '$runtimeType: $message';
}

/// The transport did not reach the daemon or the network (e.g. it is still
/// starting).
final class NetworkException extends AmuleException {
  const NetworkException(super.message, {super.cause});
}

/// `amuleapi` answers, but its EC channel to `amuled` has no snapshot yet.
final class DaemonUnavailableException extends AmuleException {
  const DaemonUnavailableException(super.message, {super.cause});
}

/// Credentials or JWT token rejected (`401` / `403`).
final class UnauthorizedException extends AmuleException {
  const UnauthorizedException(super.message, {super.cause});
}

/// The engine answered but rejected the item: a `207` with `ok:false` is not a
/// transport error, and without this exception it would pass for a success.
///
/// Here [message] is amuled's own sentence, an exception to the rule above: a
/// UI may show it as it is, because it is not our text to translate.
final class EngineRejectedException extends AmuleException {
  const EngineRejectedException(
    super.message, {
    required this.code,
    super.cause,
  });

  final String code;

  @override
  String toString() => '$runtimeType($code): $message';
}

/// The resource no longer exists (`404`): a closed search, a file already
/// removed.
final class NotFoundException extends AmuleException {
  const NotFoundException(super.message, {super.cause});
}

/// The engine refused the operation because of the state the resource is in
/// (`409`): a file that changed between reading and confirming
/// (`selection_changed`), a download that finished or is still being verified
/// (`download_completed`, `download_hashing`). Retrying as is does not help;
/// [code] says which case it is.
final class ConflictException extends AmuleException {
  const ConflictException(super.message, {required this.code, super.cause});

  final String code;

  @override
  String toString() => '$runtimeType($code): $message';
}

/// There is no room on the device for the file. It does not come from the
/// engine: the client decides it before asking, and [requiredBytes] is how much
/// would be needed.
final class InsufficientSpaceException extends AmuleException {
  const InsufficientSpaceException(
    super.message, {
    required this.requiredBytes,
  });

  final int requiredBytes;
}

/// The original of a finished file is not deleted: the copy in the public folder
/// is not confirmed, or the engine describes a file other than the one copied.
final class ExportNotConfirmedException extends AmuleException {
  const ExportNotConfirmedException(super.message, {required this.reason});

  final ExportRefusal reason;
}

/// Why the original stays: the user is told something different for each.
/// `noCopy`: there is no copy, and the person did not agree to delete the only
/// file (see `ExportCheckStatus.noCopy`).
enum ExportRefusal { copyMissing, differentFile, unverifiable, noCopy }

/// Any unexpected or malformed-data error.
final class UnexpectedException extends AmuleException {
  const UnexpectedException(super.message, {super.cause});
}
