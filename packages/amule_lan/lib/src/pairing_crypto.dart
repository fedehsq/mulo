import 'dart:convert';

import 'package:crypto/crypto.dart';

/// A certificate's fingerprint: the SHA-256 of the leaf's DER, 64 hex digits
/// (protocol, §2). It is the pin.
String certificateFingerprint(List<int> der) => sha256.convert(der).toString();

/// The announce's HMAC (§6.4), keyed with the link's secret `S`. The port is
/// written in decimal.
String announceMac({
  required List<int> secret,
  required String host,
  required int port,
  required String fingerprint,
  required String name,
}) => Hmac(sha256, secret)
    .convert(
      utf8.encode('amule-lan-announce-v1\n$host\n$port\n$fingerprint\n$name'),
    )
    .toString();

/// The `claim`'s proof (§6.5): whoever can compute it knows `S`.
String claimProof({required List<int> secret, required String fingerprint}) =>
    Hmac(
      sha256,
      secret,
    ).convert(utf8.encode('amule-lan-claim-v1\n$fingerprint')).toString();

/// The SHA-256 of a token's 64 ASCII bytes (§7): what the phone keeps instead
/// of the token.
String tokenSha256(String token) =>
    sha256.convert(ascii.encode(token)).toString();

/// The bytes of a lowercase hex string of even length.
List<int> hexBytes(String hex) => [
  for (var i = 0; i < hex.length; i += 2)
    int.parse(hex.substring(i, i + 2), radix: 16),
];

/// The lowercase hex string of [bytes].
String hexOf(List<int> bytes) =>
    bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

/// Compares [given] with [expected] in a time that does not depend on where
/// they differ, so a MAC, a proof or a token cannot be guessed one character
/// at a time.
bool constantTimeEquals(String given, String expected) {
  if (given.length != expected.length) return false;
  var difference = 0;
  for (var i = 0; i < given.length; i++) {
    difference |= given.codeUnitAt(i) ^ expected.codeUnitAt(i);
  }
  return difference == 0;
}
