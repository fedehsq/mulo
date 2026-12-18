/// The phone's answer to a successful `claim` (protocol, §6.5).
class PairingClaim {
  const PairingClaim({required this.token, required this.clientId});

  /// 64 lowercase hex characters: sent only to the pinned certificate.
  final String token;
  final String clientId;
}
