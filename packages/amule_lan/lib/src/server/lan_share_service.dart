import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../models/lan_serve.dart';
import '../observable_value.dart';
import '../pairing_crypto.dart';
import '../services/pairing_link.dart';
import 'lan_relay_isolate.dart';
import 'lan_relay_server.dart';
import 'lan_serve_ports.dart';
import 'lan_server_decisions.dart';
import 'lan_server_protocol.dart';

/// Home sharing on a phone whose server is Dart (the iPhone,
/// docs/plans/ios.md, phase 6): the person's choice, the Wi-Fi, the known
/// networks, the paired clients, the pending pairing, the loopback server
/// and the native TLS front in front of it, amuled's upload while a device
/// plays. The Dart twin of the Kotlin `AmuleLanSharing` and
/// `AmuleLanUpload`: the decisions are in lan_server_decisions.dart and
/// lan_server_protocol.dart, here the effects.
///
/// Built and started by the app's composition root, like every service that
/// listens to events from outside: the front's facts and the engine's state
/// arrive at any time. Lives as long as the process.
class LanShareService {
  LanShareService({
    required this._front,
    required this._bandwidth,
    required this._engineActive,
    required int port,
    required int streamUploadCapKibps,
    void Function(String message)? log,
    int Function()? nowMs,
    int Function()? wallClockMs,
    Timer Function(Duration delay, void Function() callback)? timer,
    Random? random,
  }) : _port = port,
       _capKibps = streamUploadCapKibps,
       _log = log ?? ((_) {}),
       _nowMs = nowMs ?? _monotonicMs(),
       _wallClockMs =
           wallClockMs ?? (() => DateTime.now().millisecondsSinceEpoch),
       _timer = timer ?? Timer.new,
       _random = random ?? Random.secure(),
       _state = MutableObservableValue(
         LanServeState(
           enabled: false,
           listening: false,
           reason: LanServePauseReason.off,
           port: port,
         ),
       );

  final LanServeFront _front;
  final LanServeBandwidth _bandwidth;
  final ObservableValue<bool> _engineActive;
  final int _port;
  final int _capKibps;
  final void Function(String message) _log;
  final int Function() _nowMs;
  final int Function() _wallClockMs;
  final Timer Function(Duration, void Function()) _timer;
  final Random _random;

  final MutableObservableValue<LanServeState> _state;
  final MutableObservableValue<List<LanServedClient>> _clientsView =
      MutableObservableValue(const []);
  final MutableObservableValue<List<LanServedPlayback>> _playbacksView =
      MutableObservableValue(const []);

  ObservableValue<LanServeState> get state => _state;
  ObservableValue<List<LanServedClient>> get clients => _clientsView;
  ObservableValue<List<LanServedPlayback>> get playbacks => _playbacksView;

  LanFrontIdentity? _identity;
  bool _wanted = false;
  List<LanClientRecord> _clients = const [];
  List<KnownNetwork> _networks = const [];
  UploadRecord? _uploadRecord;

  LanRelayIsolate? _relay;
  String? _relaySecret;
  String? _openAddress;
  bool? _openAdvertise;
  String? _bindFailedAddress;
  _PendingPairing? _pending;
  LanListenerDecision _decision = const LanOff(LanServePauseReason.off);

  Map<String, LanServedFile> _fileIndex = const {};
  List<LanStreamFact> _streamFacts = const [];
  Map<LanStreamFact, int> _lingering = const {};
  List<LanStreamFact> _shown = const [];
  Set<String> _blocked = const {};
  Timer? _lingerExpiry;
  int _activeStreams = 0;
  int? _lastStreamEndedMs;
  Timer? _streamingTail;
  bool? _streamingSent;
  Timer? _idleRestore;
  bool _lastEngineActive = false;

  // Every listener decision and its effects, one after the other: a fact
  // arriving while the front opens must not interleave with it.
  Future<void> _queue = Future.value();
  // amuled's upload on its own line: a slow amuleapi must not hold the
  // listener.
  Future<void> _uploadQueue = Future.value();

  /// Loads the identity and what was stored, and starts following the front
  /// and the engine. The identity is prepared at once, whatever the stored
  /// choice: the choice itself is stored in the folder the front gives, and
  /// after the first time the key is only loaded.
  Future<void> start() async {
    _front.facts.addListener(_onFacts);
    _engineActive.addListener(_onEngineActive);
    _lastEngineActive = _engineActive.value;
    await _serialized(() async {
      await _loadIdentity();
      await _apply();
    });
    if (_lastEngineActive) _scheduleUpload(UploadTrigger.engineReady);
  }

  /// The person's switch. Off cancels a pending pairing.
  Future<void> setEnabled(bool enabled) => _serialized(() async {
    final identity = _identity ?? await _loadIdentity();
    if (identity == null) return;
    _wanted = enabled;
    _writeFile(identity, _sharingFile, jsonEncode({'enabled': enabled}));
    if (!enabled) _finishPending(LanServePairingOutcome.cancelled);
    _bindFailedAddress = null;
    await _apply();
  });

  /// Removes the client and closes its streams; the last one takes the known
  /// networks with it.
  Future<void> revoke(String clientId) => _serialized(() async {
    _revokeNow(clientId);
    await _apply();
  });

  /// Stops a device's playback: it stays paired, its streams close, and its
  /// content requests get `playback_stopped` until it lists the files again.
  /// The block first, then the close: the player that reconnects at once
  /// must already find it.
  void stopPlayback(String clientId) {
    _blocked = lanBlockedAfter(_blocked, clientId, LanBlockEvent.stopped);
    _trackPlaybacks(_streamFacts);
    // The block first, on the same port as the close: the isolate reads
    // them in order.
    _relay
      ?..updateBlocked(_blocked)
      ..closeClient(clientId);
  }

  Future<void> cancelPairing() => _serialized(() async {
    _finishPending(LanServePairingOutcome.cancelled);
    await _apply();
  });

  /// Announces the phone to the QR code's client and waits for its claim.
  /// Answers once. Throws [ArgumentError] for a link the parser would not
  /// have produced.
  Future<LanServePairingOutcome> beginPairing({
    required String host,
    required int port,
    required String secretHex,
    required String name,
  }) {
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(secretHex)) {
      throw ArgumentError.value(secretHex, 'secretHex', 'not 32 hex');
    }
    if (port < 1 || port > 65535) {
      throw ArgumentError.value(port, 'port');
    }
    final clientName = sanitizeDeviceName(name);
    if (clientName.isEmpty) throw ArgumentError.value(name, 'name', 'empty');
    final outcome = Completer<LanServePairingOutcome>();
    unawaited(
      _serialized(() async {
        // Only one pending: the new one replaces the old one.
        _finishPending(LanServePairingOutcome.cancelled);
        final identity = _identity ?? await _loadIdentity();
        if (identity == null) {
          outcome.complete(LanServePairingOutcome.unavailable);
          return;
        }
        final facts = _front.facts.value;
        final failure = pairingPreconditionFailure(
          sharingWanted: _wanted,
          held: facts.held,
          wifiUp: facts.wifiUp,
          network: _network(facts),
          host: host,
        );
        if (failure != null) {
          outcome.complete(failure);
          return;
        }
        final started = _PendingPairing(
          secret: hexBytes(secretHex),
          name: clientName,
          host: host,
          port: port,
          expiresAtMs: _nowMs() + pairingLifetime.inMilliseconds,
          outcome: outcome,
        );
        _pending = started;
        _scheduleExpiry(started);
        _bindFailedAddress = null;
        await _apply();
        final decision = _decision;
        if (decision is! LanListen || _openAddress == null) {
          _finishPending(LanServePairingOutcome.bindFailed);
          await _apply();
          return;
        }
        unawaited(_announce(identity, started, decision.address));
      }),
    );
    return outcome.future;
  }

  // --- The server's questions ----------------------------------------------

  late final LanRelayEvents _events = LanRelayEvents(
    claim: _claim,
    revoke: (clientId) {
      _revokeNow(clientId);
      unawaited(_serialized(_apply));
    },
    streamsChanged: _onStreamsChanged,
    filesListed: (clientId) {
      _blocked = lanBlockedAfter(_blocked, clientId, LanBlockEvent.filesListed);
      _relay?.updateBlocked(_blocked);
    },
    indexChanged: (byId) {
      _fileIndex = byId;
      _publishPlaybacks();
    },
  );

  (LanClaimReply, List<LanClientRecord>) _claim(String? body) {
    final identity = _identity;
    final current = _pending;
    final expected = current == null || identity == null
        ? null
        : claimProof(secret: current.secret, fingerprint: identity.fingerprint);
    final code = decideClaim(expectedProof: expected, body: body);
    if (code != null) return (LanClaimFailed(code), _clients);
    final token = _randomHex(32);
    final clientId = _randomHex(16);
    final clients = [
      ..._clients,
      LanClientRecord(
        id: clientId,
        name: current!.name,
        tokenSha256: tokenSha256(token),
        pairedAtMs: _wallClockMs(),
      ),
    ];
    // Written first: a client is paired only once the file says so.
    _writeFile(identity!, _clientsFile, serializeLanClients(clients));
    _clients = clients;
    // The only way a network becomes known: no «share here too».
    final network = _network(_front.facts.value);
    if (network != null) {
      _networks = withKnownNetwork(
        _networks,
        network.networkId,
        _wallClockMs(),
      );
      _writeFile(identity, _networksFile, serializeKnownNetworks(_networks));
    }
    _pending = null;
    current.expiry?.cancel();
    current.outcome.complete(LanServePairingOutcome.paired);
    _publishClients();
    // Now the network is known: the Bonjour record starts.
    unawaited(_serialized(_apply));
    return (LanClaimIssued(token: token, clientId: clientId), _clients);
  }

  void _revokeNow(String clientId) {
    final identity = _identity;
    if (identity == null) return;
    _clients = [
      for (final client in _clients)
        if (client.id != clientId) client,
    ];
    _writeFile(identity, _clientsFile, serializeLanClients(_clients));
    // With no clients there is nobody to be found by: the networks go too.
    if (_clients.isEmpty) {
      _deleteFile(identity, _networksFile);
      _networks = const [];
    }
    _relay
      ?..updateClients(_clients)
      ..closeClient(clientId);
    _publishClients();
    _trackPlaybacks(_streamFacts);
  }

  void _onStreamsChanged(List<LanStreamFact> streams) {
    // A server already closed: its streams ended with it.
    if (_relay == null) return;
    final previous = _activeStreams;
    _activeStreams = streams.length;
    _trackPlaybacks(streams);
    _onStreamCount(previous, streams.length);
  }

  // --- Who is playing --------------------------------------------------------

  void _trackPlaybacks(List<LanStreamFact> current) {
    final result = lanPlaybacksOf(
      previous: _streamFacts,
      streams: current,
      lingering: _lingering,
      blocked: _blocked,
      nowMs: _nowMs(),
    );
    _streamFacts = current;
    _lingering = result.lingering;
    _lingerExpiry?.cancel();
    final expiresAt = result.nextExpiryMs;
    _lingerExpiry = expiresAt == null
        ? null
        : _timer(
            Duration(milliseconds: max(0, expiresAt - _nowMs())),
            () => _trackPlaybacks(_streamFacts),
          );
    _shown = result.shown;
    _publishPlaybacks();
  }

  // A client revoked meanwhile, or a file gone from the index, is not shown:
  // there is no name to give.
  void _publishPlaybacks() {
    final names = {for (final client in _clients) client.id: client.name};
    final next = List<LanServedPlayback>.unmodifiable([
      for (final fact in _shown)
        if ((names[fact.clientId], _fileIndex[fact.fileId]) case (
          final String name,
          final LanServedFile file,
        ))
          LanServedPlayback(
            clientId: fact.clientId,
            clientName: name,
            fileName: file.entry.displayName,
          ),
    ]);
    // A list's `==` is identity: publish only a real change.
    if (!_sameItems(next, _playbacksView.value)) _playbacksView.value = next;
  }

  void _publishClients() {
    final next = List<LanServedClient>.unmodifiable([
      for (final client in _clients)
        LanServedClient(
          id: client.id,
          name: client.name,
          pairedAtMs: client.pairedAtMs,
        ),
    ]);
    if (!_sameItems(next, _clientsView.value)) _clientsView.value = next;
  }

  // --- Streams: the keep-alive and amuled's upload ---------------------------

  void _onStreamCount(int previous, int current) {
    if (previous == current) return;
    if (previous == 0 && current > 0) {
      _idleRestore?.cancel();
      _idleRestore = null;
      _scheduleUpload(UploadTrigger.streamStarted);
    } else if (previous > 0 && current == 0) {
      _lastStreamEndedMs = _nowMs();
      _idleRestore?.cancel();
      _idleRestore = _timer(
        uploadIdleRestore,
        () => _scheduleUpload(UploadTrigger.idle60s),
      );
    }
    _applyStreaming();
  }

  void _applyStreaming() {
    final held = lanStreamingHeld(
      activeStreams: _activeStreams,
      lastStreamEndedMs: _lastStreamEndedMs,
      nowMs: _nowMs(),
    );
    _streamingTail?.cancel();
    _streamingTail = null;
    if (held && _activeStreams == 0) {
      final left =
          _lastStreamEndedMs! + lanStreamingTail.inMilliseconds - _nowMs();
      _streamingTail = _timer(
        Duration(milliseconds: max(0, left)),
        _applyStreaming,
      );
    }
    if (_streamingSent == held) return;
    _streamingSent = held;
    _front.setStreaming(held);
  }

  void _onEngineActive() {
    final active = _engineActive.value;
    final cameUp = active && !_lastEngineActive;
    _lastEngineActive = active;
    if (cameUp) _scheduleUpload(UploadTrigger.engineReady);
  }

  void _scheduleUpload(UploadTrigger trigger, {bool retried = false}) {
    _uploadQueue = _uploadQueue.then(
      (_) => _runUpload(trigger, retried: retried).catchError((Object error) {
        _log('Upload policy not applied: ${error.runtimeType}');
      }),
    );
  }

  Future<void> _runUpload(
    UploadTrigger trigger, {
    required bool retried,
  }) async {
    final identity = _identity;
    if (identity == null) return;
    final record = _uploadRecord;
    final engineActive = _engineActive.value;
    final prefs =
        uploadNeedsPrefs(
          trigger: trigger,
          activeStreams: _activeStreams,
          engineActive: engineActive,
          record: record,
        )
        ? await _bandwidth.read()
        : null;
    switch (decideUpload(
      trigger: trigger,
      activeStreams: _activeStreams,
      engineActive: engineActive,
      prefs: prefs,
      record: record,
      capKibps: _capKibps,
    )) {
      case UploadNone():
        break;
      case UploadLower(:final record, :final patchUp):
        // The record first: a kill after the change must find what to put
        // back.
        _setUploadRecord(identity, record);
        if (!await _bandwidth.setUpload(patchUp)) {
          _log('Upload not lowered: restored in 60 s or at the next start');
        }
      case UploadRestore(:final patchUp):
        if (await _bandwidth.setUpload(patchUp)) {
          _setUploadRecord(identity, null);
        }
      case UploadForget():
        _setUploadRecord(identity, null);
    }
    final retry = uploadRestoreRetryDelay(
      trigger: trigger,
      alreadyRetried: retried,
      recordLeft: _uploadRecord != null,
      activeStreams: _activeStreams,
      engineActive: _engineActive.value,
    );
    if (retry == null) return;
    _log('Upload not restored: one more attempt in ${retry.inSeconds} s');
    // In the idle restore's place, so that a stream starting meanwhile
    // cancels it.
    _idleRestore?.cancel();
    _idleRestore = _timer(
      retry,
      () => _scheduleUpload(UploadTrigger.idle60s, retried: true),
    );
  }

  void _setUploadRecord(LanFrontIdentity identity, UploadRecord? record) {
    _uploadRecord = record;
    if (record == null) {
      _deleteFile(identity, _uploadFile);
    } else {
      _writeFile(identity, _uploadFile, serializeUploadRecord(record));
    }
    _publishState();
  }

  // --- Listening -------------------------------------------------------------

  void _onFacts() {
    unawaited(
      _serialized(() async {
        _bindFailedAddress = null;
        await _apply();
      }),
    );
  }

  WifiNetwork? _network(LanFrontFacts facts) =>
      facts.wifiUp ? iosWifiNetworkOf(facts) : null;

  LanListenerDecision _decide() {
    final facts = _front.facts.value;
    final network = _network(facts);
    return decideLanListener(
      LanListenerFacts(
        sharingWanted: _identity != null && _wanted,
        held: facts.held,
        wifiUp: facts.wifiUp,
        network: network,
        known:
            network != null &&
            _networks.any((known) => known.id == network.networkId),
        pairingPending: _pending != null,
        bindFailed:
            network != null && _bindFailedAddress == network.bindAddress,
      ),
    );
  }

  // In the queue: decides, and opens or closes the server and the front.
  Future<void> _apply() async {
    final decision = _decide();
    _decision = decision;
    switch (decision) {
      case LanOff():
        await _closeServer();
      case LanListen(:final address, :final advertise):
        if (_openAddress != address) await _closeServer();
        if (_openAddress == null || _openAdvertise != advertise) {
          final relay = _relay ??= await LanRelayIsolate.spawn(
            secret: _relaySecret = newRelaySecret(_random),
            incomingDir: _identity!.incomingDir,
            clients: _clients,
            blocked: _blocked,
            events: _events,
          );
          // What changed while it was spawning («Interrompi», a revocation)
          // was sent to no isolate: the mirrors start from now.
          relay
            ..updateClients(_clients)
            ..updateBlocked(_blocked);
          final LanFrontOpenResult result;
          try {
            result = await _front.open(
              address: address,
              port: _port,
              relayPort: relay.port,
              relaySecret: _relaySecret!,
              advertise: advertise,
            );
          } on Object catch (error) {
            _log('The front did not open: ${error.runtimeType}');
            return _bindFailed(address);
          }
          if (result == LanFrontOpenResult.bindFailed) {
            return _bindFailed(address);
          }
          _openAddress = address;
          _openAdvertise = advertise;
        }
    }
    _publishState();
  }

  Future<void> _bindFailed(String address) async {
    _bindFailedAddress = address;
    await _closeServer();
    await _apply();
  }

  // The front goes before the port: whoever found it afterwards would look
  // for a closed server.
  Future<void> _closeServer() async {
    final relay = _relay;
    if (relay == null && _openAddress == null) return;
    if (_openAddress != null) {
      try {
        await _front.close();
      } on Object catch (error) {
        _log('The front did not close: ${error.runtimeType}');
      }
    }
    _openAddress = null;
    _openAdvertise = null;
    _relay = null;
    _relaySecret = null;
    // No tail: without a server nobody reconnects, and the banner goes at
    // once.
    _streamFacts = const [];
    _lingering = const {};
    _shown = const [];
    _lingerExpiry?.cancel();
    _lingerExpiry = null;
    _publishPlaybacks();
    final previous = _activeStreams;
    _activeStreams = 0;
    await relay?.close();
    _onStreamCount(previous, 0);
  }

  void _publishState() {
    final facts = _front.facts.value;
    final network = _network(facts);
    final listening = _openAddress != null;
    _state.value = LanServeState(
      enabled: _wanted,
      listening: listening,
      reason: lanReasonOf(listening: listening, decision: _decision),
      wifiPrefix: network?.wifiPrefix,
      onKnownNetwork:
          network != null &&
          _networks.any((known) => known.id == network.networkId),
      port: _port,
      uploadLowered: _uploadRecord != null,
    );
  }

  // --- Pairing ---------------------------------------------------------------

  Future<void> _announce(
    LanFrontIdentity identity,
    _PendingPairing started,
    String address,
  ) async {
    final name = switch (sanitizeDeviceName(identity.deviceName)) {
      '' => _fallbackDeviceName,
      final name => name,
    };
    final body = announceJson(
      host: address,
      port: _port,
      fingerprint: identity.fingerprint,
      name: name,
      mac: announceMac(
        secret: started.secret,
        host: address,
        port: _port,
        fingerprint: identity.fingerprint,
        name: name,
      ),
    );
    final sentAtMs = _nowMs();
    final accepted = await postAnnounce(
      host: started.host,
      port: started.port,
      body: body,
    );
    await _serialized(() async {
      if (!identical(_pending, started)) return;
      if (!accepted) {
        _finishPending(LanServePairingOutcome.announceFailed);
        await _apply();
        return;
      }
      started.expiresAtMs = pairingExpiryAfterAnnounce(
        expiresAtMs: started.expiresAtMs,
        announcedAtMs: sentAtMs,
      );
      _scheduleExpiry(started);
    });
  }

  void _scheduleExpiry(_PendingPairing started) {
    started.expiry?.cancel();
    started.expiry = _timer(
      Duration(milliseconds: max(0, started.expiresAtMs - _nowMs())),
      () => unawaited(
        _serialized(() async {
          if (!identical(_pending, started)) return;
          _finishPending(LanServePairingOutcome.expired);
          await _apply();
        }),
      ),
    );
  }

  /// Closes the pending pairing, if any, with [outcome]. Does not reapply the
  /// listener: the caller does.
  void _finishPending(LanServePairingOutcome outcome) {
    final finished = _pending;
    if (finished == null) return;
    _pending = null;
    finished.expiry?.cancel();
    finished.outcome.complete(outcome);
  }

  // --- Stored files ----------------------------------------------------------

  // The identity, and with it what was stored. A fingerprint other than the
  // stored one means a new key: the clients and networks paired with the
  // earlier one are useless now, and are deleted before listening.
  Future<LanFrontIdentity?> _loadIdentity() async {
    final LanFrontIdentity? identity;
    try {
      identity = await _front.prepare();
    } on Object catch (error) {
      _log('No TLS identity: ${error.runtimeType}');
      return null;
    }
    if (identity == null) return null;
    _identity = identity;
    final stored = _readFile(identity, _identityFile);
    final storedFingerprint = stored == null
        ? null
        : switch (_decodeOrNull(stored)) {
            {'fingerprint': final String fingerprint} => fingerprint,
            _ => null,
          };
    if (storedFingerprint != identity.fingerprint) {
      if (storedFingerprint != null) {
        _deleteFile(identity, _clientsFile);
        _deleteFile(identity, _networksFile);
      }
      _writeFile(
        identity,
        _identityFile,
        jsonEncode({'fingerprint': identity.fingerprint}),
      );
    }
    _wanted = switch (_decodeOrNull(_readFile(identity, _sharingFile))) {
      {'enabled': true} => true,
      _ => false,
    };
    _clients = parseLanClients(_readFile(identity, _clientsFile) ?? '');
    _networks = parseKnownNetworks(_readFile(identity, _networksFile) ?? '');
    _uploadRecord = switch (_readFile(identity, _uploadFile)) {
      final String text => parseUploadRecord(text),
      null => null,
    };
    _publishClients();
    return identity;
  }

  static Object? _decodeOrNull(String? text) {
    if (text == null) return null;
    try {
      return jsonDecode(text);
    } on FormatException {
      return null;
    }
  }

  String? _readFile(LanFrontIdentity identity, String name) {
    final file = File('${identity.dataDir}/$name');
    try {
      return file.existsSync() ? file.readAsStringSync() : null;
    } on FileSystemException {
      return null;
    }
  }

  // Written whole and renamed: a kill halfway leaves the old file.
  void _writeFile(LanFrontIdentity identity, String name, String text) {
    final target = '${identity.dataDir}/$name';
    final temporary = File('$target.tmp')..writeAsStringSync(text, flush: true);
    temporary.renameSync(target);
  }

  void _deleteFile(LanFrontIdentity identity, String name) {
    final file = File('${identity.dataDir}/$name');
    if (file.existsSync()) file.deleteSync();
  }

  // --- Helpers ---------------------------------------------------------------

  Future<void> _serialized(Future<void> Function() task) {
    final next = _queue.then((_) => task()).catchError((Object error) {
      _log('Sharing: ${error.runtimeType}');
    });
    _queue = next;
    return next;
  }

  String _randomHex(int bytes) =>
      hexOf([for (var i = 0; i < bytes; i++) _random.nextInt(256)]);

  static int Function() _monotonicMs() {
    final clock = Stopwatch()..start();
    return () => clock.elapsedMilliseconds;
  }

  static const String _identityFile = 'identity.json';
  static const String _sharingFile = 'sharing.json';
  static const String _clientsFile = 'clients.json';
  static const String _networksFile = 'networks.json';
  static const String _uploadFile = 'upload.json';

  // The announce's name when the phone gives none (Kotlin: `Android`).
  static const String _fallbackDeviceName = 'iPhone';
}

bool _sameItems<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

class _PendingPairing {
  _PendingPairing({
    required this.secret,
    required this.name,
    required this.host,
    required this.port,
    required this.expiresAtMs,
    required this.outcome,
  });

  final List<int> secret;
  final String name;
  final String host;
  final int port;
  int expiresAtMs;
  final Completer<LanServePairingOutcome> outcome;
  Timer? expiry;
}

/// §6.4: the announce, `POST /api/v1/pairing/announce` over plain HTTP to
/// the client's pairing listener, 10 s in all. True only on a `204`.
///
/// A socket and HTTP/1.1 written by hand rather than `dart:io`'s
/// `HttpClient`: one request, one status line to read, and the `HttpClient`s
/// of this package are the pinned ones, built in one place.
Future<bool> postAnnounce({
  required String host,
  required int port,
  required String body,
  Duration timeout = const Duration(seconds: 10),
}) async {
  Socket? socket;
  try {
    return await () async {
      socket = await Socket.connect(host, port, timeout: timeout);
      final bytes = utf8.encode(body);
      socket!
        ..add(
          latin1.encode(
            'POST /api/v1/pairing/announce HTTP/1.1\r\n'
            'Host: $host:$port\r\n'
            'Content-Type: application/json\r\n'
            'Content-Length: ${bytes.length}\r\n'
            'Connection: close\r\n'
            '\r\n',
          ),
        )
        ..add(bytes);
      await socket!.flush();
      final received = <int>[];
      await for (final chunk in socket!) {
        received.addAll(chunk);
        final newline = received.indexOf(0x0A);
        if (newline >= 0) {
          final statusLine = latin1.decode(received.sublist(0, newline));
          return RegExp(r'^HTTP/1\.[01] 204(?: |\r|$)').hasMatch(statusLine);
        }
        if (received.length > 1024) return false;
      }
      return false;
    }().timeout(timeout);
  } on Object {
    // A refusal, a network that does not answer, an address that does not
    // open: for the phone it is the same outcome.
    return false;
  } finally {
    socket?.destroy();
  }
}
