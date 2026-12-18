/// Sharing a phone's finished files on the home network: the client side and
/// the rules both sides share (`docs/plans/home_streaming_protocol.md`). QR
/// pairing, an HTTPS client pinned to the phone's certificate, finding the
/// phone again after an address change, and a loopback proxy for mpv.
///
/// The phone's server is here for the iPhone, behind the engine plugin's
/// native TLS front (`LanShareService`); the Android phone's is Kotlin, in the
/// engine plugin.
library;

export 'models.dart';
export 'src/lan_protocol.dart';
export 'src/observable_value.dart' show ObservableValue;
export 'src/server/lan_serve_ports.dart' show LanServeBandwidth, LanServeFront;
export 'src/server/lan_share_service.dart' show LanShareService;
export 'src/services/lan_interfaces.dart' show systemLanInterfaces;
export 'src/services/pairing_link.dart'
    show parsePairingLink, parsePairingQuery, sanitizeDeviceName;
export 'src/services/pairing_listener_service.dart'
    show PairedPhoneStore, PairingListenerService, pairingListenerLifetime;
export 'src/services/pairing_offer_decision.dart' show decidePairingOffer;
export 'src/services/pairing_offer_service.dart' show PairingOfferService;
export 'src/services/phone_discovery_service.dart' show PhoneDiscoveryService;
export 'src/transport/lan_stream_proxy.dart' show LanStreamProxy;
export 'src/transport/multicast_dns_browser.dart'
    show LanServiceBrowser, MulticastDnsBrowser;
export 'src/transport/phone_api_client.dart' show PhoneApiClient;
export 'src/transport/pinned_http_client.dart'
    show PinnedHttpClient, PinnedHttpClientFactory;
