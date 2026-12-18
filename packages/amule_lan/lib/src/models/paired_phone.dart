/// A paired phone, as the client stores it (protocol, §6.5).
class PairedPhone {
  const PairedPhone({
    required this.pin,
    required this.token,
    required this.name,
    required this.lastHost,
    required this.lastPort,
    required this.pairedAtMs,
  });

  /// Reads it from [json], as [toJson] wrote it. Throws [FormatException] if
  /// a field is missing or has the wrong type: whoever stores the pairings
  /// decides what to do about it.
  factory PairedPhone.fromJson(Map<String, Object?> json) {
    T field<T>(String key) => switch (json[key]) {
      final T value => value,
      _ => throw FormatException('field $key missing or of the wrong type'),
    };
    return PairedPhone(
      pin: field<String>('pin'),
      token: field<String>('token'),
      name: field<String>('name'),
      lastHost: field<String>('lastHost'),
      lastPort: field<int>('lastPort'),
      pairedAtMs: field<int>('pairedAtMs'),
    );
  }

  /// The SHA-256 of the phone's certificate, 64 hex digits: the one thing
  /// that says «this is my phone», whatever address it answers on.
  final String pin;
  final String token;
  final String name;
  final String lastHost;
  final int lastPort;
  final int pairedAtMs;

  /// For the storage of whoever keeps the pairings. The keys are stable:
  /// changing one forgets the phones already paired.
  Map<String, Object?> toJson() => {
    'pin': pin,
    'token': token,
    'name': name,
    'lastHost': lastHost,
    'lastPort': lastPort,
    'pairedAtMs': pairedAtMs,
  };
}
