import 'phone_info.dart';

/// Where `PhoneDiscoveryService` found a paired phone (§11).
sealed class PhoneLocation {
  const PhoneLocation();
}

/// The phone answers with the pinned certificate, at that address.
final class PhoneFound extends PhoneLocation {
  const PhoneFound({
    required this.host,
    required this.port,
    required this.info,
  });

  final String host;
  final int port;
  final PhoneInfo info;
}

/// The phone is there, but revoked the pairing (`401`): no longer paired.
final class PhoneRevoked extends PhoneLocation {
  const PhoneRevoked();
}

/// No address showed the pinned certificate: phone not found. This
/// includes a reset phone, which has a new certificate and cannot be told
/// apart from another device (§3).
final class PhoneNotFound extends PhoneLocation {
  const PhoneNotFound();
}
