/// An `ip:port` address typed by hand: an eD2k server to add, a Kad node to
/// start from.
///
/// IPv4 in four octets only: it is the only form amuleapi accepts for a Kad
/// node, and for a server the only one it can also find again (connecting by
/// address does not resolve names). One rule for both fields.
class NetworkEndpoint {
  const NetworkEndpoint({required this.ip, required this.port});

  final String ip;
  final int port;

  /// `ip:port`, as `POST /api/v1/servers` wants it.
  String get address => '$ip:$port';

  static final RegExp _shape = RegExp(r'^(\d{1,3}(?:\.\d{1,3}){3}):(\d{1,5})$');

  /// `null` if [text] is not an IPv4 followed by a port between 1 and 65535.
  /// Spaces at the sides are tolerated: they come with copy and paste.
  static NetworkEndpoint? tryParse(String text) {
    final match = _shape.firstMatch(text.trim());
    if (match == null) return null;
    final octets = match.group(1)!.split('.').map(int.parse);
    if (octets.any((octet) => octet > 255)) return null;
    final port = int.parse(match.group(2)!);
    if (port < 1 || port > 65535) return null;
    // Rewritten without leading zeros: `010` is ambiguous, and amuleapi would
    // normalise it anyway.
    return NetworkEndpoint(ip: octets.join('.'), port: port);
  }
}
