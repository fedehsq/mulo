/// Why a call failed, as an agent sees it: from this it decides whether to
/// retry, ask the person or give up. The name on the wire comes from
/// `src/server/tool_results.dart`.
enum McpErrorCode {
  invalidArgument,
  notFound,
  notAllowed,
  engineUnavailable,
  engineRejected,
  insufficientSpace,
  unauthorized,
  passwordMismatch,
  keychainUnavailable,
  exportNotConfirmed,
  conflict,
  unexpected,
}

/// A refusal decided by the server, before or instead of the engine.
final class McpToolException implements Exception {
  const McpToolException(this.code, this.message);

  final McpErrorCode code;

  /// In English, for the agent: no paths, no URLs.
  final String message;

  @override
  String toString() => 'McpToolException(${code.name}): $message';
}
