# Changelog

## Unreleased

- The phone's server in Dart (`LanShareService`, `src/server/`), for a
  phone whose native side only terminates TLS (the iPhone): the protocol's
  decisions, a loopback server behind the native front, the upload policy
  through `LanServeBandwidth`, and the iOS network id.

## 0.1.0

- First version: the client side of home sharing, version 1 of the protocol
  (`LanProtocol`). Pairing by QR code (`parsePairingLink`,
  `PairingOfferService`, `decidePairingOffer`, `PairingListenerService`), the
  certificate-pinned HTTPS client (`PinnedHttpClientFactory`,
  `PhoneApiClient`), discovery after an address change over `multicast_dns`
  (`PhoneDiscoveryService`), the loopback proxy for a media player
  (`LanStreamProxy`), one exception per protocol error, and the protocol
  fixtures' loader in `testing.dart`.
