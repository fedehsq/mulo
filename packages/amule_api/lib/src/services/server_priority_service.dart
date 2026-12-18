import 'dart:async';

import 'package:logger/logger.dart';

import '../exceptions/amule_exception.dart';
import '../models/ed2k_server.dart';
import '../models/engine_status.dart';
import '../repositories/amule_repository.dart';
import 'silent_logger.dart';

/// How many eD2k servers get high priority.
///
/// Enough for amuled's autoconnect to have somewhere to fall back to when the
/// first one is full or down, few enough for «high» to still mean something.
const int highPriorityServerCount = 5;

/// Above this ping a server is not promoted, however crowded it is.
///
/// A healthy eD2k server answers in a few tens of milliseconds, and a mobile
/// network adds a few hundred at most: past one second it is an overloaded
/// server, or one on the other side of the world, and connecting to it slows
/// every search down. A full second leaves room for a slow 4G link without
/// excluding any healthy server.
const int maxPromotedPingMs = 1000;

/// How often, at most, the priorities are recomputed.
///
/// amuled learns the counts by querying the servers one at a time, over many
/// minutes: more often would mostly rewrite the same thing.
const Duration serverPriorityInterval = Duration(minutes: 30);

/// How soon to try again when no server can be promoted yet, and after a
/// failed round: even an error that repeats (a PATCH always refused, `/servers`
/// always failing) is not re-read at every status.
///
/// Right after a start the first counts arrive within minutes, and waiting
/// [serverPriorityInterval] would leave autoconnect without a ranking; but
/// statuses also arrive every few seconds (stream events, the fast poll while
/// the stream is down), and re-reading `/servers` at each one would be too
/// much, forever, with an empty list. One minute sits in between.
const Duration serverPriorityRetryInterval = Duration(minutes: 1);

/// A server whose priority has to change.
typedef ServerPriorityChange = ({int ecid, ServerPriority priority});

/// Decides which priorities to change: [highPriorityServerCount] servers at
/// high, every other one at normal, and only those not already there.
///
/// The most crowded go high (on equal users, those with more files), among
/// those something is known about: with users or files still unknown, or a
/// ping unknown or above [maxPromotedPingMs], a server is not promoted.
///
/// If none can be promoted nothing changes, not even the high ones to lower:
/// right after a start the counts and pings are unknown for every server, and
/// lowering the `server.met`'s high ones to normal would take away the only
/// order amuled has, just when autoconnect is choosing the server.
List<ServerPriorityChange> serverPriorityChanges(List<Ed2kServer> servers) {
  final candidates = servers.where(_isPromotable).toList()..sort(_byCrowd);
  if (candidates.isEmpty) return const [];
  final promoted = {
    for (final server in candidates.take(highPriorityServerCount)) server.ecid,
  };
  return [
    for (final server in servers)
      if (_desired(server, promoted) != server.priority)
        (ecid: server.ecid, priority: _desired(server, promoted)),
  ];
}

ServerPriority _desired(Ed2kServer server, Set<int> promoted) =>
    promoted.contains(server.ecid)
    ? ServerPriority.high
    : ServerPriority.normal;

// A ping of `0` means «not measured yet», not an instant server.
bool _isPromotable(Ed2kServer server) =>
    server.userCount != null &&
    server.fileCount != null &&
    server.pingMs > 0 &&
    server.pingMs <= maxPromotedPingMs;

// The last criterion, the ecid, says nothing about the server: it is there so
// that on equal counts the order stays the same from one round to the next,
// instead of swapping two high servers at every recomputation.
int _byCrowd(Ed2kServer a, Ed2kServer b) {
  final byUsers = b.userCount!.compareTo(a.userCount!);
  if (byUsers != 0) return byUsers;
  final byFiles = b.fileCount!.compareTo(a.fileCount!);
  if (byFiles != 0) return byFiles;
  return a.ecid.compareTo(b.ecid);
}

/// Steers amuled's autoconnect by writing the servers' priorities.
///
/// It never connects to anything: with `Autoconnect=1` and the priority system
/// on (the upstream default, left untouched) amuled tries the servers in order
/// of priority, and this service only decides that order.
///
/// It is called at every successful status read by `EngineSyncService` (wired
/// by whoever composes the package, for instance in its composition root), and
/// recomputes at most every 30 minutes. An error is logged and retried after
/// a minute: the person using the app has no use for it.
class ServerPriorityService {
  ServerPriorityService({
    required this._repository,
    DateTime Function()? now,
    Logger? logger,
  }) : _now = now ?? DateTime.now,
       _logger = logger ?? silentLogger();

  final P2pEngineRepository _repository;
  final DateTime Function() _now;
  final Logger _logger;

  // When another round may run: it depends on how the last one went. A failed
  // one retries after [serverPriorityRetryInterval], not at the next read: a
  // server always refusing the PATCH, or `/servers` always failing, would
  // re-read everything at every status (every 3 s with the stream down).
  DateTime? _nextRunAt;
  bool _applying = false;

  /// The status just read. With the daemon not attached, `/servers` answers
  /// `503`: it is not even tried.
  void onEngineStatus(EngineStatus status) {
    if (!status.ecConnected || _applying) return;
    final next = _nextRunAt;
    if (next != null && _now().isBefore(next)) return;
    unawaited(_apply());
  }

  Future<void> _apply() async {
    _applying = true;
    try {
      final servers = await _repository.listServers();
      for (final change in serverPriorityChanges(servers)) {
        await _repository.setServerPriority(change.ecid, change.priority);
      }
      // A round with no promotable server decided nothing: it does not count
      // for the half hour, and is retried soon. A round that finds the ranking
      // already in place did decide, and counts.
      _nextRunAt = _now().add(
        servers.any(_isPromotable)
            ? serverPriorityInterval
            : serverPriorityRetryInterval,
      );
    } on AmuleException catch (error) {
      _logger.w('Server priorities not updated', error: error);
      _nextRunAt = _now().add(serverPriorityRetryInterval);
    } catch (error, stackTrace) {
      // An error that is not an AmuleException is our own bug, but the round
      // runs `unawaited`: let out, it would become an unhandled error of the
      // zone, and every status read would add another one.
      _logger.e(
        'Server priorities not updated',
        error: error,
        stackTrace: stackTrace,
      );
      _nextRunAt = _now().add(serverPriorityRetryInterval);
    } finally {
      _applying = false;
    }
  }
}
