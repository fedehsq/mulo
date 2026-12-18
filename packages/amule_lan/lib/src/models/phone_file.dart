/// The kind of a phone's file. A value the client does not know does not
/// become a kind: the entry is skipped (protocol, §9).
enum PhoneFileKind { video, audio }

/// A finished file on the phone, as `GET /api/v1/files` lists it.
class PhoneFile {
  const PhoneFile({
    required this.id,
    required this.name,
    required this.sizeBytes,
    required this.mimeType,
    required this.kind,
    required this.completedAtMs,
  });

  /// 32 hex digits, opaque: neither a name nor a path.
  final String id;

  /// It comes from strangers: shown, never interpreted.
  final String name;
  final int sizeBytes;
  final String mimeType;
  final PhoneFileKind kind;
  final int completedAtMs;
}
