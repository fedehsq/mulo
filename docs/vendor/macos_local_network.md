# macOS Local Network permission: what it blocks, and when

Home sharing makes the desktop app talk to a phone on the home network:
the phone's announce arrives at the app's pairing listener
(`PairingListenerService`, `amule_lan`), and the app then claims the token
from the phone over TLS and streams from it (the pinned client,
`PinnedHttpClientFactory`). Since macOS 15 an app needs the person's consent
for the local network; the runner declares
`NSLocalNetworkUsageDescription` and `NSBonjourServices`
(`_amule-lan._tcp`) in `Info.plist` for it. What was seen on 2026-11-16, on a
MacBook running the app's debug build (ad-hoc signed) and a Samsung Galaxy
A15 (Android 14).

## Outgoing connections fail until the person answers

- The first pairing failed. The phone's announce — inbound, to the Mac's
  listener — arrived; the Mac's claim to the phone — **outgoing**, to a LAN
  address — failed, and the screen said «Il telefono ha risposto, ma poi non
  sono riuscito a raggiungerlo» (`phonePairingUnreachable`). At that moment
  macOS's Local Network prompt was on screen: outgoing connections to the
  local network fail until the person answers — they are not held until
  then.
- After «Consenti», a new QR paired at once.

What the code does because of it: the client retries the claim for up to
20 s (`claimRetryBudget`, the delays in `claimRetryDelay`, in
`pairing_listener_service.dart`), so a person who answers the prompt in
time is paired without a new code. Only connection failures are retried —
never a certificate that does not match, nor the phone's refusal. Past that
the failure is `PairingFailure.unreachable`, and its text tells the person
to allow local-network access if the computer asked for it, then to show a
new code and try again («Se il computer ha chiesto l'accesso alla rete
locale, consentilo; poi mostra un nuovo codice e riprova.») — which, after
«Consenti», works. Only the first
pairing on a Mac meets it: the answer is remembered for the app (with an
ad-hoc signature, possibly not across rebuilds — not observed).

To reproduce: on a Mac where the app has never asked for the local
network, open «Sul telefono» › pair, scan the QR with the phone, and leave
the prompt unanswered until the claim fails.

## Not verified

- `multicast_dns` from inside the app behind this permission: finding a
  phone again by its DNS-SD record after its address changed
  (`PhoneDiscoveryService`). Only `dns-sd` from Terminal was used (see
  [android_lan_server.md](android_lan_server.md)), and Terminal is not the
  app.
- macOS's application firewall, when on: it should ask once to accept the
  listener's connections. Not observed.
