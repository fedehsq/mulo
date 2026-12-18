/// `GET /api/v1/info` (protocol, §9): also the proof that the phone is there.
class PhoneInfo {
  const PhoneInfo({
    required this.protocolVersions,
    required this.clientId,
    required this.clientName,
    required this.maxStreamsPerClient,
  });

  final List<int> protocolVersions;
  final String clientId;

  /// The name the phone knows this client by.
  final String clientName;
  final int maxStreamsPerClient;
}
