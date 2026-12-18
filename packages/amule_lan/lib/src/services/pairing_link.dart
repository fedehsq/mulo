import 'dart:convert';

import '../models/pairing_offer.dart';

/// The most addresses a link carries: six still fit in a small QR (protocol,
/// §6.2).
const int maxPairingHosts = 6;

// How long a name may be, in UTF-16 units (§6.2).
const int _maxNameUnits = 64;

/// Cleans a device name (§6.2): the same function on both sides, for the
/// link's `n` and the announce's `name`.
///
/// Drops control characters (`U+0000–U+001F`, `U+007F–U+009F`), trims a fixed
/// set of spaces from both ends — not a platform's set, which differs between
/// Dart and Kotlin —, keeps at most 64 UTF-16 units without leaving an
/// unpaired high surrogate at the end, and trims the tail again.
String sanitizeDeviceName(String raw) {
  final kept = [
    for (final unit in raw.codeUnits)
      if (!_isControl(unit)) unit,
  ];
  var start = 0;
  var end = kept.length;
  while (start < end && _isTrimmed(kept[start])) {
    start++;
  }
  while (end > start && _isTrimmed(kept[end - 1])) {
    end--;
  }
  if (end - start > _maxNameUnits) end = start + _maxNameUnits;
  // Dropped even without a cut, as in Kotlin: an unpaired high surrogate at
  // the end is not a character, and both sides must produce the same name.
  if (end > start && _isHighSurrogate(kept[end - 1])) end--;
  while (end > start && _isTrimmed(kept[end - 1])) {
    end--;
  }
  return String.fromCharCodes(kept, start, end);
}

bool _isControl(int unit) => unit <= 0x1F || (unit >= 0x7F && unit <= 0x9F);

bool _isHighSurrogate(int unit) => unit >= 0xD800 && unit <= 0xDBFF;

bool _isTrimmed(int unit) =>
    unit == 0x20 ||
    unit == 0xA0 ||
    unit == 0x1680 ||
    (unit >= 0x2000 && unit <= 0x200A) ||
    unit == 0x2028 ||
    unit == 0x2029 ||
    unit == 0x202F ||
    unit == 0x205F ||
    unit == 0x3000 ||
    unit == 0xFEFF;

final RegExp _ipv4 = RegExp(
  r'^(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,2})$',
);

/// The four octets of an IPv4 address in dotted decimal without leading
/// zeros; `null` for any other form.
List<int>? parseIpv4(String text) {
  final match = _ipv4.firstMatch(text);
  if (match == null) return null;
  final octets = [for (var i = 1; i <= 4; i++) int.parse(match.group(i)!)];
  return octets.every((octet) => octet <= 255) ? octets : null;
}

/// True for an IPv4 address of the §6.2 grammar in the RFC 1918 space
/// (`10/8`, `172.16/12`, `192.168/16`): a link pointing elsewhere is rejected
/// before any screen.
bool isPrivateIpv4(String text) {
  final octets = parseIpv4(text);
  if (octets == null) return false;
  return octets[0] == 10 ||
      (octets[0] == 172 && octets[1] >= 16 && octets[1] <= 31) ||
      (octets[0] == 192 && octets[1] == 168);
}

final RegExp _port = RegExp(r'^[1-9][0-9]{0,4}$');
final RegExp _secret = RegExp(r'^[0-9a-f]{32}$');

/// Parses a whole link, `<scheme>://lan/pair?…` (§6.2); `null` if it does not
/// follow the grammar. The scheme and the host are compared ignoring case.
PairingOffer? parsePairingLink(String link, String scheme) {
  // By hand, not with `Uri.parse`: `Uri` normalizes — a `%zz` becomes
  // `%25zz`, a `/./pair` becomes `/pair` — and the contract wants the link
  // exactly as it arrived.
  final match = _link.firstMatch(link);
  if (match == null) return null;
  if (match.group(1)!.toLowerCase() != scheme.toLowerCase() ||
      // An authority that is `lan` and nothing else: no user, no port.
      match.group(2)!.toLowerCase() != 'lan' ||
      match.group(3) != '/pair') {
    return null;
  }
  return parsePairingQuery(match.group(4)!);
}

// Scheme, authority, path and query; no fragment.
final RegExp _link = RegExp(
  r'^([A-Za-z][A-Za-z0-9+.\-]*)://([^/?#]*)([^?#]*)\?([^#]*)$',
);

/// Parses a link's raw query (§6.2): the router sees only `/pair?…` and calls
/// this. `null` if it does not follow the grammar.
///
/// Split like `Uri.splitQueryString` (`+` is a space, `%XX` is UTF-8), but
/// keeping *every* value of a key: `splitQueryString` keeps the last one, and
/// a repeated key must reject the link.
PairingOffer? parsePairingQuery(String rawQuery) {
  final values = <String, List<String>>{};
  try {
    for (final element in rawQuery.split('&')) {
      if (element.isEmpty) continue;
      final equals = element.indexOf('=');
      final key = equals < 0 ? element : element.substring(0, equals);
      final value = equals < 0 ? '' : element.substring(equals + 1);
      values.putIfAbsent(_decode(key), () => []).add(_decode(value));
    }
  } on FormatException {
    return null;
  } on ArgumentError {
    // A `%` not followed by two hex digits.
    return null;
  }
  String? only(String key) {
    final all = values[key];
    return all != null && all.length == 1 ? all.single : null;
  }

  final version = only('v');
  final hostList = only('h');
  final portText = only('p');
  final secret = only('s');
  final rawName = only('n');
  if (version != '1' ||
      hostList == null ||
      portText == null ||
      secret == null ||
      rawName == null) {
    return null;
  }
  final hosts = hostList.split(',');
  if (hosts.length > maxPairingHosts ||
      hosts.toSet().length != hosts.length ||
      !hosts.every(isPrivateIpv4)) {
    return null;
  }
  if (!_port.hasMatch(portText)) return null;
  final port = int.parse(portText);
  if (port > 65535) return null;
  if (!_secret.hasMatch(secret)) return null;
  final name = sanitizeDeviceName(rawName);
  if (name.isEmpty) return null;
  return PairingOffer(
    version: 1,
    hosts: hosts,
    port: port,
    secret: secret,
    name: name,
  );
}

// `decodeQueryComponent` with a UTF-8 decoder that refuses malformed bytes:
// invalid UTF-8 rejects the link instead of becoming `U+FFFD`.
String _decode(String component) =>
    Uri.decodeQueryComponent(component, encoding: const Utf8Codec());

/// Writes the link (§6.2), byte for byte as the contract wants it: keys in the
/// order `v, h, p, s, n`, and the name encoded byte by byte from UTF-8,
/// keeping only `A–Z a–z 0–9 - . _ ~`, with uppercase `%XX`.
String buildPairingLink({
  required String scheme,
  required List<String> hosts,
  required int port,
  required String secret,
  required String name,
}) =>
    '$scheme://lan/pair?v=1&h=${hosts.join(',')}&p=$port&s=$secret'
    '&n=${_encodeName(name)}';

String _encodeName(String name) {
  final out = StringBuffer();
  for (final byte in utf8.encode(name)) {
    if (_isUnreserved(byte)) {
      out.writeCharCode(byte);
    } else {
      out
        ..write('%')
        ..write(byte.toRadixString(16).toUpperCase().padLeft(2, '0'));
    }
  }
  return out.toString();
}

bool _isUnreserved(int byte) =>
    (byte >= 0x41 && byte <= 0x5A) ||
    (byte >= 0x61 && byte <= 0x7A) ||
    (byte >= 0x30 && byte <= 0x39) ||
    byte == 0x2D ||
    byte == 0x2E ||
    byte == 0x5F ||
    byte == 0x7E;
