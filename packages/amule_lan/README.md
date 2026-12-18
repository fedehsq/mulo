# amule_lan

Pure Dart client for watching, on a computer or a TV, the finished audio and
video files of a phone that runs the [aMule](https://github.com/amule-org/amule)
engine, over the home network.

This package is the **client side** of a protocol, plus the Dart rules the
phone app applies to a scanned pairing link, and the **server** of an iPhone
(`LanShareService`): there the engine plugin
[`amule_engine`](../amule_engine) holds the key and
terminates TLS, and relays each connection to this package's server on the
loopback. The Android phone's server is Kotlin, in the plugin. The protocol both
sides follow is
[`docs/plans/home_streaming_protocol.md`](https://github.com/fedehsq/mulo/blob/main/docs/plans/home_streaming_protocol.md),
and the fixtures both test suites read are in
[`test/fixtures/protocol/`](https://github.com/fedehsq/mulo/tree/main/packages/amule_lan/test/fixtures/protocol).

What is inside:

- **Pairing by QR code**: the link format (`parsePairingLink`,
  `parsePairingQuery`), the phone-side offer and its decision
  (`PairingOfferService`, `decidePairingOffer`), and the client-side listener
  that receives the phone's HMAC-signed announce and claims a token
  (`PairingListenerService`, which saves the result through a
  `PairedPhoneStore` you implement — the token is a credential, keep it in a
  keychain). The secret travels only in the QR, never over the network.
- **A certificate-pinned HTTPS client** (`PinnedHttpClientFactory`,
  `PhoneApiClient`): no trusted roots, the SHA-256 of the phone's certificate
  compared in constant time, never tied to a host, no proxy.
- **Discovery** after an address change (`PhoneDiscoveryService`), over
  `multicast_dns`, IPv4 only.
- **A loopback proxy** for a media player that cannot pin a certificate
  (`LanStreamProxy`): plain HTTP on `127.0.0.1` with a random 128-bit token in
  the path, byte ranges passed through unchanged.

It depends on `crypto` and `multicast_dns` only, and runs on `dart:io`
(not on the web).

## Install

The packages are not on pub.dev: they are taken from this repository, with a
git dependency (pin a commit with `ref:` for a reproducible build).

```yaml
dependencies:
  amule_lan:
    git:
      url: https://github.com/fedehsq/mulo
      path: packages/amule_lan
```

## Usage

Once a phone is paired you hold its certificate pin, its token and its last
address. List its files and hand one to a player:

```dart
import 'package:amule_lan/amule_lan.dart';

Future<void> main() async {
  final http = const PinnedHttpClientFactory().create('<certificate pin>');
  final phone = PhoneApiClient(
    http: http,
    host: '192.168.1.20',
    port: LanProtocol.defaultPort,
    token: '<token from pairing>',
  );

  final files = await phone.files();
  final file = files.first;

  final proxy = LanStreamProxy();
  final url = await proxy.start(phone, file.id, extension: 'mkv');
  // Give `url` to a player (mpv, media_kit, …): it reads plain HTTP on the
  // loopback, and the proxy talks TLS to the pinned phone.

  await proxy.stop();
  http.close();
}
```

A command-line sample is in [example/main.dart](example/main.dart).

`package:amule_lan/models.dart` exports the models and exceptions only — the
library UI code should import. `package:amule_lan/testing.dart` loads the
protocol fixtures for this package's own suite: it reads them by a path
relative to the package's folder, so it is not meant for a dependent's tests.
The same fixtures are read by the Kotlin suite of the phone's server, in the
source repository.

## Tests

```sh
dart test
```

The fixtures are written by `tool/gen_protocol_fixtures.py`, which computes
hashes, MACs and links independently of both implementations.

## License

MIT — see [LICENSE](LICENSE).
