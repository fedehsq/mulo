import 'dart:io';

import 'package:multicast_dns/multicast_dns.dart';

import '../models/lan_service_address.dart';

/// Browses the network for a DNS-SD service type: the seam where a test
/// replaces it under `PhoneDiscoveryService`.
abstract interface class LanServiceBrowser {
  /// The IPv4 addresses and ports announced for [serviceType]
  /// (`_amule-lan._tcp`).
  Future<List<LanServiceAddress>> browse(String serviceType);
}

/// [LanServiceBrowser] over `multicast_dns`: PTR, then SRV, then the A records.
///
/// A records only, never AAAA (§11): the phone listens on its Wi-Fi IPv4
/// address. One client per browse, stopped at the end: keeping one open means
/// a multicast UDP socket for the app's whole life, for a browse needed only
/// after an address change. The shell is not tested on the machine running the
/// suite, which may have no multicast: the decision about what to try lives in
/// `PhoneDiscoveryService`.
class MulticastDnsBrowser implements LanServiceBrowser {
  const MulticastDnsBrowser({this.timeout = const Duration(seconds: 3)});

  /// How long to wait for the answers to each query.
  final Duration timeout;

  @override
  Future<List<LanServiceAddress>> browse(String serviceType) async {
    final client = MDnsClient();
    await client.start();
    try {
      final found = <LanServiceAddress>{};
      final pointers = await client
          .lookup<PtrResourceRecord>(
            ResourceRecordQuery.serverPointer('$serviceType.local'),
            timeout: timeout,
          )
          .toList();
      for (final pointer in pointers) {
        final services = await client
            .lookup<SrvResourceRecord>(
              ResourceRecordQuery.service(pointer.domainName),
              timeout: timeout,
            )
            .toList();
        for (final service in services) {
          final addresses = await client
              .lookup<IPAddressResourceRecord>(
                ResourceRecordQuery.addressIPv4(service.target),
                timeout: timeout,
              )
              .toList();
          for (final record in addresses) {
            if (record.address.type == InternetAddressType.IPv4) {
              found.add(
                LanServiceAddress(record.address.address, service.port),
              );
            }
          }
        }
      }
      return found.toList();
    } finally {
      client.stop();
    }
  }
}
