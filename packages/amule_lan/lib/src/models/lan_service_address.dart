/// An IPv4 address and a port found with DNS-SD (protocol, §11).
class LanServiceAddress {
  const LanServiceAddress(this.host, this.port);

  final String host;
  final int port;

  @override
  bool operator ==(Object other) =>
      other is LanServiceAddress && other.host == host && other.port == port;

  @override
  int get hashCode => Object.hash(host, port);
}
