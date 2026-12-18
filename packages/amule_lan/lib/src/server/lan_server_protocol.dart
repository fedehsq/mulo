import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../pairing_crypto.dart';

/*
 * The home sharing protocol as the phone sees it, phase 1
 * (docs/plans/home_streaming_protocol.md): request head, routing,
 * authentication, byte range, claim, file ids and JSON. The Dart twin of the
 * Kotlin server's AmuleLanProtocol.kt, for the iPhone, whose server is Dart
 * behind a native TLS front (docs/plans/ios.md, phase 6). No sockets here:
 * every function is tested against the shared fixtures, which the Kotlin
 * suite reads too.
 */

// --- IPv4 --------------------------------------------------------------------

final RegExp _dottedOctet = RegExp(r'^(0|[1-9][0-9]{0,2})$');

/// Four decimal octets 0-255, no leading zeros: null for anything else.
int? parseIpv4(String text) {
  final parts = text.split('.');
  if (parts.length != 4) return null;
  var value = 0;
  for (final part in parts) {
    if (!_dottedOctet.hasMatch(part)) return null;
    final octet = int.parse(part);
    if (octet > 255) return null;
    value = (value << 8) | octet;
  }
  return value;
}

String formatIpv4(int value) => [
  for (final shift in [24, 16, 8, 0]) (value >> shift) & 0xFF,
].join('.');

int ipv4Mask(int length) =>
    length == 0 ? 0 : (0xFFFFFFFF << (32 - length)) & 0xFFFFFFFF;

/// [prefix] is `"a.b.c.d/n"`, as the network decisions write it.
bool ipv4InPrefix(String address, String prefix) {
  final host = parseIpv4(address);
  final slash = prefix.indexOf('/');
  if (host == null || slash < 0) return false;
  final base = parseIpv4(prefix.substring(0, slash));
  final length = int.tryParse(prefix.substring(slash + 1));
  if (base == null || length == null || length < 0 || length > 32) {
    return false;
  }
  return (host & ipv4Mask(length)) == (base & ipv4Mask(length));
}

// --- Request head ------------------------------------------------------------

const int maxRequestLineBytes = 2 * 1024;
const int maxHeaderBytes = 8 * 1024;
const int maxHeaderLines = 50;
const int maxRequestBodyBytes = 4 * 1024;

final RegExp _methodToken = RegExp(r'^[A-Za-z]+$');
final RegExp _headerName = RegExp(r"^[!#$%&'*+.^_`|~0-9A-Za-z-]+$");

/// A request line and its headers, read as ISO-8859-1. Header values are kept
/// as sent: whoever uses one trims what it wants.
class LanRequestHead {
  const LanRequestHead({
    required this.method,
    required this.target,
    required this.version,
    required this.headers,
  });

  final String method;
  final String target;
  final String version;
  final List<(String, String)> headers;

  /// Every line with that name, case-insensitive, in order.
  List<String> values(String name) => [
    for (final (key, value) in headers)
      if (key.toLowerCase() == name.toLowerCase()) value,
  ];
}

/// The request line split, or null if it is malformed (§10).
({String method, String target, String version})? parseRequestLine(
  String line,
) {
  final parts = line.split(' ');
  if (parts.length != 3 ||
      !_methodToken.hasMatch(parts[0]) ||
      parts[1].isEmpty) {
    return null;
  }
  if (parts[2] != 'HTTP/1.1' && parts[2] != 'HTTP/1.0') return null;
  return (method: parts[0], target: parts[1], version: parts[2]);
}

/// A header line split at its first colon, or null if it is malformed.
(String, String)? parseHeaderLine(String line) {
  final colon = line.indexOf(':');
  if (colon <= 0) return null;
  final name = line.substring(0, colon);
  if (!_headerName.hasMatch(name)) return null;
  return (name, line.substring(colon + 1));
}

/// The declared body: none, exactly so many bytes, or refused.
sealed class LanBodyLength {
  const LanBodyLength();
}

class LanBodyNone extends LanBodyLength {
  const LanBodyNone();
}

class LanBodyInvalid extends LanBodyLength {
  const LanBodyInvalid();
}

class LanBodyExactly extends LanBodyLength {
  const LanBodyExactly(this.bytes);
  final int bytes;
}

final RegExp _contentLength = RegExp(r'^[0-9]{1,5}$');

/// §9: `Content-Length` only, at most 4 KiB; a chunked body is refused.
LanBodyLength lanBodyLengthOf(LanRequestHead head) {
  if (head.values('Transfer-Encoding').isNotEmpty) {
    return const LanBodyInvalid();
  }
  final declared = head.values('Content-Length');
  if (declared.isEmpty) return const LanBodyNone();
  if (declared.length > 1) return const LanBodyInvalid();
  final value = _trimSpacesAndTabs(declared.single);
  if (!_contentLength.hasMatch(value)) return const LanBodyInvalid();
  final bytes = int.parse(value);
  return bytes > maxRequestBodyBytes
      ? const LanBodyInvalid()
      : LanBodyExactly(bytes);
}

/// JSON responses keep the connection alive, except with `Connection: close`
/// or HTTP/1.0.
bool lanRequestWantsClose(LanRequestHead head) =>
    head.version == 'HTTP/1.0' ||
    head
        .values('Connection')
        .any(
          (value) => value
              .split(',')
              .any((item) => _trimSpacesAndTabs(item).toLowerCase() == 'close'),
        );

String _trimSpacesAndTabs(String text) {
  var start = 0;
  var end = text.length;
  bool blank(int unit) => unit == 0x20 || unit == 0x09;
  while (start < end && blank(text.codeUnitAt(start))) {
    start++;
  }
  while (end > start && blank(text.codeUnitAt(end - 1))) {
    end--;
  }
  return text.substring(start, end);
}

// --- Authentication ----------------------------------------------------------

final RegExp _bearer = RegExp(r'^[Bb][Ee][Aa][Rr][Ee][Rr] ([0-9a-f]{64})$');

/// §7: a single `Authorization` line, scheme case-insensitive, token in
/// lowercase.
String? bearerTokenOf(List<String> authorization) {
  if (authorization.length != 1) return null;
  return _bearer.firstMatch(_trimSpacesAndTabs(authorization.single))?.group(1);
}

/// A paired client as the phone stores it: not the token, only its hash.
class LanClientRecord {
  const LanClientRecord({
    required this.id,
    required this.name,
    required this.tokenSha256,
    required this.pairedAtMs,
  });

  final String id;
  final String name;
  final String tokenSha256;
  final int pairedAtMs;
}

/// Compares the hash with **every** client, without stopping at the first:
/// the timing must not tell how many come before the right one.
LanClientRecord? clientOfToken(String token, List<LanClientRecord> clients) {
  final hash = tokenSha256(token);
  LanClientRecord? found;
  for (final client in clients) {
    if (constantTimeEquals(hash, client.tokenSha256) && found == null) {
      found = client;
    }
  }
  return found;
}

// --- Routing -----------------------------------------------------------------

const int lanServerProtocolVersion = 1;
const int lanMaxStreamsPerClient = 2;
const int lanMaxStreamsTotal = 4;

sealed class LanRoute {
  const LanRoute();
}

/// An error from the §10 table. [allow] only with a `405`.
class LanRouteFail extends LanRoute {
  const LanRouteFail(this.code, {this.allow});
  final String code;
  final String? allow;
}

class LanRouteClaim extends LanRoute {
  const LanRouteClaim();
}

class LanRouteInfo extends LanRoute {
  const LanRouteInfo(this.client);
  final LanClientRecord client;
}

class LanRouteDeleteSelf extends LanRoute {
  const LanRouteDeleteSelf(this.client);
  final LanClientRecord client;
}

class LanRouteListFiles extends LanRoute {
  const LanRouteListFiles(this.client);
  final LanClientRecord client;
}

class LanRouteContent extends LanRoute {
  const LanRouteContent(this.client, this.fileId, {required this.head});
  final LanClientRecord client;
  final String fileId;
  final bool head;
}

final RegExp _versionSegment = RegExp(r'^v(0|[1-9][0-9]*)$');
final RegExp _fileId = RegExp(r'^[0-9a-f]{32}$');

/// §8, in order: a path outside the API, the version, the one route without
/// a token, the token, then the routes. Nobody reads the query and nothing is
/// decoded: the comparison is byte by byte.
LanRoute routeLanRequest({
  required String method,
  required String target,
  required List<String> authorization,
  required List<LanClientRecord> clients,
}) {
  final query = target.indexOf('?');
  final path = query < 0 ? target : target.substring(0, query);
  if (!path.startsWith('/api/')) return const LanRouteFail('not_found');
  final afterApi = path.substring('/api/'.length);
  final slash = afterApi.indexOf('/');
  final segment = slash < 0 ? afterApi : afterApi.substring(0, slash);
  if (!_versionSegment.hasMatch(segment)) {
    return const LanRouteFail('not_found');
  }
  if (segment != 'v$lanServerProtocolVersion') {
    return const LanRouteFail('unsupported_version');
  }
  final route = afterApi.substring(segment.length);

  if (route == '/pairing/claim') {
    return method == 'POST'
        ? const LanRouteClaim()
        : const LanRouteFail('method_not_allowed', allow: 'POST');
  }

  final token = bearerTokenOf(authorization);
  final client = token == null ? null : clientOfToken(token, clients);
  if (client == null) return const LanRouteFail('unauthorized');

  LanRoute only(String allowed, LanRoute ok) => method == allowed
      ? ok
      : LanRouteFail('method_not_allowed', allow: allowed);

  switch (route) {
    case '/info':
      return only('GET', LanRouteInfo(client));
    case '/clients/self':
      return only('DELETE', LanRouteDeleteSelf(client));
    case '/files':
      return only('GET', LanRouteListFiles(client));
  }
  final parts = route.split('/');
  if (parts.length == 4 &&
      parts[0].isEmpty &&
      parts[1] == 'files' &&
      parts[2].isNotEmpty &&
      parts[3] == 'content') {
    if (method != 'GET' && method != 'HEAD') {
      return const LanRouteFail('method_not_allowed', allow: 'GET, HEAD');
    }
    if (!_fileId.hasMatch(parts[2])) {
      return const LanRouteFail('file_not_found');
    }
    return LanRouteContent(client, parts[2], head: method == 'HEAD');
  }
  return const LanRouteFail('not_found');
}

// --- Claim -------------------------------------------------------------------

final RegExp _proof = RegExp(r'^[0-9a-f]{64}$');

/// §6.5: first the pending pairing, then the body, then the proof, in
/// constant time. Null is acceptance; otherwise the error code. A wrong proof
/// does not close the wait: anyone on the network could cancel it.
///
/// [expectedProof] is null when no pairing is pending, [body] when the
/// request had none.
String? decideClaim({required String? expectedProof, required String? body}) {
  if (expectedProof == null) return 'pairing_closed';
  final proof = switch (_jsonObjectOrNull(body)) {
    {'proof': final String proof} => proof,
    _ => null,
  };
  if (proof == null || !_proof.hasMatch(proof)) return 'bad_request';
  return constantTimeEquals(proof, expectedProof)
      ? null
      : 'pairing_proof_invalid';
}

Map<String, Object?>? _jsonObjectOrNull(String? text) {
  if (text == null) return null;
  try {
    final decoded = jsonDecode(text);
    return decoded is Map<String, Object?> ? decoded : null;
  } on FormatException {
    return null;
  }
}

// --- Byte range --------------------------------------------------------------

/// The bytes `[start, end]`, both included; [partial] with a `206`. Null from
/// [decideLanRange] is a `416`.
typedef LanRange = ({int start, int end, bool partial});

// ECMAScript's `\s` restricted to ISO-8859-1, as the Kotlin side writes it
// out, and ASCII digits only (Dart's `\d` is ASCII already).
const String _rangeSpace = r'[\t\n\x0B\f\r  ]*';
final RegExp _range = RegExp(
  '^${_rangeSpace}bytes$_rangeSpace=$_rangeSpace([0-9]*)$_rangeSpace-'
  '$_rangeSpace([0-9]*)$_rangeSpace\$',
);

// The largest signed 64-bit value, as a string: above it, `toLongOrNull` is
// null on the Kotlin side, and a 416 here too.
const String _maxLong = '9223372036854775807';

int? _parseLong(String digits) {
  final trimmed = digits.replaceFirst(RegExp('^0+(?=.)'), '');
  if (trimmed.length > _maxLong.length ||
      (trimmed.length == _maxLong.length && trimmed.compareTo(_maxLong) > 0)) {
    return null;
  }
  return int.parse(trimmed);
}

/// §9: the preview's `decideRange`, with every byte available. A number that
/// does not fit a signed 64-bit integer is a `416`, as are several `Range`
/// lines.
LanRange? decideLanRange(List<String> rangeHeaders, int sizeBytes) {
  if (sizeBytes <= 0) return null;
  if (rangeHeaders.isEmpty) {
    return (start: 0, end: sizeBytes - 1, partial: false);
  }
  if (rangeHeaders.length != 1) return null;
  final match = _range.firstMatch(rangeHeaders.single);
  if (match == null) return null;
  final first = match.group(1)!;
  final last = match.group(2)!;
  int start;
  int end;
  if (first.isEmpty) {
    final suffix = last.isEmpty ? null : _parseLong(last);
    if (suffix == null || suffix == 0) return null;
    start = suffix >= sizeBytes ? 0 : sizeBytes - suffix;
    end = sizeBytes - 1;
  } else {
    final from = _parseLong(first);
    final to = last.isEmpty ? sizeBytes - 1 : _parseLong(last);
    if (from == null || to == null || to < from) return null;
    start = from;
    end = to < sizeBytes - 1 ? to : sizeBytes - 1;
  }
  if (start >= sizeBytes) return null;
  return (start: start, end: end, partial: true);
}

// --- Files -------------------------------------------------------------------

/// What a listed file is: `video` or `audio`, and its type.
typedef LanMedia = ({String kind, String mimeType});

const Map<String, LanMedia> _lanMedia = {
  'mkv': (kind: 'video', mimeType: 'video/x-matroska'),
  'webm': (kind: 'video', mimeType: 'video/webm'),
  'mp4': (kind: 'video', mimeType: 'video/mp4'),
  'm4v': (kind: 'video', mimeType: 'video/mp4'),
  'mov': (kind: 'video', mimeType: 'video/quicktime'),
  'avi': (kind: 'video', mimeType: 'video/x-msvideo'),
  'mpg': (kind: 'video', mimeType: 'video/mpeg'),
  'mpeg': (kind: 'video', mimeType: 'video/mpeg'),
  'ts': (kind: 'video', mimeType: 'video/mp2t'),
  'm2ts': (kind: 'video', mimeType: 'video/mp2t'),
  'wmv': (kind: 'video', mimeType: 'video/x-ms-wmv'),
  'ogv': (kind: 'video', mimeType: 'video/ogg'),
  'mka': (kind: 'audio', mimeType: 'audio/x-matroska'),
  'mp3': (kind: 'audio', mimeType: 'audio/mpeg'),
  'm4a': (kind: 'audio', mimeType: 'audio/mp4'),
  'aac': (kind: 'audio', mimeType: 'audio/aac'),
  'flac': (kind: 'audio', mimeType: 'audio/flac'),
  'ogg': (kind: 'audio', mimeType: 'audio/ogg'),
  'oga': (kind: 'audio', mimeType: 'audio/ogg'),
  'opus': (kind: 'audio', mimeType: 'audio/ogg'),
  'wav': (kind: 'audio', mimeType: 'audio/wav'),
  'wma': (kind: 'audio', mimeType: 'audio/x-ms-wma'),
};

/// Trailing dots and spaces do not count: `film.apk ` is still an `.apk`.
String fileExtensionOf(String name) {
  var end = name.length;
  while (end > 0 && (name[end - 1] == ' ' || name[end - 1] == '.')) {
    end--;
  }
  final trimmed = name.substring(0, end);
  final dot = trimmed.lastIndexOf('.');
  return dot < 0 ? '' : trimmed.substring(dot + 1).toLowerCase();
}

/// §9.1: audio and video only. Kotlin also asks `canOpenFile`, which refuses
/// packages, programs and pages: none of them is on this list, by extension
/// or by type, so the list alone decides.
LanMedia? lanMediaOf(String name) => _lanMedia[fileExtensionOf(name)];

/// The name a list shows: leading dots dropped, as the copies are named.
String exportDisplayName(String name) {
  var start = 0;
  while (start < name.length && name[start] == '.') {
    start++;
  }
  final shown = name.substring(start);
  return shown.isEmpty ? 'file' : shown;
}

/// §9.1: stable and opaque, never a name or a path.
String lanFileId(String name, int sizeBytes, int lastModifiedMs) => sha256
    .convert(utf8.encode('amule-lan-file-v1\n$name:$sizeBytes:$lastModifiedMs'))
    .toString()
    .substring(0, 32);

/// A finished original in `Incoming`, as the shell reads it from disk.
class IncomingFile {
  const IncomingFile({
    required this.name,
    required this.sizeBytes,
    required this.lastModifiedMs,
  });

  final String name;
  final int sizeBytes;
  final int lastModifiedMs;
}

class LanFileEntry {
  const LanFileEntry({
    required this.id,
    required this.source,
    required this.displayName,
    required this.media,
  });

  final String id;
  final IncomingFile source;
  final String displayName;
  final LanMedia media;
}

/// §9: the whole list, newest first; whatever is not audio or video is left
/// out.
List<LanFileEntry> lanFileEntries(List<IncomingFile> files) {
  final entries = [
    for (final file in files)
      if (lanMediaOf(file.name) case final media?)
        LanFileEntry(
          id: lanFileId(file.name, file.sizeBytes, file.lastModifiedMs),
          source: file,
          displayName: exportDisplayName(file.name),
          media: media,
        ),
  ];
  // Stable, like Kotlin's `sortedByDescending`.
  return _newestFirst(entries);
}

List<LanFileEntry> _newestFirst(List<LanFileEntry> entries) {
  final indexed = [for (var i = 0; i < entries.length; i++) (i, entries[i])];
  indexed.sort((a, b) {
    final byTime = b.$2.source.lastModifiedMs.compareTo(
      a.$2.source.lastModifiedMs,
    );
    return byTime != 0 ? byTime : a.$1.compareTo(b.$1);
  });
  return [for (final (_, entry) in indexed) entry];
}

// --- JSON --------------------------------------------------------------------

const Map<String, int> _errorStatus = {
  'bad_request': 400,
  'unauthorized': 401,
  'unsupported_version': 404,
  'not_found': 404,
  'method_not_allowed': 405,
  'pairing_closed': 403,
  'pairing_proof_invalid': 403,
  'file_not_found': 404,
  'file_unavailable': 503,
  'range_not_satisfiable': 416,
  'too_many_streams': 503,
  'playback_stopped': 409,
  'internal_error': 500,
};

// In English, for the client's logs; never a path.
const Map<String, String> _errorMessage = {
  'bad_request': 'Malformed request.',
  'unauthorized': 'Missing or invalid token.',
  'unsupported_version': 'Unsupported protocol version.',
  'not_found': 'No such route.',
  'method_not_allowed': 'Method not allowed on this route.',
  'pairing_closed': 'No pairing is pending.',
  'pairing_proof_invalid': 'The pairing proof does not match.',
  'file_not_found': 'No such file.',
  'file_unavailable': 'The file cannot be read.',
  'range_not_satisfiable': 'Range not satisfiable.',
  'too_many_streams': 'Too many streams.',
  'playback_stopped': 'Playback stopped on the phone.',
  'internal_error': 'Internal error.',
};

/// §10: the closed list of codes. A code not in it is a bug of whoever writes
/// here.
int lanErrorStatus(String code) =>
    _errorStatus[code] ?? (throw ArgumentError.value(code, 'code'));

String lanErrorJson(String code) => jsonEncode({
  'error': {'code': code, 'message': _errorMessage[code]},
});

String lanInfoJson(LanClientRecord client) => jsonEncode({
  'protocolVersions': [lanServerProtocolVersion],
  'clientId': client.id,
  'clientName': client.name,
  'maxStreamsPerClient': lanMaxStreamsPerClient,
});

String lanFilesJson(List<LanFileEntry> entries) => jsonEncode({
  'files': [
    for (final entry in entries)
      {
        'id': entry.id,
        'name': entry.displayName,
        'sizeBytes': entry.source.sizeBytes,
        'mimeType': entry.media.mimeType,
        'kind': entry.media.kind,
        'state': 'complete',
        'completedAtMs': entry.source.lastModifiedMs,
      },
  ],
});

String lanClaimResponseJson({
  required String token,
  required String clientId,
}) => jsonEncode({'token': token, 'clientId': clientId});

String announceJson({
  required String host,
  required int port,
  required String fingerprint,
  required String name,
  required String mac,
}) => jsonEncode({
  'host': host,
  'port': port,
  'fingerprint': fingerprint,
  'name': name,
  'mac': mac,
});
