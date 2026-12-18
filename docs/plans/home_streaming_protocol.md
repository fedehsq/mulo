# Home streaming — protocol, phase 1

Status: **specification, implemented** (phase 1, tried on devices on
2026-11-16). The contract between the phone's
server (Kotlin, `packages/amule_engine/android/…`) and the client (the
pure-Dart package `packages/amule_lan`, used by the desktop app and the TV
app, `apps/tv`). The shared fixtures in
`packages/amule_lan/test/fixtures/protocol/` hold both sides to it. It
refines [home_streaming.md](home_streaming.md), phase 1: phone → desktop,
**finished audio/video files only**. Both sides are built from this page
alone; where it is silent, the side that has to guess asks. Revised twice on
2026-11-16 with the owner's answers and two independent reviews. The iPhone
serves too (2026-12-06, `docs/plans/ios.md`, section 19): its server is Dart,
`amule_lan`'s `src/server/`, behind a Swift TLS front with a Secure Enclave
key, and repeats this page's phone side; where iOS differs (the network id,
no notification, `foreground` read as the app held) that section says so.

Words: *phone* is the server, *client* the desktop or the TV app, *the
person* holds both. All hex is lowercase. Times are milliseconds since the
Unix epoch, sizes bytes, as JSON integers. Every secret, nonce and random id
comes from a CSPRNG: `SecureRandom` in Kotlin, `Random.secure()` in Dart.

## 1. Names and configuration

| Thing | Value | Owner |
|---|---|---|
| Client package | `packages/amule_lan`, pure Dart, MIT | — |
| Protocol version / path prefix | `1` / `/api/v1` | `amule_lan`, `LanProtocol.version` |
| Phone port | `4714` | `LanProtocol.defaultPort`, passed by the **app** |
| DNS-SD service type | `_amule-lan._tcp` | `LanProtocol.serviceType`, passed by the app |
| Pairing link scheme | the app's (`Env.pairingScheme`, e.g. `mulo`) | the app only |

**Why `amule_lan`, not `amule_share`:** in aMule «shared files» are what
`amuled` publishes on eD2k/Kad (CLAUDE.md, *Platforms*). *LAN* says where it
reaches and carries no app identity.

**The plugin knows no default and does not depend on `amule_lan`.**
`AmuleEngineConfig` gains `lanShare: AmuleLanShareConfig?`. `null` means the
feature does not exist for this host: the gateway reports it as unavailable
(§13). Its fields are all required. The app fills them from `amule_lan`'s
constants in `lib/config/engine_config.dart`, as it passes `export.folderName`:

| Field | App value | Use |
|---|---|---|
| `port` | `LanProtocol.defaultPort` | the phone's listener |
| `serviceType` | `LanProtocol.serviceType` | NSD registration |
| `streamUploadCapKibps` | `100` | §5.5 |

They reach Kotlin with `configure` and are persisted in `AmuleEngineConfigStore`
(`AmuleEngineConfig.kt`): a sticky restart starts the listener with no Dart.
The scheme is not here, because the plugin never sees the link (§6.2).

## 2. Phone transport

- **TLS 1.3 only.** The server socket gets `enabledProtocols =
  ["TLSv1.3"]` explicitly: Conscrypt's `SSLContext.getInstance("TLSv1.3")`
  still enables 1.2. No cipher-suite list of ours. HTTP/1.1 is written by
  hand over `SSLServerSocket` (no NanoHTTPD, per the plan). There is no plain
  HTTP on the phone.
- **Key:**
  - EC P-256 in `AndroidKeyStore`, alias `amule_engine_lan_tls`, not
    exportable, purpose `SIGN`.
  - `setDigests(DIGEST_NONE, DIGEST_SHA256)`: Conscrypt signs TLS handshakes
    with `NONEwithECDSA`.
  - The certificate is the self-signed one the keystore generates with the
    key, subject `CN=amule-lan` (neutral, no app identity).
  - Validity runs from 2000-01-01 to 2100-01-01. The client ignores the
    dates, but a TLS stack that rejects an expired self-signed certificate
    before calling back would end every pairing on that date.
  - The certificate chain the server presents is exactly that leaf.
- **Key manager:** `KeyManagerFactory.getInstance(default).init(androidKeyStore,
  null)` over the loaded `AndroidKeyStore`. It is the simpler choice, and it
  must be verified on the device. If it does not offer the keystore key to
  Conscrypt, fall back to a small `X509ExtendedKeyManager` that returns the
  one alias, its `PrivateKey` and `getCertificateChain(alias)`.
- **Identity loss:** if the key is missing at start (app data cleared,
  keystore wiped), the phone creates a new key and, in the same step and
  before the listener opens, deletes the clients file (§7) and the networks
  file (§4.2).
- **Fingerprint:** `SHA-256(DER of the leaf certificate)`, 64 hex.
- **Port:** the fixed `config.port`. If it cannot be bound, the listener does
  not run, with reason `bindFailed`. There is no fallback port.
- **Bind address:** the Wi-Fi IPv4 address chosen in §4.1, never the
  wildcard.
- **Versioning:** the major version is in the path. An unsupported `/api/vN`
  gets `404 unsupported_version` (§8). Within a version, changes are additive
  only. Clients ignore unknown fields and skip unknown enum values where §9
  says so. The phone ignores unknown request fields.

## 3. Client transport (pinned)

- `dart:io` `HttpClient` with `SecurityContext(withTrustedRoots: false)`, so
  validation always fails and `badCertificateCallback` is always called. The
  callback returns `true` only if `SHA-256(cert.der)` equals the pin, compared
  in constant time. The pin is **never tied to a host**.
- `findProxy` returns `'DIRECT'`. One client per paired phone, built by the
  factory `bootstrap()` injects (§14).
- **Wrong certificate.** If the callback refuses, the handshake fails with a
  `HandshakeException` after the callback said no, which is how this case is
  told apart from a network error. It means only «this address is not my
  phone». The client then goes on with discovery (§11). If no address
  presents the pinned certificate, the client reports «telefono non trovato»
  with the hint «se hai ripristinato il telefono o reinstallato l'app, scansiona
  un nuovo QR». A different certificate at the last address cannot tell a
  reset phone from another device that took the address, so there is no
  separate state. The client never re-pairs silently, never relaxes the
  check, and never sends the token to a certificate that does not match: the
  token goes out only after the handshake accepted the pin.

## 4. Network: which Wi-Fi, which networks, which permission

### 4.1 Tracking the Wi-Fi network

The service registers its own callback,
`registerNetworkCallback(NetworkRequest{TRANSPORT_WIFI, NET_CAPABILITY_NOT_VPN})`.
It does not use the default-network callback, because the default network
may be cellular or a VPN while the Wi-Fi is still up. From that network's
`LinkProperties`:

- **The IPv4 address**: among its IPv4 `LinkAddress`es (order not
  guaranteed), the one with the numerically lowest address. Its address is the
  bind address.
- **`wifiPrefix`**: that address's prefix, written `"a.b.c.d/n"` with the
  host bits masked (`192.168.1.37/24` → `"192.168.1.0/24"`). It is reported to
  Dart whenever Wi-Fi IPv4 is up, even when the listener is off.
- **The inputs of the network id** (§4.2).

A Wi-Fi network with no IPv4 gives `noIpv4`. The existing default-network
callback stays as it is (`AmuleForegroundService.kt:388-431`): its
`onAvailable`/`onCapabilitiesChanged` call `applyNetwork`, while its
`onLinkPropertiesChanged`/`onLost` deal only with port mapping.

### 4.2 Known networks: a convenience filter, not a security boundary

The phone shares **only on Wi-Fi networks where a QR pairing completed**.
Anywhere else the listener does not run and NSD is not registered. The reason
is `unknownNetwork`, and the app says it plainly: «Condivisione in pausa:
questa rete non è tra quelle dove hai abbinato un dispositivo». A network is
added **only** by completing a QR pairing on it. There is no «share here
too» button.

**This is not where security lives.** Security is the 256-bit token over
pinned TLS (§7). The filter only keeps a phone quiet on networks it has no
reason to serve. The id uses no new permission: reading the SSID or BSSID
needs location permission with location turned on. It is derived from the
Wi-Fi network's `LinkProperties`, which need only `ACCESS_NETWORK_STATE`, a
permission the plugin already declares.

```text
canonical = join("\n", [prefix,     // §4.1's wifiPrefix, host bits masked: "192.168.1.0/24"
                        gateway,    // first RouteInfo in getRoutes() with isDefaultRoute()
                                    //   and an Inet4Address gateway that is not 0.0.0.0; "" if none
                        dhcp,       // getDhcpServerAddress() (API 30+); null or 0.0.0.0 → ""; API 29 → ""
                        dns,        // getDnsServers(), IPv4 only, de-duplicated, sorted numerically, comma-joined
                        domains])   // getDomains() as returned (space-separated), "" if null
networkId = hex(SHA-256("amule-lan-net-v1\n" ‖ UTF-8(canonical)))
```

Example: `192.168.1.0/24`, with gateway, DHCP and DNS all `192.168.1.1` and
no domains → `8d887803ee6df1f663d37aa0860f2a8fe8f9b834015106623d4c9ec772218b30`.

**What it is worth:**
- **Collisions are common.** ISP routers ship the same defaults
  (`192.168.1.0/24` or `192.168.0.0/24`, gateway, DHCP and DNS on `.1` or
  `.254`). A friend's or a café's network with the same router model can
  have the home network's id. Then sharing turns on there: an mDNS record
  and a TLS port answering `401`, no file list.
- **Android 29 differs from 30+.** API 29 has no DHCP server field, so the
  same network gets a different id there. Upgrading the phone from Android 10
  means scanning a QR again.
- **Changes look like a new network.** A router whose DHCP or DNS settings
  change looks new too. One QR scan fixes it.

Storage: `noBackupFilesDir/amule_engine_lan_networks.json`, written whole and
renamed (`AmuleDaemonRunner.writeAtomically`):

```json
{"networks":[{"id":"<64 hex>","addedAtMs":1763251200000}]}
```

A network is added when a claim succeeds on it (§6.5). Revoking a client
keeps the networks; revoking the **last** client deletes the file. Networks
are a property of the phone, not of a client, and with no clients nothing is
worth announcing anyway.

### 4.3 Android local-network permission — finding

- The target SDK is **36**: `android/app/build.gradle.kts:41` takes
  `flutter.targetSdkVersion`, which is 36 in Flutter 3.50
  (`FlutterExtension.kt:34`).
- Android's documentation
  (<https://developer.android.com/privacy-and-security/local-network-permission>,
  read 2026-11-16) says the protections are **enforced only for apps
  targeting API 37**. Below that, access «is implicitly granted using the
  INTERNET permission», and the app must not declare or request
  `ACCESS_LOCAL_NETWORK`.
- At 37, that page lists both incoming and outgoing TCP to the LAN, mDNS and
  `NsdManager` as needing it.

So nothing is needed today. At target 37 the phone will need
`ACCESS_LOCAL_NETWORK` (runtime, `NEARBY_DEVICES` group) for its listener,
its NSD registration and the announce (§6.4).

## 5. Lifecycle

### 5.1 When the listener runs

The listener runs only when all of these hold:

1. `lanShare != null`;
2. sharing is on (persisted on the Kotlin side, like `isStoppedByUser`);
3. the service is in the foreground (`foregroundDenied` false);
4. a Wi-Fi network with IPv4 is up (§4.1);
5. that network is known (§4.2), **or** a confirmed pairing is pending
   (§6.3).

In case 5's second branch, the listener runs on the unknown network only for
the pending pairing's life, and **without NSD registration**.

A pure function decides: `decideLanListener(facts) → Listen(address,
registerNsd: Boolean) | Off(reason)`, with
`reason ∈ {off, serviceStopped, noWifi, noIpv4, unknownNetwork, bindFailed}`.
`bindFailed` comes from the previous attempt. The service applies the result
on every Wi-Fi callback, toggle and start command. NSD registers after the
bind and unregisters before the close.

### 5.2 Start commands: «Ferma» stops everything

Today `decideStartCommand` (`AmuleDaemonDecisions.kt:166`) returns
`START_NOT_STICKY` for `STOP_BY_USER` and `STAY_STOPPED`
(`AmuleForegroundService.kt:115`, `:133`), and `STAY_STOPPED` calls
`stopSelf`. The new decision:

```text
decideStartCommand(foregroundDenied, hasConfig, isStopAction, isStopSharingAction,
                   isServeAction, stoppedByUser, sharingWanted,
                   isStickyRestart, engineWasWanted) =
  foregroundDenied           → IGNORE                                   (START_NOT_STICKY)
  isStopSharingAction        → STOP_SHARING                             (sticky iff engine wanted)
  isStopAction               → STOP_BY_USER                             (START_NOT_STICKY)
  isServeAction && !hasConfig → STAY_STOPPED                            (START_NOT_STICKY)
  !hasConfig                 → REFUSE_NO_CONFIG                         (START_NOT_STICKY)
  isServeAction              → SERVE_ONLY                               (START_STICKY)
  stoppedByUser && sharingWanted → SERVE_ONLY                           (START_STICKY)
  stoppedByUser              → STAY_STOPPED                             (START_NOT_STICKY)
  isStickyRestart && !engineWasWanted && sharingWanted → SERVE_ONLY     (START_STICKY)
  isStickyRestart && !engineWasWanted → STAY_STOPPED                    (START_NOT_STICKY)
  else                       → START                                    (START_STICKY)
```

- **`isStickyRestart`** is a null intent (the system restarting a killed
  service). **`engineWasWanted`** is persisted: set when an engine start is
  asked, cleared by «Ferma», by giving up and by a refused start. The
  serve-only service is sticky, and without these rows its restart started
  `amuled`. A foreground denied at `onCreate` reports a refused start only
  when an engine start was asked in this process.
- **`SERVE_ONLY`**: foreground notification, apply the listener, **no**
  `ensureStarted`. It does not stop an `amuled` that is already running.
  Afterwards `serviceNeeded(engineWanted, sharingWanted)`; if false,
  `stopSelf(startId)`.
- **`STOP_BY_USER`**: «Ferma» stops everything. It turns sharing off
  (`AmuleLanSharing.stopSharing`: persisted, a pending pairing cancelled,
  the listener closed), then `stopDaemonThenSelf`; after `amuled` stops the
  service stops unless `serviceNeeded(...)` — only a new start, or sharing
  turned on again meanwhile, keeps it. Never sticky. «Avvia» later does not
  turn sharing back on: the person does that in Settings, through
  `ACTION_SERVE`. (Until 2026-11-18 sharing survived «Ferma» and kept the
  service up, sticky: on the phone that read as an app that never closes.)
- **`STOP_SHARING`**: the notification action in serve-only mode. It sets
  sharing off (persisted), closes the listener, and then stops the service if
  the engine is not wanted. The bridge's `setLanSharing(false)` sends the same
  `ACTION_STOP_SHARING` intent while the service runs, so turning sharing off
  in the app in serve-only mode ends the service too.
- **`ACTION_SERVE` with no stored config** only stops the service, without
  `reportServiceRefused`: no engine start was asked for, so there is no
  refused start to report.
- **Turning sharing on while the service is down** (after «Ferma», or never
  started), or up with the engine not wanted (a «Ferma» still stopping,
  whose last command is not sticky; `sharingEnableServes`), uses an explicit
  `ACTION_SERVE` intent through
  `startForegroundService`, sent by the bridge's `setLanSharing(true)` and,
  when sharing is wanted, at every app resume. It never goes through the
  engine's start path. The app is in the foreground, so the start is allowed.
- **A sticky restart in the background is best effort.** On Android 12+ the
  system may deny foreground (`onCreate`, `AmuleForegroundService.kt:78-90`:
  `foregroundDenied`, `stopSelf`). The listener is then off until the app
  is opened again.

| Event | `amuled` | Service | Listener |
|---|---|---|---|
| «Ferma», sharing on | stops | stops | stops, sharing off |
| «Ferma», sharing off | stops | stops | — |
| Sharing turned on in Settings after «Ferma» | not started | serve-only (`ACTION_SERVE`) | starts |
| Notification action in serve-only mode | — | stops (`STOP_SHARING`) | stops, sharing off |
| Sharing turned off with the engine running | runs | stays | stops |
| Engine gives up (`stopAfterGivingUp`) | — | stops unless sharing is wanted | as «Ferma» |
| Sticky restart, stopped by the person, sharing turned on again | not started | serve-only (best effort) | starts with no Dart |
| Sticky restart, engine not wanted (gave up, refused, never asked), sharing on | not started | serve-only (best effort) | starts with no Dart |
| «solo Wi-Fi» suspends `amuled` | suspended | up (as today) | §5.1 only: off on cellular (no Wi-Fi), serving on a metered Wi-Fi |
| Wi-Fi lost | — | — | closes; streams end; NSD unregistered |
| Wi-Fi IPv4 address changes | — | — | rebinds; streams end; NSD re-registered |

### 5.3 Notification

The title says what the phone is doing, the body what to expect, through
`amule_engine_*` strings overridden by the app in every language (the
existing guard). The decision is `serviceNotificationOf`
(`AmuleNotificationDecisions.kt`, pure); the service formats the sizes
(`Formatter.formatShortFileSize`) and re-posts only when the text changes,
silently (`setOnlyAlertOnce`, no time shown, `BigTextStyle` for the lines,
the channel `IMPORTANCE_LOW`). No `<plurals>`: the wording avoids them.

| State | Title (IT / EN) | Body (IT / EN) | Action |
|---|---|---|---|
| engine starting | Sto avviando il motore / Starting the engine | Fra poco puoi cercare e scaricare. / You can search and download in a moment. | «Ferma» |
| running, not read yet | Pronto a scaricare / Ready to download | — | «Ferma» |
| running, 0 active | Pronto a scaricare / Ready to download | Nessun download in corso. / Nothing downloading right now. | «Ferma» |
| running, n active | Download in corso: {n} / Downloading: {n} | ↓ {down}/s · ↑ {up}/s | «Ferma» |
| suspended, waiting for Wi-Fi | Aspetto il Wi-Fi / Waiting for Wi-Fi | Sei sui dati mobili: i download ripartono da soli col Wi-Fi. / You're on mobile data: downloads resume by themselves on Wi-Fi. | «Ferma» |
| suspended, metered Wi-Fi | Download in pausa / Downloads paused | Questo Wi-Fi conta i dati. Se ti va bene, spegni «Scarica solo con Wi-Fi» nell'app. / This Wi-Fi counts data. If that's fine, turn off "Download on Wi-Fi only" in the app. | «Ferma» |
| engine not wanted, sharing listening | Condivido i file in casa / Sharing your files at home | Il motore è fermo: i tuoi dispositivi vedono i file finiti. / The engine is stopped: your devices can see your finished files. | «Smetti di condividere» (`STOP_SHARING`), which ends the service |
| engine not wanted, sharing paused | Condivisione in casa in pausa / Home sharing paused | Riparto quando torni sul Wi-Fi di casa. / I'll carry on when you're back on your home Wi-Fi. | «Smetti di condividere» |
| engine not wanted, sharing off (between «Ferma» and the service's end) | Motore fermo / Engine stopped | — | «Ferma» |
| + any engine state, sharing on / paused, no device playing | — | one more line: Condivido anche i file in casa. / Also sharing your files at home. — Condivisione in casa in pausa. / Home sharing paused. | — |
| + any state, a device playing (§9) | replaces the state's: In riproduzione su {device} / Playing on {device}; with more than one, In riproduzione su {n} dispositivi / Playing on {n} devices | first, «{file}» / "{file}"; with more than one, a line each: {device}: «{file}» / {device}: "{file}". Under them no sharing line, and the state's body only where the person must know it (`PLAYBACK_KEEPS_BODY`): the speeds while downloading, waiting for Wi-Fi, metered Wi-Fi, sharing paused | — (the action is the app's banner) |

With a playback line the notification is `VISIBILITY_PRIVATE` with a public
version that names no file and no device: the state's title, as it would
be with nothing playing, and «Un tuo dispositivo sta riproducendo un file» /
"One of your devices is playing a file", as the «file ready» notification
does.

The speeds come from `AmuleTransferStats` every 5 s: `GET /api/v1/status`
(`speeds`) and `GET /api/v1/downloads?limit=1000000000` (no `status`, so no
finished ones); active is `amule_api`'s `downloadsInProgress` rule:
`hashing`, `allocating` or `completing`, or `downloading`/`waiting` with a
speed, a transferring source or an available one. It reads only with the
engine running, the screen on (a dynamic `ACTION_SCREEN_ON/OFF` receiver) and
notifications enabled (`transferPollWanted`). When reading stops for the
screen or the notifications, the last count stays — the title still says
«Download in corso: {n}», without the speeds line, unless a device is
playing and its title replaces it — until the engine leaves
running or is suspended (`transferSampleKept`).

The service's `PROPERTY_SPECIAL_USE_FGS_SUBTYPE`
(`packages/amule_engine/android/src/main/AndroidManifest.xml:16`) gains
«and serves the user's finished files to their paired devices on the local
network».

### 5.4 Locks

`syncWithSuspension` today holds the `WakeLock`/`WifiLock` unless the engine
is suspended. That becomes the pure
`locksWanted(engineRunning, suspended, activeStreams) = (engineRunning && !suspended) || activeStreams > 0`.

### 5.5 Lowering `amuled`'s upload while streaming

The mechanism is the speed profile's write: amuleapi's `PATCH
/api/v1/preferences` with
`{"connection":{"max_download_kibibytes_per_second":D,"max_upload_kibibytes_per_second":U}}`
(`0` = unlimited), which `amuled` persists (`amule_repository.dart`
`updateBandwidthLimits`). The presets are «Massima» 0/0, «Bilanciata»
2048/256 and «Notte» 512/128 (`engine_preferences.dart:14-19`). The cap is
**100 KiB/s**: it matches no preset upload, so a lowered state is never
mistaken for a profile. The value is to be measured on the A15.

Kotlin applies the policy, because Dart may not run while the phone serves.

- **Login.** The policy logs in with the password from `AmuleSecretStore`,
  only once `AmuleSecrets.apiApplied` is true. It caches the token and
  re-logs in once on a `401` from a protected call. This is a second token
  beside Dart's, as the MCP server holds one beside the app's (CLAUDE.md,
  *The MCP server*).
- **Transport.** HTTP goes over the existing `rawHttpExchange`
  (`AmulePortMappingProtocol.kt:418`), generalised to send `Content-Length`
  for `PATCH` as well as `POST`. No new HTTP class.
  `HttpURLConnection` would need a cleartext exception (its KDoc says why
  there is none).
- **Lower.** When the active streams go 0 → 1 while `amuled` runs and is not
  suspended:
  1. `GET /api/v1/preferences` → `(D, U)`.
  2. If `U != 0 && U <= cap`, nothing is lowered.
  3. Otherwise write the record first, to
     `noBackupFilesDir/amule_engine_lan_upload.json`:
     `{"previousUp":U,"applied":{"down":D,"up":cap}}`.
  4. Then `PATCH` the upload to `cap`, leaving the download alone.
  - An engine that starts while a stream is already running is not lowered.
- **Restore.** Triggered 60 s after the active streams return to 0, or at
  engine start once amuleapi answers, if a record exists:
  1. `GET` → `(D', U')`.
  2. **Only if `(D', U') == applied`**, `PATCH` the upload back to
     `previousUp`.
  3. Otherwise someone changed the limits: the person picked «Notte», or
     amuleapi's web UI wrote them. Leave them.
  4. Delete the record after either outcome.
  - Example: lowered from «Bilanciata» (2048/256) to 2048/100. If the person
    then picks «Notte» (512/128), `(512,128) != (2048,100)`, so nothing is
    restored and «Notte» stays.
- **The person changes the limits during a stream.** Restore leaves their
  value. Nothing is lowered again until the streams have returned to 0 and a
  new one starts.
- **A kill or «Ferma» while lowered.** `amuled` saved the cap, the record
  survives, and the next engine start restores it. This is the same failure
  and the same fix as the preview's priority restore (CLAUDE.md, *The
  preview*).
- **Errors.** One attempt per trigger. A login `401`/`429`, or no answer,
  gives up for that trigger and keeps the record: the login limiter is per
  address and Dart shares it. Only a `401`/`403` stops the logins until
  `amuled` restarts (`loginOutcomeOf`); a `429` or a `5xx` is tried again at
  the next trigger.
- **UI.** `LanSharing.uploadLowered` (§13) lets the settings row say «ridotto
  durante la riproduzione» while `speedProfileOf` is `null`.

The decision is one pure function, tested against
`protocol/upload/policy_vectors.json`:

```text
decideUpload(trigger, activeStreams, engineActive, prefs, record, cap) → action
  trigger      ∈ {streamStarted, idle60s, engineReady}   // streamStarted = streams 0 → 1
  engineActive = amuled running and not suspended
  prefs        = {down, up} from GET, or null (login refused, no answer)
  record       = {previousUp, applied:{down, up}} or null

  streamStarted:
    !engineActive or record != null or prefs == null → none
    prefs.up != 0 and prefs.up <= cap                → none
    else → lower: record := {previousUp: prefs.up, applied: {down: prefs.down, up: cap}}, patchUp := cap
  idle60s, engineReady:
    record == null or activeStreams > 0 or !engineActive or prefs == null → none
    prefs == record.applied → restore: patchUp := record.previousUp, then delete the record
    else                    → forget: delete the record, patch nothing
```

`record != null` on `streamStarted` covers a stream that starts again within
the 60 s: the limits are still the lowered ones, and the record still knows
the old value.

## 6. Pairing (QR, the only method)

### 6.1 Shape

```text
 Client (desktop)                                   Phone
 1. opens a pairing listener (plain HTTP, LAN) for 120 s
    S = 16 random bytes; shows QR(link)
                                     ── QR ──▶      2. system camera → link → app
                                                    3. route parses, hands it to a service,
                                                       shows the confirmation screen
                                                    4. person confirms → beginPairing
            ◀── POST /api/v1/pairing/announce {host, port, fingerprint, name, mac} ──
 5. checks format, then mac; 204; closes listener
 6. ── TLS pinned to the announced fingerprint ──▶
    POST /api/v1/pairing/claim {proof}
                                     ◀── {token, clientId}  7. stores hash, adds network;
                                                               beginPairing → paired
 8. stores {pin, token, phone name, host, port}
```

The client has no camera, so it scans nothing. The phone scans with the
**system camera**: no camera library and no camera permission. Tried on the
owner's Galaxy A15 (Android 14), a custom-scheme QR is handed to the app
that registers the scheme.

### 6.2 The link and how it enters the app

```text
<scheme>://lan/pair?v=1&h=<ipv4>[,<ipv4>…up to 6]&p=<port>&s=<32 hex>&n=<name>
```

| Param | Meaning |
|---|---|
| `v` | protocol version, `1` |
| `h` | 1–6 IPv4 addresses of the client's listener (below) |
| `p` | the listener's port, decimal, chosen by the system |
| `s` | the secret `S`, 16 bytes (128 bits) |
| `n` | the client's name, percent-encoded UTF-8. After sanitizing (trim, control characters removed, at most 64 UTF-16 units) it must not be empty |

`parsePairingLink(link, scheme)` and `buildPairingLink` (pure, `amule_lan`)
read and write this format; the router, which sees only `/pair?…`, calls the
same parser's core on the raw query (`parsePairingQuery`). The grammar, held
by `protocol/pairing/links.json` and `name_vectors.json`:

- **Link**: scheme equal to the app's (case-insensitive), host `lan`
  (case-insensitive), no user info, no port, path exactly `/pair`, a query,
  no fragment.
- **Query**: split as `application/x-www-form-urlencoded` (Dart's
  `Uri.splitQueryString` semantics: `+` is a space, `%XX` decoded as UTF-8),
  read with *all* values per key. `v`, `h`, `p`, `s`, `n` must each appear
  exactly once; other keys are ignored. A malformed `%` escape or invalid
  UTF-8 rejects the link.
- **`v`**: the string `1`.
- **`h`**: 1–6 addresses, comma-separated, no spaces, no duplicates. Each is a
  dotted IPv4 (four decimal octets 0–255, no leading zeros, `0` allowed) in
  RFC 1918 space (`10/8`, `172.16/12`, `192.168/16`): a link pointing anywhere
  else is refused before any screen.
- **`p`**: decimal 1–65535, no sign, no leading zeros.
- **`s`**: exactly 32 lowercase hex characters.
- **`n`**: after decoding, sanitized, then not empty.
- **Name sanitizing** (`sanitizeDeviceName`, the same function on both sides,
  also for the announce's `name`): remove every code unit in `U+0000–U+001F`
  and `U+007F–U+009F`; trim, at both ends, the code units of this fixed set
  (not a platform's notion of whitespace, which differs between Dart and
  Kotlin): `U+0020`, `U+00A0`, `U+1680`, `U+2000–U+200A`, `U+2028`, `U+2029`,
  `U+202F`, `U+205F`, `U+3000`, `U+FEFF`; keep at most the first 64 UTF-16
  code units; drop a final unpaired high surrogate, whether or not the name
  was cut (any other unpaired surrogate is kept); trim the end again.
- **Building**: keys in the order `v, h, p, s, n`; `n` percent-encoded byte by
  byte from UTF-8, keeping only `A–Z a–z 0–9 - . _ ~`, as `%XX` with uppercase
  hex (so a space is `%20`).

**`h`, the client's addresses:**
- the private IPv4 addresses (RFC 1918) of its up interfaces;
- not loopback, not link-local;
- not virtual interfaces: an interface whose name contains, compared
  case-insensitively as a substring, any of `docker`, `br-`, `veth`,
  `vmnet`, `vboxnet`, `vethernet`, `bridge`, `vnic`, `vmware`, `virtualbox`.
  That covers Unix names (`docker0`, `br-1a2b`, `vmnet8`, `bridge100`,
  `vnic0` for Parallels) and Windows friendly names («VMware Network Adapter
  VMnet8», «VirtualBox Host-Only Network», «vEthernet (WSL)»). Docker,
  Parallels and VMware crowd RFC 1918 lists (`protocol/pairing/interface_vectors.json`);
- ordered by `NetworkInterface.index`, at most 6.

The order matters less than a first-is-default rule would, because the phone
picks the first address **inside its own Wi-Fi prefix**. Dart's
`NetworkInterface` exposes no routes, so «default-route interface first»
would need a process or a native call. Up to 6 addresses still fit a small
QR (about 150 characters).

**The scheme is the app's.**
- On Android, an `<intent-filter>` on `MainActivity` in
  `android/app/src/main/AndroidManifest.xml`: `VIEW`, `DEFAULT`,
  `BROWSABLE`, `android:scheme="<Env.pairingScheme>"`,
  `android:host="lan"`, `android:path="/pair"`. Nothing broader.
- The plugin cannot declare it without carrying the app's identity.

**Into the router:**
- Flutter delivers the link as location `/pair?…`; to be verified on the
  device.
- `Routes.pairLink` (`/pair`) is a route **only the platform reaches**. A
  guard forbids any `go`/`push`/`replace` to it in `lib/`.
- Its redirect parses the query with `parsePairingQuery` and hands the
  result to `PairingOfferService.receive(offer)`. The router gets the hand-off
  as a second parameter of `createRouter` (`onPairingLink`, a callback that
  `bootstrap()` wires to the service), beside `stubs`. The service holds the
  offer and its 120 s expiry timer (timers live in services, CLAUDE.md). The
  redirect then goes to `Routes.pairConfirm` (`/pair/confirm`), which carries
  no parameters.
- **`receive(offer)` is idempotent per secret.** The same `S` again (the
  camera app firing twice, the person scanning twice) does not restart the
  timer and does not cancel a pairing in progress. A different `S` replaces
  the offer: the previous one, and any `beginPairing` it started, is
  cancelled, and a new 120 s timer starts.
- So `S` never stays in the router's location or history. A rejected link
  goes to the same screen in its «invalid» state.
- **A link arriving mid-session** comes in as a `go`: it replaces the
  navigation stack, and an open preview closes as if its screen had been left.
  Accepted, rather than a `push` special case: scanning a pairing QR is a
  deliberate change of task, and the preview already tears down cleanly when
  its screen goes.

### 6.3 On the phone: the link never pairs by itself

Any page or app can fire the link. It opens a **confirmation screen** with
the client's name and the address the phone would contact.

`decidePairingOffer(offer, facts) → outcome` is pure, in `amule_lan`. It
reads
`PairingOfferFacts {available, enabled, wifiPrefix: String?, onKnownNetwork: bool, blocking: bindFailed|serviceStopped|null}`.
`PairingOfferFacts` is defined in `amule_lan`. The app maps the gateway's
`LanSharing` (§13) onto it, so `amule_lan` never imports `amule_engine`.
Rows are checked top to bottom; the first that holds is the outcome.
`wifiPrefix` is `"a.b.c.d/n"` with host bits zero; `h` addresses are taken in
the link's order.

| Outcome | Condition | Screen |
|---|---|---|
| `invalid` | the link was rejected | «Codice non valido» |
| `unavailable` | `!available` | «Non disponibile» |
| `sharingOff` | `!enabled` | offers to turn it on, then decides again |
| `serviceStopped` | `blocking == serviceStopped` | «La condivisione si sta avviando, riprova» |
| `bindFailed` | `blocking == bindFailed` | «La porta è occupata da un'altra app» |
| `noWifi` | `wifiPrefix == null` | «Collegati al Wi-Fi di casa» |
| `notSameNetwork` | no `h` inside `wifiPrefix` | «Il dispositivo non è sulla tua rete» |
| `ready(host)` | the first `h` inside `wifiPrefix` | name and host, «Abbina» / «Annulla» |

- **When `ready` happens on an unknown network** (`!onKnownNetwork`), the
  screen says so **prominently**: «Questa rete è nuova: abbina solo se il
  codice è sul tuo schermo, adesso». It may add a warning when
  `Activity.getReferrer()` is a browser package. That signal is weak and
  optional.
- **The screen expires** with the service's 120 s timer.
- **A rejected link while an offer is active** (shown, or with its
  `beginPairing` running) is ignored: the offer, its timer and its pairing
  stay, so a page firing junk links cannot cancel a pairing; with no active
  offer it shows the «invalid» state.
- **«Abbina»** calls `beginPairing(host, port, secret, name)`. **«Annulla»**,
  leaving the screen, or a newer offer calls `cancelPairing()`.
- **Kotlin** holds **one** pending pairing `{S, name, host, expiresAt = now +
  120 s}`; a new `beginPairing` replaces it with outcome `cancelled`. Kotlin
  brings the listener up on this network even if it is unknown (no NSD,
  §5.1), sends the announce (§6.4), then sets
  `expiresAt = min(expiresAt, announceAt + 30 s)`.
- **On `paired`** the phone's screen says the pairing succeeded **and** asks
  the person to check that the computer shows success too; if it does not,
  the entry with that name is to be removed from the list (the race of §6.7).
- **The `beginPairing` future completes** when the claim succeeds
  (`paired`), the pending pairing expires (`expired`), it is cancelled
  (`cancelled`), the announce fails (`announceFailed`), or a precondition
  fails immediately (`unavailable`, `sharingOff`, `serviceStopped`,
  `bindFailed`, `noWifi`, `noIpv4`, `notSameNetwork`, with no announce sent).

### 6.4 Announce (phone → client, plain HTTP)

`POST http://<host>:<p>/api/v1/pairing/announce`, sent through
`rawHttpExchange` (§5.5), 10 s timeout:

```json
{"host":"192.168.1.30","port":4714,"fingerprint":"<64 hex>","name":"Phone","mac":"<64 hex>"}
```

- `name` is the phone's label in the client's list:
  `Settings.Global.DEVICE_NAME`, falling back to `Build.MODEL`, passed through
  `sanitizeDeviceName` (§6.2) **before** the MAC is computed; an empty result
  becomes `Android`. It goes only to this client.
- `mac = hex(HMAC-SHA256(key = S, msg = UTF-8("amule-lan-announce-v1\n" + host + "\n" + port + "\n" + fingerprint + "\n" + name)))`.
  The port is written in decimal.

**The client's listener** (`PairingListenerService`):

- **Binding.** It binds the first address of `h` on port 0, then the others
  on the same port. An address that fails to bind is dropped from `h`. It
  stays open for 120 s, with the timer in the service.
- **Route.** Only `POST /api/v1/pairing/announce`. Any other path gets `404
  not_found`, another method `405 method_not_allowed`.
- **Checks, in order:**
  1. a parseable request with a body of at most 4096 bytes that is a JSON
     object (unknown keys ignored);
  2. `host` a string in §6.2's IPv4 grammar (RFC 1918), `port` a JSON
     integer 1–65535 (not a string, no fraction), `fingerprint` and `mac`
     strings of 64 lowercase hex characters, `name` a string with
     `sanitizeDeviceName(name) == name` and not empty; otherwise `400
     bad_request`;
  3. `mac` compared in constant time; a wrong one is `403
     pairing_proof_invalid`, and the listener stays open.
  - A valid announce gets `204`, closes the listener and starts the claim.
- **Limits.** 8 connections, 10 s per request.
- **Firewalls.**
  - macOS's application firewall, when on, asks once to allow incoming
    connections.
  - Windows Defender Firewall asks at the first listen. On a network marked
    **Public**, inbound connections stay blocked even when the app is
    allowed.
  - In both cases the phone gets a timeout, `announceFailed`. The phone's
    screen explains: «Il computer non ha risposto: controlla che il suo
    firewall consenta l'app e che la rete sia "privata"». The client's screen
    shows the same hint when its QR expires without an announce.
- A `403` or a connection failure on the phone ends the pending pairing as
  `announceFailed`.

### 6.5 Claim (client → phone, pinned TLS)

Through §3's client, pinned to the announced fingerprint:
`POST https://<host>:<port>/api/v1/pairing/claim` with body
`{"proof":"<64 hex>"}`, where
`proof = hex(HMAC-SHA256(S, UTF-8("amule-lan-claim-v1\n" + fingerprint)))`.
The response is `200 {"token":"<64 hex>","clientId":"<32 hex>"}`.

**On the phone**, in this order (`protocol/routing/order_vectors.json`):
1. no pending pairing → `403 pairing_closed`;
2. body not a JSON object with `proof` a string of 64 lowercase hex → `400
   bad_request`;
3. the proof is compared in constant time with the pending pairing's.
- **Success:**
  - it issues a 32-byte token and stores its hash with the pending `name`;
  - it adds the current network (§4.2);
  - it drops the pending pairing and completes `beginPairing` with `paired`.
- A wrong proof gets `403 pairing_proof_invalid`. The pending pairing stays
  until it expires: a 128-bit HMAC is not guessable, and a cancel rule would
  give any LAN host a free cancel.
- No pending pairing gets `403 pairing_closed`.

**On the client:**
- It checks that the token is 64 lowercase hex characters, then stores
  `{pin, token, name, lastHost, lastPort, pairedAtMs}` (§14) and drops `S`.
- If it already had a pairing whose pin equals the new fingerprint (the same
  phone, paired again), it calls `DELETE /api/v1/clients/self` with the
  **old** token, best effort. A pairing with a different pin is left for the
  person to revoke on that phone.
- A `200` lost on the way leaves an orphan entry on the phone: the person
  revokes it from the phone's list.

### 6.6 Worked example

Fixture: `protocol/pairing/vectors.json`.

| Input | Value |
|---|---|
| certificate DER | the 32 bytes `01 02 … 20` (a stand-in) |
| `S` | 16 × `55` |
| link | `example://lan/pair?v=1&h=192.168.1.20&p=53123&s=55555555555555555555555555555555&n=Desktop` |
| announce | host `192.168.1.30`, port `4714`, name `Phone` |
| token | the string of 64 ASCII `'4'` characters |

| Output | Value |
|---|---|
| fingerprint | `ae216c2ef5247a3782c135efa279a3e4cdc61094270f5d2be58c6204b7a612c9` |
| `mac` | `872b4ee1b80dbe3d411ac43eeeeaeb73e762d7b95ff47d76e001f231ddf7c4d9` |
| `proof` | `f36901195528345f62b9f97bccacffe55f30423c0f9576a397c40d2fd8930cba` |
| `tokenSha256` (SHA-256 over those 64 bytes) | `f435f2420b50c70ec80865cf8e20b169874165fb8576b48633caf2a8176d2e4a` |

### 6.7 Security bound

- **A LAN attacker without `S`** can:
  - see the announce: the phone's address, port, fingerprint and name, none
    of them secret;
  - flood the client's listener, which costs the person a new QR.

  It cannot:
  - forge an announce: an HMAC-SHA256 under a 128-bit key, so it cannot get
    its own certificate pinned;
  - claim the token: the proof needs `S`, and `S` itself never crosses the
    network;
  - read the token: TLS 1.3 to the pinned certificate.
- **Whoever sees the QR during its 120 s and is active on the LAN** can win
  the claim. The announce goes to an address that ARP spoofing can take over:
  the attacker reads the announce, computes the proof from `S`, and claims
  first. The phone then has a token for the attacker under the client's name,
  and the real client gets `pairing_closed`. The person sees the failure, and
  the phone's list shows the entry to revoke. The QR is a credential for its
  120 s: shown only on the person's own screen.
- **A malicious link** carrying the attacker's `S` and address, fired by a
  web page or another app, reaches only the confirmation screen. It pairs
  only if the person taps «Abbina» on a name and address in their own subnet,
  under the unknown-network warning when the network is new (§6.3). The guard
  is the person's confirmation, and it is stated as such.
- **After pairing**: 256-bit tokens over pinned TLS.
- **Out of scope**: an unlocked phone in someone else's hands, a compromised
  paired client.

## 7. Auth and revocation

- **The header** is `Authorization: Bearer <token>`.
  - Exactly one `Authorization` header line. Its value, with leading and
    trailing spaces and tabs removed, must match
    `^[Bb][Ee][Aa][Rr][Ee][Rr] [0-9a-f]{64}$`: the scheme case-insensitive
    (RFC 9110), one space, the token in **lowercase** hex. Anything else —
    two headers, two spaces, another scheme, uppercase hex, another length —
    is `401` (`protocol/auth/header_vectors.json`).
  - Check: SHA-256 of the 64 ASCII bytes, compared with **every** stored
    `tokenSha256` by `MessageDigest.isEqual`, with no early exit.
- **Every `401`** carries `WWW-Authenticate: Bearer` (RFC 9110). To the
  client it means *this pairing was revoked*. The client shows «non più
  abbinato — scansiona di nuovo il QR» and never re-pairs silently. A wiped
  phone is §3's wrong certificate, not a `401`.
- **Revoking on the phone** removes the entry and closes that client's open
  streams. The last revoke also clears the networks (§4.2).
- **«Forget» on the client** calls `DELETE /api/v1/clients/self` with its
  token, best effort (5 s, failure ignored), and then deletes the stored
  pairing regardless.
- **Phone storage**: `noBackupFilesDir/amule_engine_lan_clients.json`, written
  whole and renamed. `noBackupFilesDir` is outside backups, like
  `AmuleSecretStore.kt`'s file, and the app has `allowBackup="false"` (Android
  11 and older) and `dataExtractionRules` excluding every domain from cloud
  backup and device-to-device transfer (Android 12 and newer, where
  `allowBackup="false"` no longer stops a transfer).

  ```json
  {"clients":[{"id":"<32 hex>","name":"Desktop","tokenSha256":"<64 hex>","pairedAtMs":1763251200000}]}
  ```

  - Names are not de-duplicated: the list shows `pairedAtMs` beside them.
  - «Last seen» is kept in memory only.

## 8. Request handling order (phone)

1. **Parse** (limits in §10). A failure gives `400 bad_request` and closes
   the connection.
   The path is the request target up to the first `?`; the query is ignored
   (no route reads one) and nothing is percent-decoded. Matching is
   case-sensitive and byte-exact: `/api/v1/files/` (trailing slash) is not
   `/api/v1/files`.
2. **Paths outside the versioned API.** A path not starting with `/api/`
   (`/`, `/api`, `/API/v1/files`), `/api/` itself, or `/api/<segment>[/…]`
   where the segment does not match `^v(0|[1-9][0-9]*)$` (`/api/vX`,
   `/api/v01`): `404 not_found`.
3. **Unsupported version.** A segment that matches but names a version the
   phone does not serve (`/api/v2`, `/api/v0/files`): `404
   unsupported_version`.
4. **The only unauthenticated route.** `POST /api/v1/pairing/claim`; that
   path with another method gives `405`.
5. **Auth.** Everything else needs a valid token, `401` otherwise. That
   includes `/api/v1` with no further path: a stranger sees `401` everywhere
   under `/api/v1`.
6. **Authenticated routing.** An unknown path is `404 not_found`; a known path
   with another method is `405 method_not_allowed`, with `Allow` listing the
   route's methods as in §9, comma and space separated (`GET, HEAD`). Methods are
   case-sensitive (`get` is not `GET`). `/api/v1/files/{id}/content` matches
   any single segment as `{id}`; an id that is not 32 lowercase hex is then
   `404 file_not_found`.

## 9. Endpoints

JSON bodies are `application/json; charset=utf-8`. Request bodies need
`Content-Length`, at most 4096 bytes; chunked request bodies are refused.

| Method | Path | Auth | Success | Errors |
|---|---|---|---|---|
| POST | `/api/v1/pairing/claim` | none | `200` | 400, 403 `pairing_closed`/`pairing_proof_invalid` |
| GET | `/api/v1/info` | token | `200` | 401 |
| DELETE | `/api/v1/clients/self` | token | `204` | 401 |
| GET | `/api/v1/files` | token | `200` | 401 |
| GET, HEAD | `/api/v1/files/{id}/content` | token | `200`, `206` | 401, 404 `file_not_found`, 409 `playback_stopped`, 416, 503 `too_many_streams`/`file_unavailable` |

The client listener's single route is in §6.4.

**`GET info`** →
`{"protocolVersions":[1],"clientId":"<32 hex>","clientName":"Desktop","maxStreamsPerClient":2}`.
`clientName` is always a non-empty string. It doubles as the client's health
check.

**`GET files`** → `{"files":[File,…]}`. Complete, not paginated, newest
first by `completedAtMs`.

| Field | Type | Notes |
|---|---|---|
| `id` | 32 hex | §9.1 |
| `name` | string | `exportDisplayName(name)`. It comes from strangers: shown, never interpreted |
| `sizeBytes` | int | |
| `mimeType` | string | §9.1 |
| `kind` | `"video"` \| `"audio"` | unknown → the client skips the entry |
| `state` | `"complete"` | the only value in phase 1; unknown → the client skips the entry |
| `completedAtMs` | int | the file's `lastModified` |

Phase 2 adds another `state` value (e.g. `"downloading"`) and optional
`availableRanges`. Clients already apply **no idle timeout to body reads**.

**Content.** One byte range, decided exactly as the preview's `decideRange`
(`packages/amule_engine/lib/src/services/preview_stream_server.dart:56`): its
regex `^\s*bytes\s*=\s*(\d*)\s*-\s*(\d*)\s*$`, which is case-sensitive, with
every byte available. A number that does not fit a signed 64-bit integer
(`toLongOrNull` → `null`) is a `416`. Dart's `\s` is ECMAScript's and Java's
is ASCII-only, so Kotlin writes the class out: on a header decoded as
ISO-8859-1 it is `[\t\n\x0B\f\r \u00A0]`, and `\d` is `[0-9]`. More than one
`Range` header line is a `416`.

| Request | Status | Headers |
|---|---|---|
| no `Range` | `200` | `Content-Length: size` |
| `bytes=a-b` or `bytes=a-` with a < size; `bytes=-n` with n ≥ 1 | `206` | `Content-Range: bytes s-e/size`, `Content-Length: e−s+1` (e clamped to size−1; for `-n`, s = max(0, size−n)) |
| a ≥ size, `bytes=-0`, b < a, `bytes=-`, `Bytes=…`, multi-range, another unit, an overflowing number, garbage | `416` | `Content-Range: bytes */size`, `Content-Type: application/json; charset=utf-8`; the envelope on `GET`, no body on `HEAD` |

On `200`/`206`:
- `Accept-Ranges: bytes`;
- `Content-Type` from §9.1;
- `Cache-Control: no-store`;
- `Connection: close`, as the preview server does
  (`persistentConnection = false`, `preview_stream_server.dart:200`), so one
  stream is one connection.

`HEAD` sends the same headers and no body. There is no `If-Range`, `ETag` or
`Last-Modified`: an id names one exact file. JSON responses keep the
connection alive unless the request says `Connection: close`.

**Who is playing.** Every open content stream (`GET`, not `HEAD`) is a fact
`(clientId, fileId)`, which the server hands to `AmuleLanSharing` under its
lock (`onStreamsChanged`). A client and a file are shown as a playback while
they have a stream, and for `LAN_PLAYBACK_LINGER_MS` (10 s) after their last
one closed: mpv reconnects at every seek, and without the linger the banner
and the notification line would flicker. The decision is `lanPlaybacksOf`
(`AmuleLanPlaybacks.kt`, pure); a stopped client (§10) is dropped at once,
linger included. The names are the client's from the clients file and the
file's `name` from the index; a client revoked meanwhile, or a file gone
from the index, is not shown.

### 9.1 Which files, and their ids

- **Listed:**
  - only the **finished originals in `<amuleDir>/Incoming`**: the regular,
    non-empty files the exporter also lists
    (`AmuleForegroundService.exportCompletedFilesToPublicDownloads`);
  - filtered by `canOpenFile` and by the allow-list below;
  - no MediaStore or SAF copies, no ledger, no `ParcelFileDescriptor`: every
    source is a plain `File`;
  - the app's X deletes the original, and the file leaves the list
    (accepted). A file deleted during a stream is still read through its open
    descriptor until the response ends.
- **Id:** `hex(SHA-256("amule-lan-file-v1\n" ‖ UTF-8(signature)))[0..32]`,
  where `signature = exportSignature(name, length, lastModified)`
  (`AmuleDaemonDecisions.kt:699`).
  - Stable and opaque, never a name or path.
  - Example: `Film.mkv:1048576:1763251200000` →
    `1870a8574271178938d92ccf4636f5a7`.
  - The phone resolves an id only through its own index, rebuilt on every
    list and on a lookup miss. An id not matching `^[0-9a-f]{32}$`, or not in
    the index, is `404 file_not_found`.
  - An `IOException` before the headers are sent is `503 file_unavailable`;
    after them, the connection is closed.
- **Allow-list:** checked on `fileExtensionOf`, which lowercases and drops
  trailing spaces and dots, so `x.MKV ` is listed as `mkv`.

| Extensions | `kind` | `mimeType` |
|---|---|---|
| `mkv` | video | `video/x-matroska` |
| `webm` | video | `video/webm` |
| `mp4`, `m4v` | video | `video/mp4` |
| `mov` | video | `video/quicktime` |
| `avi` | video | `video/x-msvideo` |
| `mpg`, `mpeg` | video | `video/mpeg` |
| `ts`, `m2ts` | video | `video/mp2t` |
| `wmv` | video | `video/x-ms-wmv` |
| `ogv` | video | `video/ogg` |
| `mka` | audio | `audio/x-matroska` |
| `mp3` | audio | `audio/mpeg` |
| `m4a` | audio | `audio/mp4` |
| `aac` | audio | `audio/aac` |
| `flac` | audio | `audio/flac` |
| `ogg`, `oga`, `opus` | audio | `audio/ogg` |
| `wav` | audio | `audio/wav` |
| `wma` | audio | `audio/x-ms-wma` |

This list is wider than the preview's (`previewContainerOf`): the preview
lists what can start before the file is whole, while a finished file plays in
mpv whatever its container. The client derives `PreviewFormat` from `name`.

## 10. Errors and limits

The envelope is amuleapi's (CLAUDE.md, *Repositories*):
`{"error":{"code":"…","message":"…"}}`. The client reads `code`; `message`
is English, for logs, and never contains a path. Phone and client listener
share one closed list:

| Code | Status | When |
|---|---|---|
| `bad_request` | 400 | malformed or oversized request line, headers or body; no `Content-Length`; bad JSON or field format |
| `unauthorized` | 401 | §7, with `WWW-Authenticate: Bearer` |
| `unsupported_version` | 404 | §8 |
| `not_found` | 404 | §8, §6.4 |
| `method_not_allowed` | 405 | §8, §6.4 |
| `pairing_closed` | 403 | no pending pairing |
| `pairing_proof_invalid` | 403 | well-formed but wrong `proof` (phone) or `mac` (client) |
| `file_not_found` | 404 | §9.1 |
| `file_unavailable` | 503 | read error |
| `range_not_satisfiable` | 416 | §9 |
| `too_many_streams` | 503 | the total limit, with `Retry-After: 1` |
| `internal_error` | 500 | anything else: an unexpected exception on the phone, sent only if no byte of the response has gone out yet (after that the connection just closes) |
| `playback_stopped` | 409 | a content request (`GET` or `HEAD`) from a client whose playback the person stopped on the phone («Interrompi»), until that client lists the files again |

A client meeting an unknown code acts on the status class.

**`playback_stopped` on the phone.** «Interrompi» (the app's banner,
`EngineHostApi.stopLanPlayback`) adds the client to a set held in memory,
then closes that client's connections. The server asks `contentAllowed`
before anything else on a content route, and a `GET /api/v1/files` from that
client removes it from the set before the list is sent (`lanBlockedAfter`).
There is no timer: the block also ends when the service starts again. The
client stays paired.

**`playback_stopped` on the client.** The phone first closes that client's
open content streams, then answers its new content requests with `409`. The
client's proxy (`LanStreamProxy`) reads a `409`'s small body and decides by
its code (`LanPlaybackStoppedException`); it still relays the same status
and bytes to mpv. A body over 4 KiB is not an envelope: it is not read to
the end, raises nothing, and mpv gets the `409` without a body. A relayed body that ends before its `Content-Length` gets
one `HEAD` probe of the same file — once per short body, never in a loop —
and a `409` there, which carries no body, counts by its status alone: mpv
may hold up to 32 MiB of cache and ask again only much later. Either one
raises `stoppedByPhone`; `PhonePlaybackController` stops the player and
moves to `PhonePlaybackPhase.stoppedByPhone`, and the screen says so and
offers «Riprendi», which opens a new playback: its file list lifts the
block.

**Phone limits:**

| Limit | Value |
|---|---|
| Request line / headers | 2 KiB / 8 KiB, at most 50 lines |
| Request body | 4 KiB, `Content-Length` only |
| TLS handshake + request headers | 10 s |
| Idle keep-alive (JSON) | 30 s |
| Body write stall | 60 s with no byte accepted → close. There is no total-time limit, because phase 2 holds reads |
| Sockets | `SO_KEEPALIVE` on |
| Connections not yet authenticated | 4 total, 2 per source IP; extra connections closed after accept |
| Authenticated connections | 8 total. A ninth that presents a valid token, or a connection that presents a second client's token, is closed **without a response**: no code in this list fits, and the client sees a dropped connection |
| Content responses per client | 2. A third one from the same client **closes that client's oldest content stream** rather than being refused: mpv reloads on every seek, and its old connection may not be gone yet |
| Content responses in total | 4 → `503 too_many_streams` |

**Bound.** A connection that has not authenticated is closed after every
response, so it holds an unauthenticated slot for at most the 10 s of its
handshake, headers and body. A LAN host with several addresses can still hold
the whole unauthenticated budget: 4 connections, each for up to 10 s, again
and again. Every new connection starts in that budget, so this delays a
pairing claim **and** a paired client opening a new connection (a list, a
new stream, an mpv reload); a paired client's connections that have already
authenticated are not touched.

## 11. Finding a paired phone (discovery)

Discovery is only how a client finds its phone **after an IP change**. It is
never part of pairing.

- **The phone** registers an instance name that is **random per
  registration** (`<8 random hex>`), with TXT `v` (supported versions,
  comma-separated) and nothing else: no fingerprint, no device name, no
  pairing state.
  - It calls `NsdServiceInfo.setNetwork(wifiNetwork)` where the API level has
    it.
  - It does not register while the listener runs only for a pending pairing
    on an unknown network.
- **Residual identifiers:**
  - the certificate on port 4714 is a stable identifier for anyone who
    connects, as any TLS server's is;
  - a network-id collision (§4.2) turns sharing, and so this record, on in
    the wrong place.
- **The client**, in order:
  1. tries `lastHost:lastPort`;
  2. browses the service type with `multicast_dns`, keeps **only IPv4 A
     records**, and tries each address with its pinned client. A wrong
     certificate there just means «not my phone».
  3. If nothing answers with the pinned certificate, it reports «telefono non
     trovato» (sharing off, another network, sharing paused on an unknown
     network) with §3's hint about a reset phone. The worst case is a new QR.
  - The address that answered becomes `lastHost`/`lastPort`.

## 12. Shared fixtures

- **Location.** `packages/amule_lan/test/fixtures/protocol/`.
- **Dart** reads them by relative path.
- **Kotlin.** `packages/amule_engine/android/build.gradle.kts` adds
  `getByName("test") { resources.directories.add("../../amule_lan/test/fixtures") }`
  beside `java.directories.add("src/test/kotlin")`. The JUnit suite then
  reads `protocol/...` from the classpath.
  - This is harmless in the published plugin: the sibling folder is absent
    from the pub archive, Gradle ignores a missing resource folder, and host
    apps do not run the plugin's unit tests.
- **Non-empty check.** Each suite asserts it found a non-empty set.
- **No identity.** The fixtures carry no app identity or personal names:
  scheme `example`, names `Desktop` and `Phone`.
- **How they compare.** JSON documents (requests, responses, errors) are
  compared **structurally**: key order and whitespace do not matter, and an
  encoder's output must parse to the fixture's value. A fixture's `message`
  in an error envelope is a sample: tests check `code` and status, and that
  `message` is a non-empty string. Strings that are inputs to a hash, a MAC,
  a header or a link are compared **byte for byte**.
- `README.md` in the folder says who reads each file and that the set is the
  contract.
- **Kotlin JSON** is `org.json`, from the framework, plus
  `testImplementation("org.json:json:<pinned version>")`, because the
  framework's copy is a stub in JVM tests. Not `kotlinx.serialization`, which
  would be a new dependency and a compiler plugin on a published plugin.

| File | Contents | Dart | Kotlin |
|---|---|---|---|
| `pairing/vectors.json` | §6.6: DER, `S`, announce fields → fingerprint, `mac`, `proof` | link, `mac` check, `proof` | `mac`, `proof` check |
| `pairing/links.json` | links → parsed or rejected (duplicate, missing `n`, `v=2`, 7 hosts, bad hex, name empty after sanitizing, public or malformed IPv4, wrong host or path); built links byte for byte | `parsePairingLink`, `buildPairingLink` | — |
| `pairing/name_vectors.json` | raw name → `sanitizeDeviceName` result (controls, trim, 64 units, surrogates) | link `n`, announce check | announce `name` |
| `pairing/interface_vectors.json` | interface name → excluded from `h` or not | address selection | — |
| `pairing/offer_vectors.json` | offer + `PairingOfferFacts` → outcome (one per row of §6.3) | `decidePairingOffer` | — |
| `pairing/announce_vectors.json` | request bodies → `204` / `400` (bad host, port, hex, empty name) / `403` | listener checks | encoding |
| `pairing/claim_request.json`, `claim_response.json` | | encode, decode | decode, encode |
| `auth/header_vectors.json` | `Authorization` values → valid or `401` (scheme case, uppercase token, length); token → `tokenSha256` | header building | parser, hash |
| `info_response.json` | | decode | encode |
| `files/list_response.json` | with an unknown field, an unknown `state`, an unknown `kind` | decode, skip | — |
| `files/list_expectations.json` | the ids the client keeps; the files in `Incoming` and the entries the phone encodes from them | skip check | encode |
| `files/id_vectors.json` | signature → id | — | id |
| `files/media_vectors.json` | name → `{kind, mimeType}` or excluded (`film.apk`, `x.MKV ` included, no extension, `.mkv` alone) | `PreviewFormat` mapping | allow-list |
| `content/range_vectors.json` | `Range` + size → status, `Content-Range`, `Content-Length`; includes `Bytes=`, `bytes=-`, overflowing numbers | proxy relay | range decision |
| `routing/order_vectors.json` | method + target + auth + pending pairing (+ claim body) → status and code (§8 and §6.5, incl. `/api/`, `/api/vX`, `/api/v1`, `/api/v2/files`), with an empty file index | — | router |
| `network/id_vectors.json` | `LinkProperties` facts → `networkId` (incl. two IPv4 addresses in either order, DHCP `0.0.0.0`, API 29, two DNS servers out of order) | — | §4.2 |
| `network/ios_id_vectors.json` | the iPhone's facts (address, prefix length, gateway, DNS) → `networkId`, recipe `amule-lan-net-ios-v1` | the Dart server | — |
| `upload/policy_vectors.json` | streams + preferences + record → action (lower, restore, leave, incl. «Notte» chosen mid-stream and a preset already ≤ cap) | — | §5.5 |
| `errors/<code>.json` | one per code of §10, with its status (`playback_stopped` included) | typed exceptions, the proxy's `playback_stopped` | encoding |

## 13. Dart surface

**`amule_lan`** repeats the other packages' split, with their guards:
`amule_lan.dart` (the public API), `models.dart` (models and exceptions only,
for the UI), `testing.dart` (fakes, fixture loader, tests only), and
`lib/src/` with `models/`, `services/`, `transport/`. It contains:

- the models, `PairingOfferFacts` among them;
- `parsePairingLink`/`buildPairingLink` and `decidePairingOffer`;
- the pinned-client factory (§3);
- `PairingOfferService` (phone side: holds the offer and its 120 s timer);
- `PairingListenerService` (client side: the listener, its 120 s timer, the
  claim);
- `PhoneDiscoveryService` (§11);
- the loopback proxy for mpv, bound to `InternetAddress.loopbackIPv4`, never
  a literal (the `AmuleEndpoints` guard).

It is pure Dart, depending on `crypto` (already resolved in `pubspec.lock`)
and `multicast_dns`.

**Lifetimes:**
- `PhoneDiscoveryService` is an external event source, built and started in
  `bootstrap()`. So is `PairingOfferService`, because the platform's link
  arrives at any time.
- `PairingListenerService` opens its listener only while the client's QR
  screen is shown, through an `autoDispose` notifier: the **second**
  deliberate «open in `build()`» exception after the preview's, for the same
  reason (§14).

**UI by capability, never by platform:**
- «Sul telefono» shows wherever `bootstrap()` built the paired-phones
  service. A phone can be a client too (plan, side effect).
- «Condividi» shows when `gateway.lanSharing.value.available`, like
  `SaveFolder.canChoose`.

**`EngineGateway`** (plugin, Dart) gains:
- `ValueListenable<LanSharing> lanSharing` — `{available, enabled,
  listening, reason, wifiPrefix, onKnownNetwork, port, uploadLowered}`;
- `ValueListenable<List<LanClient>> lanClients` — `{id, name, pairedAtMs}`;
- `ValueListenable<List<LanPlayback>> lanPlaybacks` — `{clientId,
  clientName, fileName}`, who is playing (§9);
- `setLanSharing(bool)`, `revokeLanClient(String id)`, `cancelPairing()`,
  `stopLanPlayback(String clientId)` (§10);
- `beginPairing(host, port, secret, name) → Future<PairingOutcome>`, with
  `PairingOutcome ∈ {paired, unavailable, sharingOff, serviceStopped,
  bindFailed, noWifi, noIpv4, notSameNetwork, announceFailed, expired,
  cancelled}`. It never throws for these cases.

**`NeutralEngineGateway`** (desktop): `available: false`, an empty client
list and no playbacks, setters that do nothing, `beginPairing → unavailable`.

**Pigeon** (`engine_bridge.dart`) carries the same surface. `EngineHostApi`:
`setLanSharing`, `revokeLanClient`, `cancelPairing`, `beginPairing`
(async), `getLanPlaybacks` and `stopLanPlayback`. `EngineEvents`:
`onLanSharingChanged`, `onLanClientsChanged`, `onLanPlaybacksChanged`.

The app mirrors `lanPlaybacks` in `LanPlaybacksNotifier` and draws it
as `LanPlaybackBanner`, above the home's tabs: one row per playback, the
device and file names untranslated, each with «Interrompi».

## 14. CLAUDE.md changes (wording proposals)

Each lands with its guard, in the commit that brings the code.

1. **Stack.**
   - Wording: «LAN sharing: `packages/amule_lan` (pure Dart, MIT): protocol
     models, pinned client, QR pairing, discovery, mpv proxy. The phone's
     server is Kotlin in the engine plugin; the protocol is
     `docs/plans/home_streaming_protocol.md`. The QR is drawn by the app with
     `qr`.»
   - `TECH-STACK.md` gains `crypto`, `multicast_dns` and `qr` (TECH-STACK
     guard).
   - Guard: the pure-Dart allow-list and the identity guards are extended to
     `amule_lan` (`lib/`, `test/` and its fixtures, `example/`, pubspec).
2. **Architecture tree and tooling.**
   - Wording: add `packages/amule_lan/` and
     `lib/repositories/paired_phone_repository.dart`.
   - `lib/repositories/` leaves the «declared empty» list and gets its
     non-empty check.
   - Its `models.dart`/`testing.dart` follow the same rules as the other
     packages'.
   - A sixth suite: `tool/coverage.sh`, `tool/format.sh`, CI `checks`, the
     *Testing* command list, and the guards' hand-written trees all gain
     `packages/amule_lan`.
3. **Two exceptions to loopback-only** (under *The engine plugin*).
   - Wording: «(a) The phone's LAN server (`AmuleLanServer.kt`): TLS 1.3,
     bound to the Wi-Fi IPv4 address, never the wildcard, running only under
     §5.1's conditions. (b) The client's pairing listener
     (`PairingListenerService`): plain HTTP, one route, an HMAC-checked
     announce, open for at most 120 s while its QR is shown. Everything else
     — amuleapi, the preview server, the mpv proxy — stays on the loopback.»
   - Guard, Kotlin: `ServerSocket`/`SSLServerSocket`/`ServerSocketFactory`
     appear in that file only, never bound without an address or to
     `0.0.0.0`, and `enabledProtocols` is set to TLS 1.3 alone.
   - Guard, Dart: `HttpServer.bind` with a non-loopback address appears only
     in the pairing listener's file.
4. **`AmuleEndpoints`.**
   - Wording: «The LAN port is not an engine port: `LanProtocol.defaultPort`
     in `amule_lan`, passed by the app as `AmuleLanShareConfig.port`; the
     plugin has no default.»
   - Guard: the literal `4714` lives only in that constant, and
     `amule_engine`'s pubspec does not list `amule_lan`.
5. **Persistence.**
   - Wording: «A second store user: the desktop's paired phones (`{pin,
     token, name, lastHost, lastPort, pairedAtMs}`), under the stable key
     `mule.paired_phones`, through `PairedPhoneRepository` in
     `lib/repositories/`. On the phone, `noBackupFilesDir` holds the paired
     clients, the known networks and the upload record.»
   - Guard: the `flutter_secure_storage` import is allowed in exactly those
     two files.
6. **One HTTP client.**
   - Wording: «The pinned `HttpClient`s are built only by `amule_lan`'s
     factory (`withTrustedRoots: false`, the pin compared in
     `badCertificateCallback`, `findProxy` direct), handed in by
     `bootstrap()`.»
   - Guard: `HttpClient(` is allowed in the desktop daemon and that file, and
     that file contains `withTrustedRoots: false`.
7. **Native bridges and amuleapi clients.**
   - Wording: name the new `EngineHostApi`/`EngineEvents` methods (§13). Name
     the plugin's Kotlin login to amuleapi (the upload policy, through
     `rawHttpExchange`) as a third amuleapi client, beside the app's and the
     MCP server's.
8. **Routing.**
   - Wording: «`/pair` is reached only from outside Dart: the app manifest's
     `<intent-filter>` (`Env.pairingScheme`, host `lan`, path `/pair`). It is
     the one route that reads query parameters, and only through
     `parsePairingQuery`. Its redirect hands the offer to
     `PairingOfferService` and moves to `/pair/confirm`, so the secret stays
     out of the location and the history.» And in *Routing*, the sentence
     «Its one parameter, `stubs`, is for tests: …» becomes: «Two parameters:
     `stubs`, for tests, swaps the screen of a route keyed by its `Routes`
     constant and leaves the graph real; `onPairingLink`, wired by
     `bootstrap()` to `PairingOfferService.receive`, takes the parsed offer
     from the `/pair` redirect.»
   - Guard: the manifest's scheme equals `Env.pairingScheme`, with host `lan`
     and path `/pair` and nothing broader. Nothing in `lib/` navigates to
     `Routes.pairLink`. The query is read only in that route's redirect.
     `createRouter` is called once, from `bootstrap.dart`, with
     `onPairingLink` (the existing one-call guard, extended).
9. **Riverpod.**
   - Wording: the second «open in `build()`» exception, `PairingListenerService`
     behind its `autoDispose` notifier, worded like the preview's.
10. **Platforms.**
    - macOS: `NSLocalNetworkUsageDescription` and `NSBonjourServices` in
      `Info.plist`. Guard: the plist's type equals `LanProtocol.serviceType`.
    - The firewall prompts on macOS and Windows, and Windows «Public»
      networks (§6.4).
    - Android at target 37 needs `ACCESS_LOCAL_NETWORK` (§4.3), noted beside
      `minSdk`.
11. **Testing.**
    - Wording: the shared fixtures (§12), with the rule «a protocol change
      changes a fixture, and both suites read it».
    - `docs/vendor/` gains what was tried: `android_lan_server.md` (the
      keystore TLS, NSD, the camera's link, the upload) and
      `macos_local_network.md`; `multicast_dns` gets its own once it is.

## 15. Still open

Nothing is left for the owner. Tried on devices on 2026-11-16 — a Samsung
Galaxy A15 (Android 14, API 34), a Google Pixel 10 Pro (Android 17, API 37),
the app at target SDK 36, a MacBook as client — with what was seen in
`docs/vendor/android_lan_server.md` and `docs/vendor/macos_local_network.md`:

1. Verified: the Samsung's stock camera opens `<scheme>://lan/pair?…`, and
   Flutter delivers it as location `/pair?…` (redirected to `/pair/confirm`).
2. Verified: Conscrypt serves TLS 1.3 with the `AndroidKeyStore` EC key
   (`CN=amule-lan`, a chain of one) and refuses 1.2, on both phones; on the
   A15 through `KeyManagerFactory.init(keyStore, null)`, without the custom
   key manager (not checked on the Pixel).
3. Verified: `NsdServiceInfo.setNetwork` is API 33 (`api-versions.xml`;
   the code checks `TIRAMISU`); the record resolves with TXT `v=1` only.
4. Open: macOS `multicast_dns` from inside the app after a phone's address
   changes — only `dns-sd` was used. Seen instead: an outgoing claim made
   while the Local Network prompt is unanswered fails; the client now
   retries connection failures of the claim for up to 20 s
   (`claimRetryBudget`), then a new code is needed.
5. Partly: the upload is lowered to 100 KiB/s while a stream runs and put
   back 60 s after the last one (A15); whether 100 KiB/s is the right value
   was not measured.
6. Verified: at target 36 Android 17 needs no `ACCESS_LOCAL_NETWORK` (§4.3);
   it will at target 37.
7. Open: the two-stream limit under rapid seeks (used, not instrumented),
   and Windows' firewall on a «Public» network.
