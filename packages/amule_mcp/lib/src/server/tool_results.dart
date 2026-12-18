import 'dart:convert';

import 'package:amule_api/models.dart';
import 'package:dart_mcp/server.dart';

import '../services/engine_tool_service.dart';
import '../services/mcp_tool_exception.dart';

// From the domain to the JSON the agent reads. No field carries a path or a
// URL: the engine's folders are the app's business, and an agent that knew
// them could offer to open them.

/// A successful result: the same JSON as text (for clients that read only
/// that) and as `structuredContent`.
CallToolResult toolSuccess(Map<String, Object?> data) => CallToolResult(
  content: [TextContent(text: jsonEncode(data))],
  structuredContent: data,
);

/// An error with its stable code and a message for the agent.
CallToolResult toolError(String code, String message) {
  final data = <String, Object?>{
    'error': {'code': code, 'message': message},
  };
  return CallToolResult(
    content: [TextContent(text: jsonEncode(data))],
    structuredContent: data,
    isError: true,
  );
}

/// The wire name of an [McpErrorCode].
String errorCodeName(McpErrorCode code) => switch (code) {
  McpErrorCode.invalidArgument => 'invalid_argument',
  McpErrorCode.notFound => 'not_found',
  McpErrorCode.notAllowed => 'not_allowed',
  McpErrorCode.engineUnavailable => 'engine_unavailable',
  McpErrorCode.engineRejected => 'engine_rejected',
  McpErrorCode.insufficientSpace => 'insufficient_space',
  McpErrorCode.unauthorized => 'unauthorized',
  McpErrorCode.passwordMismatch => 'password_mismatch',
  McpErrorCode.keychainUnavailable => 'keychain_unavailable',
  McpErrorCode.exportNotConfirmed => 'export_not_confirmed',
  McpErrorCode.conflict => 'conflict',
  McpErrorCode.unexpected => 'unexpected',
};

/// The error the agent receives for [error], chosen by its **type**: the
/// `message` of the engine's exceptions is for the log, and may carry an
/// address. The exception is amuled's refusal, which is its own sentence.
CallToolResult toolErrorOf(Object error) => switch (error) {
  McpToolException(:final code, :final message) => toolError(
    errorCodeName(code),
    message,
  ),
  InsufficientSpaceException(:final requiredBytes) => toolError(
    errorCodeName(McpErrorCode.insufficientSpace),
    'Not enough free space for this file: $requiredBytes more bytes are '
    'needed.',
  ),
  EngineRejectedException(:final message) => toolError(
    errorCodeName(McpErrorCode.engineRejected),
    'The engine refused: $message',
  ),
  UnauthorizedException() => toolError(
    errorCodeName(McpErrorCode.unauthorized),
    'The engine refused the login.',
  ),
  NetworkException() || DaemonUnavailableException() => toolError(
    errorCodeName(McpErrorCode.engineUnavailable),
    'The engine did not answer: try again in a moment.',
  ),
  NotFoundException() => toolError(
    errorCodeName(McpErrorCode.notFound),
    'The engine no longer has it: read the list again.',
  ),
  ConflictException(:final code) => toolError(
    errorCodeName(McpErrorCode.conflict),
    'The engine refused it in its current state ($code).',
  ),
  ExportNotConfirmedException() => toolError(
    errorCodeName(McpErrorCode.exportNotConfirmed),
    'This finished file is kept: remove it from the app.',
  ),
  _ => toolError(
    errorCodeName(McpErrorCode.unexpected),
    'Unexpected error (${error.runtimeType}).',
  ),
};

String _snake(String camel) => camel.replaceAllMapped(
  RegExp('[A-Z]'),
  (match) => '_${match.group(0)!.toLowerCase()}',
);

Map<String, Object?> statusJson(EngineStatus status) => {
  'ed2k': {
    'state': status.ed2k.state.name,
    'high_id': status.ed2k.highId,
    'server_name': status.ed2k.serverName,
  },
  'kad': {
    'state': status.kad.state.name,
    'firewalled': status.kad.firewalledTcp,
  },
  'quality': status.quality.name,
  'download_speed_bytes_per_second': status.downloadSpeedBytesPerSecond,
  'upload_speed_bytes_per_second': status.uploadSpeedBytesPerSecond,
  'free_bytes': status.tempFreeBytes,
};

Map<String, Object?> searchResultJson(SearchResultItem item) => {
  'hash': item.hash,
  'title': humanizedTitleOf(item.name),
  'file_name': item.name,
  'size_bytes': item.sizeBytes,
  // The sources the network announced for the file, not the connected ones:
  // in downloads `known_sources` is another measure, and one name mixed them
  // up.
  'network_sources': item.totalSources,
  'network_complete_sources': item.completeSources,
  'availability': availabilityOf(item).name,
  'file_type': _snake(item.fileType.name),
  'status': _snake(item.status.name),
};

Map<String, Object?> searchJson(SearchState state, {required int limit}) =>
    switch (state) {
      SearchShowing(:final session, :final phase) => {
        'query': session.query,
        'phase': phase.name,
        'progress_percent': session.progressPercent,
        'total_results': session.results.length,
        'filtered_suspicious': session.filteredFakeCount,
        'results': [
          for (final item in session.results.take(limit))
            searchResultJson(item),
        ],
      },
      SearchStarting(:final request) => {
        'query': request.query,
        'phase': 'starting',
        'total_results': 0,
        'results': const <Object?>[],
      },
      SearchIdle() || SearchFailed() => {
        'phase': 'none',
        'total_results': 0,
        'results': const <Object?>[],
      },
    };

Map<String, Object?> downloadJson(DownloadItem item) => {
  'hash': item.hash,
  'name': item.name,
  'status': _snake(item.status.name),
  'size_bytes': item.sizeBytes,
  'completed_bytes': item.completedBytes,
  'progress_percent': item.progressPercent,
  'speed_bytes_per_second': item.speedBytesPerSecond,
  'known_sources': item.totalSources,
  'transferring_sources': item.transferringSources,
  'can_pause': item.canPause,
  'can_resume': item.canResume,
};

/// The removed download: not the state it had before, which still said
/// "downloading" of a cancelled file.
Map<String, Object?> removalJson(DownloadItem item, RemovalOutcome outcome) => {
  'hash': item.hash,
  'name': item.name,
  'status': 'removed',
  'removal': switch (outcome) {
    RemovalOutcome.cancelled => 'cancelled',
    RemovalOutcome.clearedFromList => 'cleared_from_list',
  },
  'partial_data_deleted': outcome == RemovalOutcome.cancelled,
};

Map<String, Object?> preferencesJson(EnginePreferences preferences) => {
  'speed_profile': preferences.speedProfile?.name ?? 'custom',
  'max_download_kibibytes_per_second': preferences.maxDownloadKibps,
  'max_upload_kibibytes_per_second': preferences.maxUploadKibps,
  'stop_on_low_disk_space': preferences.stopsOnLowDiskSpace,
  'min_free_space_mebibytes': preferences.minFreeSpaceMib,
};
