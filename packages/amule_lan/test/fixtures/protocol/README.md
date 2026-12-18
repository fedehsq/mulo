# Protocol fixtures

These files are the contract of the LAN sharing protocol, phase 1
(`docs/plans/home_streaming_protocol.md`). Both implementations are tested
against them:

- the Dart client, `packages/amule_lan`, which reads them by relative path
  from `dart test`;
- the phone's Kotlin server, `packages/amule_engine/android`, whose JUnit
  suite gets this folder's parent as a test resource directory and reads
  `protocol/...` from the classpath;
- the iPhone's Dart server, this package's `lib/src/server/` (behind the
  engine plugin's Swift TLS front, `docs/plans/ios.md`), from the same
  `dart test`. Below, «the server» is both phones' servers: Kotlin and Dart.

A protocol change changes a fixture first, and both suites read it. Never
edit a hash, MAC, id or link by hand: recompute it. Every case here was
computed by a script, not copied.

JSON documents (requests, responses, errors) are compared structurally: key
order and whitespace do not matter. In `errors/`, `message` is a sample;
tests check `code`, the status, and that `message` is a non-empty string.
Strings that feed a hash, a MAC, a header or a link are compared byte for
byte.

| File | Read by | Spec |
|---|---|---|
| `pairing/vectors.json` | both: link, announce `mac`, claim `proof`, token hash | §6.4–6.6 |
| `pairing/links.json` | Dart: `parsePairingLink`, `buildPairingLink` | §6.2 |
| `pairing/name_vectors.json` | both: `sanitizeDeviceName` | §6.2, §6.4 |
| `pairing/interface_vectors.json` | Dart: interfaces left out of `h` | §6.2 |
| `pairing/offer_vectors.json` | Dart: `decidePairingOffer` | §6.3 |
| `pairing/announce_vectors.json` | Dart: the pairing listener's checks; Kotlin: the announce it sends | §6.4 |
| `pairing/claim_request.json`, `claim_response.json` | both | §6.5 |
| `auth/header_vectors.json` | the server: header parsing, token hash; Dart client: header building | §7 |
| `info_response.json` | both | §9 |
| `files/list_response.json` | Dart: decoding and skipping | §9 |
| `files/list_expectations.json` | Dart client: the ids kept, in order; the server: encoding (`phoneFiles` → `encodedFiles`) | §9 |
| `files/id_vectors.json` | the server: file ids | §9.1 |
| `files/media_vectors.json` | the server: allow-list; Dart client: `PreviewFormat` from the name | §9.1 |
| `content/range_vectors.json` | the server: range decision; Dart client: proxy relay | §9 |
| `routing/order_vectors.json` | the server: request handling order | §8, §6.5 |
| `network/id_vectors.json` | Kotlin: bind address, `wifiPrefix`, network id | §4.1, §4.2 |
| `network/ios_id_vectors.json` | the Dart server: `wifiPrefix`, network id, the iOS recipe (`amule-lan-net-ios-v1`) | §4.2, `docs/plans/ios.md` §6 |
| `upload/policy_vectors.json` | the server: `decideUpload` | §5.5 |
| `errors/<code>.json` | both: one file per error code | §10 |
