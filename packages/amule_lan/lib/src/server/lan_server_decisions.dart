import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../models/lan_serve.dart';
import 'lan_server_protocol.dart';

/*
 * The home sharing decisions that are not protocol: which Wi-Fi, when to
 * listen, the connection limits, amuled's bandwidth, who is playing, the
 * stored files. The Dart twin of the Kotlin AmuleLanDecisions.kt and
 * AmuleLanPlaybacks.kt, for the iPhone (docs/plans/ios.md, phase 6). Pure:
 * LanShareService and LanRelayServer apply them.
 */

// --- Wi-Fi network (§4.1, §4.2, the iOS recipe) ------------------------------

/// The Wi-Fi network with an IPv4: where to listen and how to recognise it.
class WifiNetwork {
  const WifiNetwork({
    required this.bindAddress,
    required this.wifiPrefix,
    required this.canonical,
    required this.networkId,
  });

  final String bindAddress;

  /// `"a.b.c.d/n"`, host bits zeroed.
  final String wifiPrefix;
  final String canonical;
  final String networkId;
}

/// The network id on iOS (docs/plans/ios.md, section 6): no `LinkProperties`,
/// so its own recipe, `amule-lan-net-ios-v1`, with the canonical shape of
/// §4.2 and the DHCP server and the domains always empty — iOS gives no DHCP
/// server address, and the resolver's search list may be a VPN's. Like the
/// Android id, a convenience filter and not a boundary.
///
/// Null without an IPv4 (`noIpv4`).
WifiNetwork? iosWifiNetworkOf(LanFrontFacts facts) {
  final address = facts.address == null ? null : parseIpv4(facts.address!);
  final length = facts.prefixLength;
  if (address == null || length == null || length < 0 || length > 32) {
    return null;
  }
  final prefix = '${formatIpv4(address & ipv4Mask(length))}/$length';
  final gateway = facts.gateway == null ? null : parseIpv4(facts.gateway!);
  final dns = {
    for (final server in facts.dnsServers) ?parseIpv4(server),
  }.toList()..sort();
  final canonical = [
    prefix,
    if (gateway == null || gateway == 0) '' else formatIpv4(gateway),
    '',
    dns.map(formatIpv4).join(','),
    '',
  ].join('\n');
  return WifiNetwork(
    bindAddress: formatIpv4(address),
    wifiPrefix: prefix,
    canonical: canonical,
    networkId: sha256
        .convert(utf8.encode('amule-lan-net-ios-v1\n$canonical'))
        .toString(),
  );
}

// --- When to listen (§5.1) ---------------------------------------------------

class LanListenerFacts {
  const LanListenerFacts({
    required this.sharingWanted,
    required this.held,
    required this.wifiUp,
    required this.network,
    required this.known,
    required this.pairingPending,
    required this.bindFailed,
  });

  final bool sharingWanted;

  /// The app can serve: Android's «the service is in the foreground».
  final bool held;
  final bool wifiUp;
  final WifiNetwork? network;
  final bool known;
  final bool pairingPending;

  /// The last attempt on this address could not open the port.
  final bool bindFailed;
}

sealed class LanListenerDecision {
  const LanListenerDecision();
}

class LanListen extends LanListenerDecision {
  const LanListen(this.address, {required this.advertise});
  final String address;
  final bool advertise;

  @override
  bool operator ==(Object other) =>
      other is LanListen &&
      other.address == address &&
      other.advertise == advertise;

  @override
  int get hashCode => Object.hash(address, advertise);
}

class LanOff extends LanListenerDecision {
  const LanOff(this.reason);
  final LanServePauseReason reason;

  @override
  bool operator ==(Object other) => other is LanOff && other.reason == reason;

  @override
  int get hashCode => reason.hashCode;
}

/// On an unknown network it listens only for a pending pairing, and without
/// a Bonjour record: it is the pairing that makes the network known.
LanListenerDecision decideLanListener(LanListenerFacts facts) {
  final network = facts.network;
  if (!facts.sharingWanted) return const LanOff(LanServePauseReason.off);
  if (!facts.held) return const LanOff(LanServePauseReason.serviceStopped);
  if (!facts.wifiUp) return const LanOff(LanServePauseReason.noWifi);
  if (network == null) return const LanOff(LanServePauseReason.noIpv4);
  if (!facts.known && !facts.pairingPending) {
    return const LanOff(LanServePauseReason.unknownNetwork);
  }
  if (facts.bindFailed) return const LanOff(LanServePauseReason.bindFailed);
  return LanListen(network.bindAddress, advertise: facts.known);
}

/// The reason the app shows: never null when not listening. A decision to
/// listen without an open server means opening it failed.
LanServePauseReason? lanReasonOf({
  required bool listening,
  required LanListenerDecision decision,
}) => switch (decision) {
  _ when listening => null,
  LanOff(:final reason) => reason,
  LanListen() => LanServePauseReason.bindFailed,
};

/// A response keeps the connection alive only for an authenticated client:
/// a stranger would hold one of the four unauthenticated slots forever.
bool lanKeepsConnection({
  required bool requestWantsClose,
  required bool authenticated,
}) => !requestWantsClose && authenticated;

// --- Pairing on the phone (§6.3) ---------------------------------------------

const Duration pairingLifetime = Duration(seconds: 120);
const Duration pairingAfterAnnounce = Duration(seconds: 30);

/// The conditions that fail `beginPairing` at once, with no announce: the
/// same rows as `decidePairingOffer`, checked again because the network
/// changes between the screen and the tap. Null if it can proceed.
LanServePairingOutcome? pairingPreconditionFailure({
  required bool sharingWanted,
  required bool held,
  required bool wifiUp,
  required WifiNetwork? network,
  required String host,
}) {
  if (!sharingWanted) return LanServePairingOutcome.sharingOff;
  if (!held) return LanServePairingOutcome.serviceStopped;
  if (!wifiUp) return LanServePairingOutcome.noWifi;
  if (network == null) return LanServePairingOutcome.noIpv4;
  if (!ipv4InPrefix(host, network.wifiPrefix)) {
    return LanServePairingOutcome.notSameNetwork;
  }
  return null;
}

/// After an accepted announce at most 30 s are left for the claim, counted
/// from when the announce was sent.
int pairingExpiryAfterAnnounce({
  required int expiresAtMs,
  required int announcedAtMs,
}) {
  final after = announcedAtMs + pairingAfterAnnounce.inMilliseconds;
  return expiresAtMs < after ? expiresAtMs : after;
}

// --- Limits (§10) ------------------------------------------------------------

const int lanMaxUnauthenticated = 4;
const int lanMaxUnauthenticatedPerIp = 2;
const int lanMaxAuthenticated = 8;
const Duration lanHandshakeAndHead = Duration(seconds: 10);
const Duration lanIdleKeepAlive = Duration(seconds: 30);
const Duration lanWriteStall = Duration(seconds: 60);

/// A connection just accepted: whoever is not yet authenticated has a small
/// budget.
bool admitUnauthenticated({required int total, required int fromSameAddress}) =>
    total < lanMaxUnauthenticated &&
    fromSameAddress < lanMaxUnauthenticatedPerIp;

bool admitAuthenticated(int total) => total < lanMaxAuthenticated;

/// `internal_error` only if the request was read and no byte of its response
/// went out: after that a `500` would be read as the rest of the response.
bool lanInternalErrorWanted({
  required bool requestRead,
  required bool responseStarted,
}) => requestRead && !responseStarted;

enum StreamAdmission { admit, admitClosingOldest, tooMany }

/// Two streams per client, four in all. A third from the same client closes
/// its oldest instead of being refused: mpv reloads at every seek, and its
/// earlier connection may not have closed yet.
StreamAdmission admitStream({required int ofClient, required int total}) {
  if (ofClient >= lanMaxStreamsPerClient) {
    return StreamAdmission.admitClosingOldest;
  }
  if (total >= lanMaxStreamsTotal) return StreamAdmission.tooMany;
  return StreamAdmission.admit;
}

/// No limit on the total time (phase 2 holds reads): only on a stalled write.
bool writeStalled({required int? writingSinceMs, required int nowMs}) =>
    writingSinceMs != null &&
    nowMs - writingSinceMs >= lanWriteStall.inMilliseconds;

/// How long after the last stream the app is still held for the next one:
/// mpv reconnects at every seek, and a paused film opens a new stream when it
/// resumes. The same 60 s as the upload's restore.
const Duration lanStreamingTail = Duration(seconds: 60);

/// Whether the keep-alive should hold the app for a paired device: while it
/// streams, and for [lanStreamingTail] after the last stream closed.
bool lanStreamingHeld({
  required int activeStreams,
  required int? lastStreamEndedMs,
  required int nowMs,
}) =>
    activeStreams > 0 ||
    (lastStreamEndedMs != null &&
        nowMs - lastStreamEndedMs < lanStreamingTail.inMilliseconds);

// --- amuled's bandwidth during a stream (§5.5) -------------------------------

enum UploadTrigger { streamStarted, idle60s, engineReady }

class UploadRecord {
  const UploadRecord({required this.previousUp, required this.applied});

  final int previousUp;
  final LanBandwidthLimits applied;

  @override
  bool operator ==(Object other) =>
      other is UploadRecord &&
      other.previousUp == previousUp &&
      other.applied == applied;

  @override
  int get hashCode => Object.hash(previousUp, applied);
}

sealed class UploadAction {
  const UploadAction();
}

class UploadNone extends UploadAction {
  const UploadNone();
}

/// First [record] is written, then the upload is set to [patchUp].
class UploadLower extends UploadAction {
  const UploadLower(this.record, this.patchUp);
  final UploadRecord record;
  final int patchUp;
}

/// The upload is put back to [patchUp], then the record is deleted.
class UploadRestore extends UploadAction {
  const UploadRestore(this.patchUp);
  final int patchUp;
}

/// Someone changed the limits meanwhile: the record is deleted, nothing more.
class UploadForget extends UploadAction {
  const UploadForget();
}

const Duration uploadIdleRestore = Duration(seconds: 60);

/// [prefs] is null when the limits could not be read.
UploadAction decideUpload({
  required UploadTrigger trigger,
  required int activeStreams,
  required bool engineActive,
  required LanBandwidthLimits? prefs,
  required UploadRecord? record,
  required int capKibps,
}) {
  switch (trigger) {
    case UploadTrigger.streamStarted:
      if (!engineActive || record != null || prefs == null) {
        return const UploadNone();
      }
      if (prefs.up != 0 && prefs.up <= capKibps) return const UploadNone();
      return UploadLower(
        UploadRecord(
          previousUp: prefs.up,
          applied: LanBandwidthLimits(down: prefs.down, up: capKibps),
        ),
        capKibps,
      );
    case UploadTrigger.idle60s:
    case UploadTrigger.engineReady:
      if (record == null ||
          activeStreams > 0 ||
          !engineActive ||
          prefs == null) {
        return const UploadNone();
      }
      return prefs == record.applied
          ? UploadRestore(record.previousUp)
          : const UploadForget();
  }
}

/// Whether reading the limits is worth it: when the decision would be
/// «nothing» anyway, nothing is asked of amuleapi.
bool uploadNeedsPrefs({
  required UploadTrigger trigger,
  required int activeStreams,
  required bool engineActive,
  required UploadRecord? record,
}) => switch (trigger) {
  UploadTrigger.streamStarted => engineActive && record == null,
  UploadTrigger.idle60s || UploadTrigger.engineReady =>
    engineActive && record != null && activeStreams == 0,
};

/// When to try a failed restore once more, or null for never: once, after
/// [uploadIdleRestore]. Kotlin also waits for the end of amuleapi's login
/// block; here the app's own client logs in, and its interceptor keeps that
/// wait.
Duration? uploadRestoreRetryDelay({
  required UploadTrigger trigger,
  required bool alreadyRetried,
  required bool recordLeft,
  required int activeStreams,
  required bool engineActive,
}) {
  if (trigger == UploadTrigger.streamStarted || alreadyRetried) return null;
  if (!recordLeft || activeStreams > 0 || !engineActive) return null;
  return uploadIdleRestore;
}

String serializeUploadRecord(UploadRecord record) => jsonEncode({
  'previousUp': record.previousUp,
  'applied': {'down': record.applied.down, 'up': record.applied.up},
});

/// An unreadable record counts as no record: what to put back is no longer
/// known.
UploadRecord? parseUploadRecord(String text) {
  try {
    return switch (jsonDecode(text)) {
      {
        'previousUp': final int previousUp,
        'applied': {'down': final int down, 'up': final int up},
      } =>
        UploadRecord(
          previousUp: previousUp,
          applied: LanBandwidthLimits(down: down, up: up),
        ),
      _ => null,
    };
  } on FormatException {
    return null;
  }
}

// --- Who is playing (§9) -----------------------------------------------------

/// After a file's last stream, how long it is still shown: mpv reopens the
/// connection at every seek, and without this tail the banner would flicker.
const Duration lanPlaybackLinger = Duration(seconds: 10);

/// A stream opened by the server: which client reads which file.
typedef LanStreamFact = ({String clientId, String fileId});

class LanPlaybacks {
  const LanPlaybacks({
    required this.shown,
    required this.lingering,
    required this.nextExpiryMs,
  });

  /// Once per client and file, in an order that does not change between a
  /// stream and its tail.
  final List<LanStreamFact> shown;

  /// For each playback with no streams, when it lost the last one.
  final Map<LanStreamFact, int> lingering;

  /// When the first tail expires; null with no tails.
  final int? nextExpiryMs;
}

/// [blocked] are the clients whose playback the phone stopped: not shown,
/// and their tails go at once. [nowMs] is a monotonic clock.
LanPlaybacks lanPlaybacksOf({
  required List<LanStreamFact> previous,
  required List<LanStreamFact> streams,
  required Map<LanStreamFact, int> lingering,
  required Set<String> blocked,
  required int nowMs,
}) {
  final live = {
    for (final fact in streams)
      if (!blocked.contains(fact.clientId)) fact,
  };
  // A client streaming another file has moved on: its old file's tail would
  // show one device as two for ten seconds.
  final liveClients = {for (final fact in live) fact.clientId};
  final ended = previous.toSet().difference(live);
  final merged = {
    ...lingering,
    for (final fact in ended)
      if (!lingering.containsKey(fact)) fact: nowMs,
  };
  final updated = {
    for (final MapEntry(key: fact, value: sinceMs) in merged.entries)
      if (!live.contains(fact) &&
          !blocked.contains(fact.clientId) &&
          !liveClients.contains(fact.clientId) &&
          nowMs - sinceMs < lanPlaybackLinger.inMilliseconds)
        fact: sinceMs,
  };
  final shown = {...live, ...updated.keys}.toList()
    ..sort((a, b) {
      final byClient = a.clientId.compareTo(b.clientId);
      return byClient != 0 ? byClient : a.fileId.compareTo(b.fileId);
    });
  final firstSince = updated.values.isEmpty
      ? null
      : updated.values.reduce((a, b) => a < b ? a : b);
  return LanPlaybacks(
    shown: shown,
    lingering: updated,
    nextExpiryMs: firstSince == null
        ? null
        : firstSince + lanPlaybackLinger.inMilliseconds,
  );
}

enum LanBlockEvent {
  /// The phone stopped this client's playback.
  stopped,

  /// The client asked for the file list: every reopen does (§9).
  filesListed,
}

/// A stopped client gets `playback_stopped` for every content request (§10)
/// until it asks for the list again. The block lives in memory.
Set<String> lanBlockedAfter(
  Set<String> blocked,
  String clientId,
  LanBlockEvent event,
) => switch (event) {
  LanBlockEvent.stopped => {...blocked, clientId},
  LanBlockEvent.filesListed => {...blocked}..remove(clientId),
};

// --- Stored files (§4.2, §7) -------------------------------------------------

class KnownNetwork {
  const KnownNetwork({required this.id, required this.addedAtMs});
  final String id;
  final int addedAtMs;
}

String serializeLanClients(List<LanClientRecord> clients) => jsonEncode({
  'clients': [
    for (final client in clients)
      {
        'id': client.id,
        'name': client.name,
        'tokenSha256': client.tokenSha256,
        'pairedAtMs': client.pairedAtMs,
      },
  ],
});

final RegExp _sha256Hex = RegExp(r'^[0-9a-f]{64}$');

/// An unreadable file counts as no clients: each will have to pair again,
/// which is better than a token accepted by mistake. A truncated entry is
/// skipped.
List<LanClientRecord> parseLanClients(String text) {
  final Object? decoded;
  try {
    decoded = jsonDecode(text);
  } on FormatException {
    return const [];
  }
  if (decoded case {'clients': final List<Object?> clients}) {
    return [
      for (final item in clients)
        if (item case {
          'id': final String id,
          'name': final String name,
          'tokenSha256': final String hash,
          'pairedAtMs': final int pairedAtMs,
        } when _sha256Hex.hasMatch(hash))
          LanClientRecord(
            id: id,
            name: name,
            tokenSha256: hash,
            pairedAtMs: pairedAtMs,
          ),
    ];
  }
  return const [];
}

String serializeKnownNetworks(List<KnownNetwork> networks) => jsonEncode({
  'networks': [
    for (final network in networks)
      {'id': network.id, 'addedAtMs': network.addedAtMs},
  ],
});

List<KnownNetwork> parseKnownNetworks(String text) {
  final Object? decoded;
  try {
    decoded = jsonDecode(text);
  } on FormatException {
    return const [];
  }
  if (decoded case {'networks': final List<Object?> networks}) {
    return [
      for (final item in networks)
        if (item case {'id': final String id, 'addedAtMs': final int added})
          KnownNetwork(id: id, addedAtMs: added),
    ];
  }
  return const [];
}

/// A network already known is not added twice: the date of the first time
/// stays.
List<KnownNetwork> withKnownNetwork(
  List<KnownNetwork> networks,
  String id,
  int nowMs,
) => networks.any((network) => network.id == id)
    ? networks
    : [...networks, KnownNetwork(id: id, addedAtMs: nowMs)];
