import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../exceptions/lan_exception.dart';
import '../models/lan_interface.dart';
import '../models/paired_phone.dart';
import '../models/pairing_announce.dart';
import '../models/pairing_claim.dart';
import '../models/pairing_listener_state.dart';
import '../observable_value.dart';
import '../pairing_crypto.dart';
import '../transport/phone_api_client.dart';
import '../transport/pinned_http_client.dart';
import 'announce_check.dart';
import 'lan_interfaces.dart';
import 'pairing_link.dart';

/// How long the pairing listener stays open: the QR's lifetime (§6.1).
const Duration pairingListenerLifetime = Duration(seconds: 120);

/// How long a request to the listener may last (§6.4).
const Duration announceRequestTimeout = Duration(seconds: 10);

/// How many requests the listener serves at once (§6.4).
const int maxAnnounceConnections = 8;

// How long to wait for the phone to forget the old token (§7).
const Duration _forgetTimeout = Duration(seconds: 5);

// 128 bits: the link's secret `S` (§6.2).
const int _secretBytes = 16;

/// How long the `claim` keeps retrying an unreachable phone, from the first
/// attempt. The phone keeps pairing open up to 30 s after the announce
/// (§6.3): 20 s leave the last attempt time to arrive before it closes.
const Duration claimRetryBudget = Duration(seconds: 20);

/// How long to wait before repeating a `claim` that failed on the network,
/// after [failures] failed attempts and [elapsed] since the first; `null` when
/// it is time to stop.
///
/// Why retry: on macOS the first connection to a LAN address brings up the
/// Local Network prompt, and until the person answers every outgoing
/// connection fails at once (2026-11-16). The phone has already announced and
/// is waiting: whoever allows it within a few seconds pairs without a new
/// code. Only a `claim` that never reached the phone is repeated
/// (`LanUnreachableException.beforeRequest`): it consumed nothing, and the
/// same proof is still valid (§6.5). One that may have arrived — a timeout, a
/// connection closed after the request — is not repeated: if the phone
/// accepted it and the response was lost, a second `claim` would meet
/// `pairing_closed`, and the screen would blame another device; better
/// «unreachable», and the orphan entry on the phone is revoked from its list
/// (§6.5).
Duration? claimRetryDelay({required int failures, required Duration elapsed}) {
  final delay = Duration(seconds: min(failures, 3));
  return elapsed + delay > claimRetryBudget ? null : delay;
}

/// Where the client stores its paired phones. The app's repository implements
/// it, over the keychain.
abstract interface class PairedPhoneStore {
  /// The pairing with this pin, if any.
  Future<PairedPhone?> byPin(String pin);

  /// Saves [phone], replacing the one with the same pin.
  Future<void> save(PairedPhone phone);
}

/// The client's pairing listener (protocol, §6.1–6.5).
///
/// With the phone's server, the only exception to listening on the loopback
/// alone: plain HTTP on private LAN addresses, one path, an announce checked
/// with the secret's HMAC, open for at most 120 s and only while the QR screen
/// is shown. The secret never crosses the network: it is in the QR.
class PairingListenerService {
  PairingListenerService({
    required this._scheme,
    required this._deviceName,
    required this._clients,
    required this._store,
    Future<List<LanInterface>> Function()? interfaces,
    Timer Function(Duration duration, void Function() callback)? timer,
    DateTime Function()? now,
    Random? random,
    this._testPhoneHost,
  }) : _interfaces = interfaces ?? systemLanInterfaces,
       _createTimer = timer ?? Timer.new,
       _now = now ?? DateTime.now,
       _random = random ?? Random.secure();

  final String _scheme;
  final String _deviceName;
  final PinnedHttpClientFactory _clients;
  final PairedPhoneStore _store;
  final Future<List<LanInterface>> Function() _interfaces;
  final Timer Function(Duration, void Function()) _createTimer;
  final DateTime Function() _now;
  final Random _random;

  // For tests only, like `AmuleEngine.start`'s `testGateway`: the address the
  // pinned client actually connects to, instead of the announced one.
  // `dart:io`'s TLS does not go through `IOOverrides`, and without this a
  // `claim` to a fake private address cannot be tested on a machine that does
  // not have it. It changes neither what is accepted (the announce stays RFC
  // 1918 only) nor what is saved (`lastHost` is the announced address).
  final String Function(String announcedHost)? _testPhoneHost;

  final MutableObservableValue<PairingListenerState> _state =
      MutableObservableValue(const PairingIdle());
  final List<HttpServer> _servers = [];
  Timer? _expiry;
  Timer? _retryTimer;
  Completer<void>? _retryWait;
  List<int>? _secret;
  int _inFlight = 0;

  // Grows at every open and close: an event from an old opening (a slow
  // request, a `claim` that finished late) does not touch the new one.
  int _generation = 0;

  ObservableValue<PairingListenerState> get state => _state;

  /// Opens the listener and prepares the QR's link. Does nothing if a pairing
  /// is already in progress.
  Future<void> open() async {
    if (_state.value is PairingWaiting || _state.value is PairingClaiming) {
      return;
    }
    final name = sanitizeDeviceName(_deviceName);
    if (name.isEmpty) {
      throw ArgumentError.value(_deviceName, 'deviceName', 'empty');
    }
    final generation = ++_generation;
    await _stopServers();
    final hosts = pairingHosts(await _interfaces());
    final bound = await _bind(hosts);
    if (generation != _generation) {
      await _closeAll(bound.servers);
      return;
    }
    if (bound.servers.isEmpty) {
      _state.value = const PairingFailed(PairingFailure.noAddress);
      return;
    }
    _servers.addAll(bound.servers);
    final secret = [
      for (var i = 0; i < _secretBytes; i++) _random.nextInt(256),
    ];
    _secret = secret;
    for (final server in bound.servers) {
      server.idleTimeout = announceRequestTimeout;
      server.listen((request) => unawaited(_handle(request, generation)));
    }
    _expiry = _createTimer(pairingListenerLifetime, () {
      if (generation != _generation || _state.value is! PairingWaiting) return;
      _secret = null;
      unawaited(_stopServers());
      _state.value = const PairingExpired();
    });
    _state.value = PairingWaiting(
      buildPairingLink(
        scheme: _scheme,
        hosts: bound.hosts,
        port: bound.servers.first.port,
        secret: hexOf(secret),
        name: name,
      ),
    );
  }

  /// Closes the listener and drops a pairing in progress: the QR screen is
  /// gone.
  Future<void> close() async {
    _generation++;
    _secret = null;
    _retryTimer?.cancel();
    if (_retryWait case final wait? when !wait.isCompleted) wait.complete();
    await _stopServers();
    _state.value = const PairingIdle();
  }

  // Binds the first address on a port the system picks and the others on the
  // same port (§6.4). An address that cannot be bound leaves the link.
  Future<({List<HttpServer> servers, List<String> hosts})> _bind(
    List<String> hosts,
  ) async {
    final servers = <HttpServer>[];
    final boundHosts = <String>[];
    for (final host in hosts) {
      final port = servers.isEmpty ? 0 : servers.first.port;
      try {
        servers.add(await HttpServer.bind(InternetAddress(host), port));
        boundHosts.add(host);
      } on SocketException {
        continue;
      }
    }
    return (servers: servers, hosts: boundHosts);
  }

  Future<void> _handle(HttpRequest request, int generation) async {
    if (_inFlight >= maxAnnounceConnections) {
      await _drop(request);
      return;
    }
    _inFlight++;
    try {
      final List<int> body;
      try {
        body = await _readAtMost(
          request,
          maxAnnounceBodyBytes + 1,
        ).timeout(announceRequestTimeout);
      } on TimeoutException {
        await _drop(request);
        return;
      }
      final secret = _secret;
      if (secret == null || generation != _generation) {
        await _drop(request);
        return;
      }
      final verdict = decideAnnounce(
        method: request.method,
        path: request.uri.path,
        body: body,
        secret: secret,
      );
      switch (verdict) {
        case AnnounceRejected(:final status, :final code):
          await _sendError(request.response, status, code);
        case AnnounceAccepted(:final announce):
          request.response.statusCode = HttpStatus.noContent;
          await request.response.close();
          // The first good announce wins; one arriving at the same time finds
          // the state already changed.
          if (generation != _generation || _state.value is! PairingWaiting) {
            return;
          }
          _expiry?.cancel();
          _expiry = null;
          _state.value = PairingClaiming(announce.name);
          await _stopServers();
          await _claim(announce, secret, generation);
      }
    } on IOException {
      // Whoever sent the request is gone: nothing to answer.
    } finally {
      _inFlight--;
    }
  }

  Future<void> _claim(
    PairingAnnounce announce,
    List<int> secret,
    int generation,
  ) async {
    final http = _clients.create(announce.fingerprint);
    final phoneHost = _testPhoneHost?.call(announce.host) ?? announce.host;
    try {
      final claim = await _claimWithRetries(
        () => claimPairing(
          http: http,
          host: phoneHost,
          port: announce.port,
          proof: claimProof(secret: secret, fingerprint: announce.fingerprint),
        ),
        generation,
      );
      _secret = null;
      if (generation != _generation) return;
      final phone = PairedPhone(
        pin: announce.fingerprint,
        token: claim.token,
        name: announce.name,
        lastHost: announce.host,
        lastPort: announce.port,
        pairedAtMs: _now().millisecondsSinceEpoch,
      );
      final PairedPhone? previous;
      // The store is the app's (the keychain), and can fail in ways this
      // package does not know: an unreadable entry is a `FormatException`, a
      // denied keychain a platform error. Whatever it is, pairing ends here,
      // rather than staying at «pairing» with an async error nobody
      // catches.
      try {
        previous = await _store.byPin(announce.fingerprint);
        await _store.save(phone);
      } on Object {
        if (generation == _generation) {
          _state.value = const PairingFailed(PairingFailure.notSaved);
        }
        return;
      }
      // The same phone, paired again: the old token is no longer needed, and
      // the phone can forget it. Best effort: if it does not answer, the
      // person removes it from its list.
      if (previous != null && previous.token != claim.token) {
        try {
          await PhoneApiClient(
            http: http,
            host: phoneHost,
            port: announce.port,
            token: previous.token,
          ).forget(timeout: _forgetTimeout);
        } on LanException {
          // Best effort, as said.
        }
      }
      if (generation == _generation) _state.value = PairingSucceeded(phone);
    } on LanException catch (error) {
      _secret = null;
      if (generation != _generation) return;
      _state.value = PairingFailed(switch (error) {
        LanPairingRejectedException() => PairingFailure.claimRejected,
        LanWrongCertificateException() => PairingFailure.wrongCertificate,
        LanUnreachableException() => PairingFailure.unreachable,
        _ => PairingFailure.badResponse,
      });
    } finally {
      http.close();
    }
  }

  // Repeats [claim] until it reaches the phone, on [claimRetryDelay]'s
  // schedule; any other error (a different certificate, a refusal, a lost
  // response) goes out at once. The state stays `PairingClaiming` for the
  // whole wait.
  Future<PairingClaim> _claimWithRetries(
    Future<PairingClaim> Function() claim,
    int generation,
  ) async {
    final start = _now();
    for (var failures = 1; ; failures++) {
      try {
        return await claim();
      } on LanUnreachableException catch (error) {
        if (!error.beforeRequest) rethrow;
        final delay = claimRetryDelay(
          failures: failures,
          elapsed: _now().difference(start),
        );
        if (delay == null || !await _waitRetry(delay, generation)) rethrow;
      }
    }
  }

  // Waits [delay]; `false` if the listener was closed meanwhile, which ends
  // the wait at once.
  Future<bool> _waitRetry(Duration delay, int generation) async {
    if (generation != _generation) return false;
    final wait = Completer<void>();
    _retryWait = wait;
    _retryTimer = _createTimer(delay, () {
      if (!wait.isCompleted) wait.complete();
    });
    await wait.future;
    if (identical(_retryWait, wait)) {
      _retryWait = null;
      _retryTimer = null;
    }
    return generation == _generation;
  }

  Future<void> _stopServers() async {
    _expiry?.cancel();
    _expiry = null;
    final servers = [..._servers];
    _servers.clear();
    await _closeAll(servers);
  }

  static Future<void> _closeAll(List<HttpServer> servers) async {
    for (final server in servers) {
      await server.close(force: true);
    }
  }
}

// Reads the body, stopping at [limit] bytes: a huge body is not held in
// memory whole just to say it is too long.
Future<List<int>> _readAtMost(Stream<List<int>> body, int limit) async {
  final bytes = <int>[];
  await for (final chunk in body) {
    bytes.addAll(chunk);
    if (bytes.length >= limit) break;
  }
  return bytes;
}

Future<void> _sendError(HttpResponse response, int status, String code) async {
  response.statusCode = status;
  if (status == HttpStatus.methodNotAllowed) {
    response.headers.set(HttpHeaders.allowHeader, 'POST');
  }
  response.headers.contentType = ContentType.json;
  response.write(
    jsonEncode({
      'error': {'code': code, 'message': _messages[code] ?? code},
    }),
  );
  await response.close();
}

// The envelope's messages: English, for the log, never with a path (§10).
const Map<String, String> _messages = {
  'bad_request': 'Malformed request.',
  'not_found': 'No such route.',
  'method_not_allowed': 'Method not allowed on this route.',
  'pairing_proof_invalid': 'Pairing proof does not match.',
};

// Closes the connection without a response: too many at once, or one too slow.
Future<void> _drop(HttpRequest request) async {
  try {
    final socket = await request.response.detachSocket(writeHeaders: false);
    socket.destroy();
  } on Object {
    // Already closed.
  }
}
