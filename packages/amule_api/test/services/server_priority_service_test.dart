import 'package:fake_async/fake_async.dart';
import 'package:amule_api/testing.dart';
import 'package:test/test.dart';
import 'package:amule_api/src/exceptions/amule_exception.dart';
import 'package:amule_api/src/models/ed2k_server.dart';
import 'package:amule_api/src/services/server_priority_service.dart';

import '../support/log_capture.dart';

/// The servers that end up high, from the changes and the starting list.
Set<int> _highAfter(List<Ed2kServer> servers) {
  final changes = {
    for (final change in serverPriorityChanges(servers))
      change.ecid: change.priority,
  };
  return {
    for (final server in servers)
      if ((changes[server.ecid] ?? server.priority) == ServerPriority.high)
        server.ecid,
  };
}

void main() {
  group('choosing the priorities', () {
    test('the five most crowded high, the others normal', () {
      final servers = [
        for (var ecid = 1; ecid <= 8; ecid++)
          anEd2kServer(ecid: ecid, userCount: ecid * 1000),
      ];

      expect(_highAfter(servers), {4, 5, 6, 7, 8});
    });

    test('on equal users the files decide, then the ecid', () {
      final servers = [
        for (var ecid = 1; ecid <= 6; ecid++)
          anEd2kServer(ecid: ecid, userCount: 500, fileCount: 100),
        anEd2kServer(ecid: 7, userCount: 500, fileCount: 50),
        anEd2kServer(ecid: 8, userCount: 500, fileCount: 900),
      ];

      // 8 for its files; then the first four ecids among the tied ones.
      expect(_highAfter(servers), {8, 1, 2, 3, 4});
    });

    test('unknown counts, unknown or too high ping: not promoted', () {
      final servers = [
        anEd2kServer(ecid: 1, userCount: null),
        anEd2kServer(ecid: 2, fileCount: null),
        anEd2kServer(ecid: 3, pingMs: 0),
        anEd2kServer(ecid: 4, pingMs: maxPromotedPingMs + 1),
        anEd2kServer(ecid: 5, userCount: 10, pingMs: maxPromotedPingMs),
      ];

      expect(_highAfter(servers), {5});
    });

    test(
      'at the first start nothing is known: the priorities stay as they are',
      () {
        // The server.met's high ones are not lowered: they are the only order
        // autoconnect has until the counts arrive.
        final servers = [
          for (var ecid = 1; ecid <= 3; ecid++)
            anEd2kServer(
              ecid: ecid,
              userCount: null,
              fileCount: null,
              pingMs: 0,
              priority: ServerPriority.high,
            ),
          anEd2kServer(ecid: 4, pingMs: 0, priority: ServerPriority.low),
        ];

        expect(serverPriorityChanges(servers), isEmpty);
      },
    );

    test('with a single promotable server the other high ones are lowered', () {
      final servers = [
        anEd2kServer(ecid: 1, userCount: null, priority: ServerPriority.high),
        anEd2kServer(ecid: 2),
      ];

      expect(serverPriorityChanges(servers), [
        (ecid: 1, priority: ServerPriority.normal),
        (ecid: 2, priority: ServerPriority.high),
      ]);
    });

    test('only what changes: a server already right is not rewritten', () {
      final servers = [
        anEd2kServer(ecid: 1, priority: ServerPriority.high),
        anEd2kServer(ecid: 2, userCount: null),
        anEd2kServer(ecid: 3, userCount: null, priority: ServerPriority.low),
      ];

      expect(serverPriorityChanges(servers), [
        (ecid: 3, priority: ServerPriority.normal),
      ]);
    });
  });

  group('the service', () {
    late FakeEngineRepository repository;
    late DateTime clock;

    setUp(() {
      repository = FakeEngineRepository()
        ..serversAnswer = [
          anEd2kServer(ecid: 1),
          anEd2kServer(ecid: 2, userCount: null, priority: ServerPriority.high),
        ];
      clock = DateTime(2026);
    });

    test('writes only the priorities that change', () {
      fakeAsync((async) {
        ServerPriorityService(
          repository: repository,
          now: () => clock.add(async.elapsed),
        ).onEngineStatus(anEngineStatus());
        async.flushMicrotasks();

        expect(repository.priorityWrites, [
          (1, ServerPriority.high),
          (2, ServerPriority.normal),
        ]);
      });
    });

    test('with the daemon not attached it does not even ask', () {
      fakeAsync((async) {
        ServerPriorityService(
          repository: repository,
        ).onEngineStatus(anEngineStatus(ecConnected: false));
        async.flushMicrotasks();

        expect(repository.serversReads, 0);
      });
    });

    test('at most one round every half hour', () {
      fakeAsync((async) {
        final service = ServerPriorityService(
          repository: repository,
          now: () => clock.add(async.elapsed),
        );
        service.onEngineStatus(anEngineStatus());
        async.flushMicrotasks();
        expect(repository.serversReads, 1);

        async.elapse(serverPriorityInterval - const Duration(seconds: 1));
        service.onEngineStatus(anEngineStatus());
        async.flushMicrotasks();
        expect(repository.serversReads, 1);

        async.elapse(const Duration(seconds: 1));
        service.onEngineStatus(anEngineStatus());
        async.flushMicrotasks();
        expect(repository.serversReads, 2);
      });
    });

    test('no promotable server: writes nothing and retries after a minute', () {
      fakeAsync((async) {
        repository.serversAnswer = [
          anEd2kServer(ecid: 1, pingMs: 0, priority: ServerPriority.high),
        ];
        final service = ServerPriorityService(
          repository: repository,
          now: () => clock.add(async.elapsed),
        );
        service.onEngineStatus(anEngineStatus());
        async.flushMicrotasks();
        expect(repository.priorityWrites, isEmpty);

        // Frequent statuses before the minute do not re-read `/servers`.
        async.elapse(serverPriorityRetryInterval - const Duration(seconds: 1));
        service.onEngineStatus(anEngineStatus());
        async.flushMicrotasks();
        expect(repository.serversReads, 1);

        // The first ping arrives: the next round does not wait the half hour.
        repository.serversAnswer = [
          anEd2kServer(ecid: 1, priority: ServerPriority.high),
          anEd2kServer(ecid: 2, priority: ServerPriority.high),
        ];
        async.elapse(const Duration(seconds: 1));
        service.onEngineStatus(anEngineStatus());
        async.flushMicrotasks();
        expect(repository.serversReads, 2);
      });
    });

    test('a ranking already in place counts for the half hour', () {
      fakeAsync((async) {
        repository.serversAnswer = [
          anEd2kServer(ecid: 1, priority: ServerPriority.high),
        ];
        final service = ServerPriorityService(
          repository: repository,
          now: () => clock.add(async.elapsed),
        );
        service.onEngineStatus(anEngineStatus());
        async.flushMicrotasks();
        expect(repository.priorityWrites, isEmpty);

        async.elapse(const Duration(seconds: 30));
        service.onEngineStatus(anEngineStatus());
        async.flushMicrotasks();
        expect(repository.serversReads, 1);
      });
    });

    test('never two rounds at once', () {
      fakeAsync((async) {
        final service = ServerPriorityService(repository: repository);
        // Two statuses in a row before the read returns: the stream sends them.
        service
          ..onEngineStatus(anEngineStatus())
          ..onEngineStatus(anEngineStatus());
        async.flushMicrotasks();

        expect(repository.serversReads, 1);
      });
    });

    test('an error is logged and retried after a minute', () {
      fakeAsync((async) {
        final log = LogCapture();
        repository.priorityFailure = const NetworkException('down');
        final service = ServerPriorityService(
          repository: repository,
          now: () => clock.add(async.elapsed),
          logger: log.logger,
        );
        service.onEngineStatus(anEngineStatus());
        async.flushMicrotasks();

        expect(log.text, contains('Server priorities not updated'));
        expect(repository.priorityWrites, isEmpty);

        // Frequent statuses before the minute do not retry: a server always
        // refusing the PATCH would re-read `/servers` every 3 s with the stream
        // down.
        repository.priorityFailure = null;
        async.elapse(serverPriorityRetryInterval - const Duration(seconds: 1));
        service.onEngineStatus(anEngineStatus());
        async.flushMicrotasks();
        expect(repository.serversReads, 1);

        async.elapse(const Duration(seconds: 1));
        service.onEngineStatus(anEngineStatus());
        async.flushMicrotasks();
        expect(repository.serversReads, 2);
        expect(repository.priorityWrites, isNotEmpty);
      });
    });

    test('`/servers` failing waits the minute too', () {
      fakeAsync((async) {
        repository.serversAnswer = const NetworkException('down');
        final service = ServerPriorityService(
          repository: repository,
          now: () => clock.add(async.elapsed),
        );
        for (var i = 0; i < 10; i++) {
          service.onEngineStatus(anEngineStatus());
          async
            ..flushMicrotasks()
            ..elapse(const Duration(seconds: 3));
        }

        expect(repository.serversReads, 1);
      });
    });

    test(
      'an error that is not an AmuleException does not escape the service',
      () {
        // The round runs `unawaited`: an error let out would be an unhandled
        // error of the zone, which fakeAsync rethrows here.
        fakeAsync((async) {
          final log = LogCapture();
          repository.serversAnswer = StateError('bug');
          final service = ServerPriorityService(
            repository: repository,
            now: () => clock.add(async.elapsed),
            logger: log.logger,
          );
          service.onEngineStatus(anEngineStatus());
          async.flushMicrotasks();

          expect(log.text, contains('Server priorities not updated'));

          async.elapse(const Duration(seconds: 30));
          service.onEngineStatus(anEngineStatus());
          async.flushMicrotasks();
          expect(repository.serversReads, 1);
        });
      },
    );
  });
}
