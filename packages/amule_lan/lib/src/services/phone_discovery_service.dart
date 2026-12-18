import '../exceptions/lan_exception.dart';
import '../lan_protocol.dart';
import '../models/lan_service_address.dart';
import '../models/paired_phone.dart';
import '../models/phone_location.dart';
import '../transport/multicast_dns_browser.dart';
import '../transport/phone_api_client.dart';
import '../transport/pinned_http_client.dart';

/// The addresses to try after [lastAddress], in the order the browse found
/// them, without duplicates and without the one already tried (§11).
List<LanServiceAddress> discoveryCandidates(
  LanServiceAddress lastAddress,
  List<LanServiceAddress> browsed,
) => [
  for (final address in browsed.toSet())
    if (address != lastAddress) address,
];

/// Finds a paired phone after an address change (protocol, §11).
///
/// Tries the last address; if the phone is not there, browses the service
/// type with DNS-SD and tries each IPv4 address with the pinned client. A
/// different certificate only means «not my phone». It is never part of
/// pairing, and never re-pairs.
class PhoneDiscoveryService {
  PhoneDiscoveryService({
    required this._clients,
    required this._browser,
    this.serviceType = LanProtocol.serviceType,
  });

  final PinnedHttpClientFactory _clients;
  final LanServiceBrowser _browser;
  final String serviceType;

  /// Where [phone] answers. A [PhoneFound] carries the address that becomes
  /// the new `lastHost`/`lastPort`: saving it is up to whoever stores the
  /// pairings.
  Future<PhoneLocation> locate(PairedPhone phone) async {
    final http = _clients.create(phone.pin);
    try {
      final last = LanServiceAddress(phone.lastHost, phone.lastPort);
      final first = await _probe(http, phone, last);
      if (first != null) return first;
      final List<LanServiceAddress> browsed;
      try {
        browsed = await _browser.browse(serviceType);
      } on Exception {
        // Without multicast (or with the permission denied) it stays «not found».
        return const PhoneNotFound();
      }
      for (final address in discoveryCandidates(last, browsed)) {
        final location = await _probe(http, phone, address);
        if (location != null) return location;
      }
      return const PhoneNotFound();
    } finally {
      http.close();
    }
  }

  // The outcome at [address], or `null` if the phone is not there.
  Future<PhoneLocation?> _probe(
    PinnedHttpClient http,
    PairedPhone phone,
    LanServiceAddress address,
  ) async {
    final api = PhoneApiClient(
      http: http,
      host: address.host,
      port: address.port,
      token: phone.token,
    );
    try {
      final info = await api.info();
      return PhoneFound(host: address.host, port: address.port, info: info);
    } on LanUnauthorizedException {
      // The certificate was its own: the phone is there and revoked us.
      return const PhoneRevoked();
    } on LanException {
      return null;
    }
  }
}
