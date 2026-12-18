import 'dart:convert';

import '../lan_protocol.dart';
import '../models/pairing_announce.dart';
import '../pairing_crypto.dart';
import 'pairing_link.dart';

/// The pairing listener's only path (protocol, §6.4).
const String announcePath = '${LanProtocol.apiPrefix}/pairing/announce';

/// The longest body the listener accepts.
const int maxAnnounceBodyBytes = 4096;

/// What to answer a request that reached the pairing listener.
sealed class AnnounceVerdict {
  const AnnounceVerdict();
}

/// `204`: the announce is good; the listener closes and the token is claimed.
final class AnnounceAccepted extends AnnounceVerdict {
  const AnnounceAccepted(this.announce);

  final PairingAnnounce announce;
}

/// An error with the §10 envelope. With `405` the response carries `Allow: POST`.
final class AnnounceRejected extends AnnounceVerdict {
  const AnnounceRejected(this.status, this.code);

  final int status;
  final String code;
}

final RegExp _hex64 = RegExp(r'^[0-9a-f]{64}$');

/// Decides the answer to a listener request (§6.4), in the contract's order:
/// path, method, body, the fields' format, and only last the MAC, compared in
/// constant time. [body] is the bytes read, at most `maxAnnounceBodyBytes +
/// 1`: one more is enough to tell it is too long.
AnnounceVerdict decideAnnounce({
  required String method,
  required String path,
  required List<int> body,
  required List<int> secret,
}) {
  if (path != announcePath) return const AnnounceRejected(404, 'not_found');
  if (method != 'POST') {
    return const AnnounceRejected(405, 'method_not_allowed');
  }
  const badRequest = AnnounceRejected(400, 'bad_request');
  if (body.length > maxAnnounceBodyBytes) return badRequest;
  final Object? json;
  try {
    json = jsonDecode(utf8.decode(body));
  } on FormatException {
    return badRequest;
  }
  if (json is! Map<String, Object?>) return badRequest;
  final host = json['host'];
  final port = json['port'];
  final fingerprint = json['fingerprint'];
  final name = json['name'];
  final mac = json['mac'];
  // `port` must be a JSON integer: `jsonDecode` gives a `double` for
  // `4714.0`, and a `double` does not pass here.
  if (host is! String ||
      !isPrivateIpv4(host) ||
      port is! int ||
      port < 1 ||
      port > 65535 ||
      fingerprint is! String ||
      !_hex64.hasMatch(fingerprint) ||
      mac is! String ||
      !_hex64.hasMatch(mac) ||
      name is! String ||
      name.isEmpty ||
      sanitizeDeviceName(name) != name) {
    return badRequest;
  }
  final expected = announceMac(
    secret: secret,
    host: host,
    port: port,
    fingerprint: fingerprint,
    name: name,
  );
  if (!constantTimeEquals(mac, expected)) {
    return const AnnounceRejected(403, 'pairing_proof_invalid');
  }
  return AnnounceAccepted(
    PairingAnnounce(
      host: host,
      port: port,
      fingerprint: fingerprint,
      name: name,
      mac: mac,
    ),
  );
}
