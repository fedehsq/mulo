import 'dart:async';
import 'dart:isolate';

import 'lan_file_index.dart';
import 'lan_relay_server.dart';
import 'lan_server_decisions.dart';
import 'lan_server_protocol.dart';

/// What the isolated server tells, and asks, the service that holds the
/// state.
class LanRelayEvents {
  const LanRelayEvents({
    required this.claim,
    required this.revoke,
    required this.streamsChanged,
    required this.filesListed,
    required this.indexChanged,
  });

  /// Decides the claim and issues the token, in one step; answers with the
  /// clients afterwards, which the server knows before it answers.
  final (LanClaimReply, List<LanClientRecord>) Function(String? body) claim;
  final void Function(String clientId) revoke;
  final void Function(List<LanStreamFact> streams) streamsChanged;
  final void Function(String clientId) filesListed;

  /// The files' index read again: what the playbacks are named from.
  final void Function(Map<String, LanServedFile> byId) indexChanged;
}

/// The iPhone's loopback server ([LanRelayServer]) in an isolate of its own.
///
/// On iOS the UI isolate is the main thread's: a busy screen there (a
/// spinner, a scroll) would slow every file the phone serves, the
/// starvation `LanStreamProxy` met on the TV (`8cce3d6`). The service keeps
/// the state; the isolate holds a mirror of what the server reads at every
/// request — the clients, the stopped playbacks — and asks for the rest by
/// message. The relay secret crosses once, in the spawn message; a token
/// only in a claim's answer, and nothing here prints either.
///
/// The messages: from the isolate `(SendPort control, int port)` once it
/// listens, `('failed', reason)` if it could not, the events of
/// [LanRelayEvents] as `(tag, …)` records, and `null` (`onExit`) when it is
/// gone; to it, the clients and the stopped playbacks as they change, a
/// client to cut off, a claim's answer, and `'stop'`.
class LanRelayIsolate {
  LanRelayIsolate._(
    this.port,
    this._control,
    this._events,
    this._exited,
    this._isolate,
  );

  final int port;
  final Isolate _isolate;
  final SendPort _control;
  final ReceivePort _events;
  final Completer<void> _exited;
  bool _closed = false;

  static Future<LanRelayIsolate> spawn({
    required String secret,
    required String incomingDir,
    required List<LanClientRecord> clients,
    required Set<String> blocked,
    required LanRelayEvents events,
  }) async {
    final receive = ReceivePort();
    final ready = Completer<(SendPort, int)>();
    final exited = Completer<void>();
    SendPort? control;
    receive.listen((message) {
      switch (message) {
        case (final SendPort port, final int listening):
          control = port;
          ready.complete((port, listening));
        case (_failedTag, final String reason):
          if (!ready.isCompleted) {
            ready.completeError(StateError('the relay failed: $reason'));
          }
        case (_claimTag, final int request, final String? body):
          // A claim that throws still gets its answer: otherwise its
          // connection would wait forever.
          (LanClaimReply, List<LanClientRecord>?) answer;
          try {
            answer = events.claim(body);
          } on Object {
            // The clients as they are: null leaves the mirror alone.
            answer = (const LanClaimFailed('internal_error'), null);
          }
          control?.send((_claimTag, request, answer.$1, answer.$2));
        case (_revokeTag, final String clientId):
          events.revoke(clientId);
        case (_streamsTag, final List<LanStreamFact> streams):
          events.streamsChanged(streams);
        case (_filesListedTag, final String clientId):
          events.filesListed(clientId);
        case (_indexTag, final Map<String, LanServedFile> byId):
          events.indexChanged(byId);
        case null:
          if (!ready.isCompleted) {
            ready.completeError(StateError('the relay exited'));
          }
          if (!exited.isCompleted) exited.complete();
          receive.close();
      }
    });
    final Isolate isolate;
    try {
      isolate = await Isolate.spawn<_RelayConfig>(
        _serve,
        _RelayConfig(
          events: receive.sendPort,
          secret: secret,
          incomingDir: incomingDir,
          clients: clients,
          blocked: blocked.toList(),
        ),
        onExit: receive.sendPort,
        errorsAreFatal: false,
        debugName: 'LanRelayServer',
      );
    } on Object {
      receive.close();
      rethrow;
    }
    final (sendPort, listening) = await ready.future;
    return LanRelayIsolate._(listening, sendPort, receive, exited, isolate);
  }

  void updateClients(List<LanClientRecord> clients) =>
      _send((_clientsTag, clients));

  void updateBlocked(Set<String> blocked) =>
      _send((_blockedTag, blocked.toList()));

  /// A revoked or stopped client: its connections close at once.
  void closeClient(String clientId) => _send((_closeClientTag, clientId));

  /// Closes the port and every connection, and ends the isolate; one that
  /// does not end within [_exitTimeout] is killed.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _control.send(_stopMessage);
    await _exited.future.timeout(
      _exitTimeout,
      onTimeout: () {
        _isolate.kill(priority: Isolate.immediate);
        _events.close();
      },
    );
  }

  void _send(Object message) {
    if (!_closed) _control.send(message);
  }
}

const String _failedTag = 'failed';
const String _claimTag = 'claim';
const String _revokeTag = 'revoke';
const String _streamsTag = 'streams';
const String _filesListedTag = 'filesListed';
const String _indexTag = 'index';
const String _clientsTag = 'clients';
const String _blockedTag = 'blocked';
const String _closeClientTag = 'closeClient';
const String _stopMessage = 'stop';
const Duration _exitTimeout = Duration(seconds: 5);
const Duration _claimTimeout = Duration(seconds: 10);

class _RelayConfig {
  const _RelayConfig({
    required this.events,
    required this.secret,
    required this.incomingDir,
    required this.clients,
    required this.blocked,
  });

  final SendPort events;
  final String secret;
  final String incomingDir;
  final List<LanClientRecord> clients;
  final List<String> blocked;
}

// An error that escapes a connection is dropped on purpose, as in the
// stream proxy: this package has no logger, and its text could carry a
// request's token.
void _serve(_RelayConfig config) =>
    runZonedGuarded(() => _serveGuarded(config), (_, _) {});

Future<void> _serveGuarded(_RelayConfig config) async {
  final control = ReceivePort();
  final backend = _MirrorBackend(config);
  final LanRelayServer server;
  try {
    server = await LanRelayServer.bind(backend, secret: config.secret);
  } on Object catch (error) {
    control.close();
    config.events.send((_failedTag, '${error.runtimeType}'));
    return;
  }
  config.events.send((control.sendPort, server.port));
  await for (final message in control) {
    switch (message) {
      case (_clientsTag, final List<LanClientRecord> clients):
        backend.clientsMirror = clients;
      case (_blockedTag, final List<String> blocked):
        backend.blockedMirror = blocked.toSet();
      case (_closeClientTag, final String clientId):
        server.closeClient(clientId);
      case (
        _claimTag,
        final int request,
        final LanClaimReply reply,
        final List<LanClientRecord>? clients,
      ):
        backend.answerClaim(request, reply, clients);
      case _stopMessage:
        await server.close();
        control.close();
    }
  }
  Isolate.exit();
}

// What the server reads at every request, mirrored from the service; what
// only the service can decide, asked by message.
class _MirrorBackend implements LanServerBackend {
  _MirrorBackend(this._config)
    : clientsMirror = _config.clients,
      blockedMirror = _config.blocked.toSet(),
      _index = LanFileIndex(_config.incomingDir);

  final _RelayConfig _config;
  final LanFileIndex _index;
  List<LanClientRecord> clientsMirror;
  Set<String> blockedMirror;
  final Map<int, Completer<LanClaimReply>> _claims = {};
  int _nextClaim = 0;

  void answerClaim(
    int request,
    LanClaimReply reply,
    List<LanClientRecord>? clients,
  ) {
    // The new client first: its next request must find its token.
    if (clients != null) clientsMirror = clients;
    _claims.remove(request)?.complete(reply);
  }

  @override
  List<LanClientRecord> clients() => clientsMirror;

  @override
  Future<LanClaimReply> claim(String? body) {
    final request = _nextClaim++;
    final reply = Completer<LanClaimReply>();
    _claims[request] = reply;
    _config.events.send((_claimTag, request, body));
    // A service that does not answer (busy, or gone) does not hold the
    // connection: the claim fails as an internal error.
    return reply.future.timeout(
      _claimTimeout,
      onTimeout: () {
        _claims.remove(request);
        return const LanClaimFailed('internal_error');
      },
    );
  }

  @override
  void revoke(String clientId) {
    // Not served from now on, before the service has written it down.
    clientsMirror = [
      for (final client in clientsMirror)
        if (client.id != clientId) client,
    ];
    _config.events.send((_revokeTag, clientId));
  }

  @override
  List<LanServedFile> listFiles() {
    final files = _index.rebuild();
    _config.events.send((_indexTag, _index.byId));
    return files;
  }

  @override
  LanServedFile? fileOf(String id) {
    final before = _index.byId;
    final file = _index.fileOf(id);
    if (!identical(before, _index.byId)) {
      _config.events.send((_indexTag, _index.byId));
    }
    return file;
  }

  @override
  void onStreamsChanged(LanRelayServer source, List<LanStreamFact> streams) =>
      _config.events.send((_streamsTag, streams));

  @override
  bool contentAllowed(String clientId) => !blockedMirror.contains(clientId);

  @override
  void onFilesListed(String clientId) {
    blockedMirror = lanBlockedAfter(
      blockedMirror,
      clientId,
      LanBlockEvent.filesListed,
    );
    _config.events.send((_filesListedTag, clientId));
  }
}
