import 'dart:io';

import '../models/lan_interface.dart';
import 'pairing_link.dart';

/// The name fragments that mark a virtual interface (protocol, §6.2): Docker,
/// Parallels, VMware and VirtualBox crowd the RFC 1918 space, and one of their
/// addresses in the link takes the phone nowhere.
const List<String> virtualInterfaceMarkers = [
  'docker',
  'br-',
  'veth',
  'vmnet',
  'vboxnet',
  'vethernet',
  'bridge',
  'vnic',
  'vmware',
  'virtualbox',
];

/// True if [name] contains, ignoring case, one of the
/// [virtualInterfaceMarkers].
bool isVirtualInterface(String name) {
  final lower = name.toLowerCase();
  return virtualInterfaceMarkers.any(lower.contains);
}

/// The addresses to put in the link (§6.2): the private IPv4 addresses of the
/// non-virtual interfaces, in `index` order, without duplicates, at most
/// [maxPairingHosts]. Loopback and link-local are not RFC 1918, so they stay
/// out on their own.
List<String> pairingHosts(List<LanInterface> interfaces) {
  final ordered = [...interfaces]..sort((a, b) => a.index.compareTo(b.index));
  final hosts = <String>[];
  for (final interface in ordered) {
    if (isVirtualInterface(interface.name)) continue;
    for (final address in interface.ipv4Addresses) {
      if (isPrivateIpv4(address) && !hosts.contains(address)) {
        hosts.add(address);
      }
    }
  }
  return hosts.take(maxPairingHosts).toList();
}

/// This computer's interfaces, read from `dart:io`. The shell around
/// [pairingHosts]: not tested, because it depends on the network cards of
/// whoever runs the suite.
Future<List<LanInterface>> systemLanInterfaces() async {
  final interfaces = await NetworkInterface.list(
    type: InternetAddressType.IPv4,
  );
  return [
    for (final interface in interfaces)
      LanInterface(
        name: interface.name,
        index: interface.index,
        ipv4Addresses: [
          for (final address in interface.addresses) address.address,
        ],
      ),
  ];
}
