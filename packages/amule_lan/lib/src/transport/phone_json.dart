import '../exceptions/lan_exception.dart';
import '../models/pairing_claim.dart';
import '../models/phone_file.dart';
import '../models/phone_info.dart';

// Readers of the phone's JSON bodies (protocol, §9). There is no layer of
// generated DTOs: the format is ours, and these readers are the one place
// where the wire becomes a model. Unknown fields are ignored.

final RegExp _hex64 = RegExp(r'^[0-9a-f]{64}$');

/// The body of `POST /api/v1/pairing/claim`.
Map<String, Object?> claimRequestJson(String proof) => {'proof': proof};

/// The `claim`'s response. The token must be 64 lowercase hex digits:
/// anything else is not stored (§6.5).
PairingClaim pairingClaimFromJson(Object? json) {
  final map = _object(json);
  final token = map['token'];
  final clientId = map['clientId'];
  if (token is! String || !_hex64.hasMatch(token) || clientId is! String) {
    throw const LanBadResponseException('claim without a valid token');
  }
  return PairingClaim(token: token, clientId: clientId);
}

/// `GET /api/v1/info`.
PhoneInfo phoneInfoFromJson(Object? json) {
  final map = _object(json);
  final versions = map['protocolVersions'];
  final clientId = map['clientId'];
  final clientName = map['clientName'];
  final maxStreams = map['maxStreamsPerClient'];
  if (versions is! List<Object?> ||
      !versions.every((version) => version is int) ||
      clientId is! String ||
      clientName is! String ||
      maxStreams is! int) {
    throw const LanBadResponseException('malformed info');
  }
  return PhoneInfo(
    protocolVersions: versions.cast<int>(),
    clientId: clientId,
    clientName: clientName,
    maxStreamsPerClient: maxStreams,
  );
}

/// `GET /api/v1/files`, in the phone's order. An entry with a `kind` or a
/// `state` the client does not know is skipped: that is how phase 2 adds the
/// files still downloading without breaking the clients already out there.
List<PhoneFile> phoneFilesFromJson(Object? json) {
  final files = _object(json)['files'];
  if (files is! List<Object?>) {
    throw const LanBadResponseException('malformed file list');
  }
  return [for (final entry in files) ?_phoneFile(entry)];
}

PhoneFile? _phoneFile(Object? json) {
  final map = _object(json);
  final kind = switch (map['kind']) {
    'video' => PhoneFileKind.video,
    'audio' => PhoneFileKind.audio,
    _ => null,
  };
  if (kind == null || map['state'] != 'complete') return null;
  final id = map['id'];
  final name = map['name'];
  final size = map['sizeBytes'];
  final mimeType = map['mimeType'];
  final completedAt = map['completedAtMs'];
  if (id is! String ||
      name is! String ||
      size is! int ||
      mimeType is! String ||
      completedAt is! int) {
    throw const LanBadResponseException('malformed list entry');
  }
  return PhoneFile(
    id: id,
    name: name,
    sizeBytes: size,
    mimeType: mimeType,
    kind: kind,
    completedAtMs: completedAt,
  );
}

Map<String, Object?> _object(Object? json) {
  if (json is Map<String, Object?>) return json;
  throw const LanBadResponseException('expected a JSON object');
}
