/// One of the client's network interfaces, reduced to the facts needed to
/// choose the link's addresses (protocol, §6.2).
///
/// Plain types on purpose: the choice is a pure function, tested without
/// network cards; whoever reads `NetworkInterface.list()` converts to these.
class LanInterface {
  const LanInterface({
    required this.name,
    required this.index,
    required this.ipv4Addresses,
  });

  final String name;
  final int index;
  final List<String> ipv4Addresses;
}
