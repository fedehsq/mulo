import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:fake_async/fake_async.dart';

import 'package:amule_api/src/api/amule_api_client.dart';
import 'package:amule_api/src/exceptions/amule_exception.dart';
import 'package:amule_api/src/mappers/engine_event_mapper.dart';
import 'package:amule_api/src/models/download_detail.dart';
import 'package:amule_api/src/models/download_item.dart';
import 'package:amule_api/src/models/ed2k_server.dart';
import 'package:amule_api/src/models/engine_event.dart';
import 'package:amule_api/src/models/engine_status.dart';
import 'package:amule_api/src/models/search_state.dart';
import 'package:amule_api/src/models/shared_file_target.dart';
import 'package:amule_api/src/repositories/amule_repository.dart';
import 'package:amule_api/src/services/amule_auth_interceptor.dart';
import 'package:amule_api/testing.dart';
import 'package:test/test.dart';

// A host app's composition root builds the repository: here the same way, over
// the test's Dio.
AmuleRepository _repositoryOver(Dio dio) =>
    AmuleRepository(apiClient: AmuleApiClient(dio), dio: dio);

/// Never answers, not even with the headers.
class _SilentAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => Completer<ResponseBody>().future;

  @override
  void close({bool force = false}) {}
}

/// Answers with the headers and then goes quiet: the body never sends anything.
class _MuteBodyAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody(
    StreamController<Uint8List>().stream,
    200,
    headers: {
      Headers.contentTypeHeader: ['text/event-stream'],
    },
  );

  @override
  void close({bool force = false}) {}
}

void main() {
  group('AmuleAuthInterceptor + AmuleRepository', () {
    test('logs in automatically and maps the network status', () async {
      final transport = FakeTransport((options) {
        if (options.path.endsWith('/auth/login')) {
          return const FakeResponse(
            body: {
              'token': 'jwt-test-token',
              'role': 'admin',
              'expires_at': 1800000000,
              'session_id': 'sess-1',
            },
          );
        }
        if (options.path.endsWith('/status')) {
          return FakeResponse(body: statusPayload());
        }
        return const FakeResponse(statusCode: 404, body: {});
      });

      final dio = dioWith(transport, baseUrl: 'http://127.0.0.1:4713');
      dio.interceptors.add(
        AmuleAuthInterceptor(dio: dio, passwordProvider: () async => 'secret'),
      );

      final status = await _repositoryOver(dio).fetchStatus();
      expect(status.quality, ConnectionQuality.optimal);
      expect(status.ed2k.serverName, 'ed2k-rust');
      expect(status.ed2k.serverAddress, '85.17.116.222:6082');
      expect(status.kad.isConnected, isTrue);
      expect(
        transport.requests.map((r) => r.path),
        containsAll(['/api/v1/auth/login', '/api/v1/status']),
      );
      expect(
        transport.requests
            .lastWhere((r) => r.path == '/api/v1/status')
            .headers['Authorization'],
        'Bearer jwt-test-token',
      );
    });

    test('translates a 503 into DaemonUnavailableException', () async {
      final transport = FakeTransport.json(const {
        'error': {'code': 'ec_unavailable', 'message': 'not ready'},
      }, statusCode: 503);

      final repository = AmuleRepository(
        apiClient: AmuleApiClient(dioWith(transport)),
        dio: dioWith(transport),
      );

      await expectLater(
        repository.fetchStatus(),
        throwsA(isA<DaemonUnavailableException>()),
      );
    });

    test(
      'asks for the completed ones too: the daemon leaves them out by default',
      () async {
        final transport = FakeTransport.json(downloadsPayload(const []));
        final repository = AmuleRepository(
          apiClient: AmuleApiClient(dioWith(transport)),
          dio: dioWith(transport),
        );

        await repository.fetchDownloads();

        expect(transport.requests.single.queryParameters['status'], 'all');
      },
    );

    test(
      'asks for the whole list: the default is the first 100 rows',
      () async {
        final transport = FakeTransport((options) {
          return FakeResponse(
            body: options.path.endsWith('/shared')
                ? sharedPayload(const [])
                : downloadsPayload(const []),
          );
        });
        final repository = AmuleRepository(
          apiClient: AmuleApiClient(dioWith(transport)),
          dio: dioWith(transport),
        );

        await repository.fetchDownloads();
        await repository.fetchCompletedShared();

        for (final request in transport.requests) {
          expect(
            request.queryParameters['limit'],
            1000000000,
            reason: request.path,
          );
        }
      },
    );

    test('results are asked for sorted, and in a wide window', () async {
      // On the first 100 rows in native order, the sorting and the filter never
      // saw the most widespread files. The key is in the contract (and in the
      // 3.2.0 binary): an unknown key would be a `400`.
      final transport = FakeTransport.json(searchResultsPayload(const []));
      final repository = AmuleRepository(
        apiClient: AmuleApiClient(dioWith(transport)),
        dio: dioWith(transport),
      );

      await repository.fetchSearchResults(7);

      final query = transport.requests.single.queryParameters;
      expect(query['sort'], 'sources.total');
      expect(query['order'], 'desc');
      expect(query['limit'], greaterThan(100));
    });

    test('the search scope and the networks go out as amuleapi spells '
        'them', () async {
      final transport = FakeTransport.json(const {'search_id': 7});
      final repository = AmuleRepository(
        apiClient: AmuleApiClient(dioWith(transport)),
        dio: dioWith(transport),
      );

      await repository.startSearch(query: 'a');
      await repository.startSearch(query: 'b', scope: SearchScope.all);
      await repository.connectNetworks();
      await repository.connectNetworks(network: NetworkSelection.kad);
      await repository.connectNetworks(network: NetworkSelection.ed2k);

      expect(
        transport.requestBodies.map((body) => (body as Map)['type']).take(2),
        ['global', 'all'],
      );
      expect(
        transport.requestBodies.skip(2).map((body) => (body as Map)['network']),
        ['both', 'kad', 'ed2k'],
      );
    });

    test('closing a search is a DELETE on its id', () async {
      final transport = FakeTransport(
        (_) => const FakeResponse(statusCode: 204),
      );
      final repository = AmuleRepository(
        apiClient: AmuleApiClient(dioWith(transport)),
        dio: dioWith(transport),
      );

      await repository.closeSearch(42);

      expect(transport.requests.single.method, 'DELETE');
      expect(transport.requests.single.path, '/api/v1/search/42');
    });

    test(
      'a rejected link (207 with ok:false) does not pass for a success',
      () async {
        final transport = FakeTransport.json(const {
          'results': [
            {
              'id': 'ed2k://|file|a|1|x|/',
              'ok': false,
              'error': {'code': 'amuled_rejected', 'message': 'malformed'},
            },
          ],
        }, statusCode: 207);
        final repository = AmuleRepository(
          apiClient: AmuleApiClient(dioWith(transport)),
          dio: dioWith(transport),
        );

        await expectLater(
          repository.startDownloadFromLinks(['ed2k://|file|a|1|x|/']),
          throwsA(
            isA<EngineRejectedException>().having(
              (e) => e.code,
              'code',
              'amuled_rejected',
            ),
          ),
        );
      },
    );

    test(
      'a 207 item with another code is our own error, not a refusal',
      () async {
        // As for whole responses: calling it "rejected by the engine" would hide
        // a badly written request.
        final transport = FakeTransport.json(const {
          'results': [
            {
              'id': 'ed2k://|file|a|1|x|/',
              'ok': false,
              'error': {'code': 'invalid_link', 'message': 'malformed'},
            },
          ],
        }, statusCode: 207);
        final repository = _repositoryOver(dioWith(transport));

        await expectLater(
          repository.startDownloadFromLinks(['ed2k://|file|a|1|x|/']),
          throwsA(isA<UnexpectedException>()),
        );
      },
    );

    group('removing a completed download from the list', () {
      const hash = '0123456789abcdef0123456789abcdef';

      test('sends the hash: without it the daemon clears them all', () async {
        final transport = FakeTransport.json(const {
          'results': [
            {'id': hash, 'ok': true},
          ],
        });
        final repository = _repositoryOver(dioWith(transport));

        await repository.clearCompletedDownload(hash);

        expect(transport.requests.map((r) => '${r.method} ${r.path}'), [
          'POST /api/v1/downloads_clear_completed',
        ]);
        expect(transport.requestBodies.single, {'hash': hash});
      });

      test('a 207 with the engine refusal is a refusal', () async {
        final transport = FakeTransport.json(const {
          'results': [
            {
              'id': hash,
              'ok': false,
              'error': {'code': 'amuled_rejected', 'message': 'no'},
            },
          ],
        }, statusCode: 207);
        final repository = _repositoryOver(dioWith(transport));

        await expectLater(
          repository.clearCompletedDownload(hash),
          throwsA(isA<EngineRejectedException>()),
        );
      });

      test('a 207 with another code is our own error', () async {
        final transport = FakeTransport.json(const {
          'results': [
            {
              'id': hash,
              'ok': false,
              'error': {'code': 'not_found', 'message': 'no'},
            },
          ],
        }, statusCode: 207);
        final repository = _repositoryOver(dioWith(transport));

        await expectLater(
          repository.clearCompletedDownload(hash),
          throwsA(isA<UnexpectedException>()),
        );
      });
    });

    group('deleting a shared file', () {
      const hash = '0123456789abcdef0123456789abcdef';

      test('reads the four fields and sends them back unchanged', () async {
        final transport = FakeTransport((options) {
          if (options.method == 'GET') {
            // More fields than needed, as the real engine answers.
            return const FakeResponse(
              body: {
                'hash': hash,
                'ecid': 123,
                'name': 'file.ext',
                'directory': '/storage/Incoming',
                'incomplete': false,
                'size_bytes': 7,
                'file_type': 'video',
              },
            );
          }
          return const FakeResponse(statusCode: 204, body: {});
        });
        final repository = AmuleRepository(
          apiClient: AmuleApiClient(dioWith(transport)),
          dio: dioWith(transport),
        );

        final target = await repository.fetchSharedFileTarget(hash);
        await repository.deleteSharedFile(hash, target);

        expect(transport.requests.map((r) => '${r.method} ${r.path}'), [
          'GET /api/v1/shared/$hash',
          'DELETE /api/v1/shared/$hash',
        ]);
        // amuleapi's upstream contract: `confirmed_target`, with these
        // names.
        expect(transport.requestBodies.single, {
          'confirmed_target': {
            'ecid': 123,
            'name': 'file.ext',
            'directory': '/storage/Incoming',
            'incomplete': false,
          },
        });
      });

      test('a file already gone is a domain 404', () async {
        final dio = dioWith(
          FakeTransport((_) => const FakeResponse(statusCode: 404, body: {})),
        );
        final repository = AmuleRepository(
          apiClient: AmuleApiClient(dio),
          dio: dio,
        );

        await expectLater(
          repository.fetchSharedFileTarget(hash),
          throwsA(isA<NotFoundException>()),
        );
      });

      test(
        'a file changed in the meantime does not pass for a success',
        () async {
          final dio = dioWith(
            FakeTransport(
              (_) => const FakeResponse(
                statusCode: 409,
                body: {
                  'error': {'code': 'selection_changed', 'message': 'x'},
                },
              ),
            ),
          );
          final repository = AmuleRepository(
            apiClient: AmuleApiClient(dio),
            dio: dio,
          );

          await expectLater(
            repository.deleteSharedFile(
              hash,
              const SharedFileTarget(
                ecid: 1,
                name: 'a',
                directory: '/in',
                incomplete: false,
              ),
            ),
            throwsA(
              isA<ConflictException>().having(
                (e) => e.code,
                'code',
                'selection_changed',
              ),
            ),
          );
        },
      );
    });

    group('event stream', () {
      AmuleRepository repositoryOver(FakeTransport transport) =>
          AmuleRepository(
            apiClient: AmuleApiClient(dioWith(transport)),
            dio: dioWith(transport),
          );

      test(
        'a multibyte character split across two chunks stays whole',
        () async {
          // "é" is two bytes: the cut falls between them, which is what decoding
          // chunk by chunk turned into the wrong characters.
          final bytes = utf8.encode(
            'id: 7\nevent: status_changed\n'
            'data: ${jsonEncode(statusPayload(serverName: 'Perché'))}\n\n',
          );
          final cut = bytes.indexOf(0xC3) + 1;
          final transport = FakeTransport(
            (_) => FakeResponse(
              chunks: [bytes.sublist(0, cut), bytes.sublist(cut)],
            ),
          );

          final frames = await repositoryOver(transport).watchEvents().toList();

          expect(frames.first.event, isA<EngineStreamOpenedEvent>());
          final changed = frames.last.event! as EngineStatusChangedEvent;
          expect(changed.status.ed2k.serverName, 'Perché');
          expect(frames.last.id, '7');
        },
      );

      test('asks only for the channels the client listens to', () async {
        final transport = FakeTransport(
          (_) => const FakeResponse(chunks: [<int>[]]),
        );

        await repositoryOver(transport).watchEvents().toList();

        expect(
          transport.requests.single.queryParameters['channels'],
          'status,downloads,search',
        );
      });

      test('if the headers never arrive, the stream gives up', () {
        // A daemon hung before the headers held the subscription forever:
        // nobody reopened anything.
        fakeAsync((async) {
          final dio = Dio()..httpClientAdapter = _SilentAdapter();
          final repository = AmuleRepository(
            apiClient: AmuleApiClient(dio),
            dio: dio,
          );

          Object? failure;
          repository.watchEvents().listen(
            (_) {},
            onError: (Object e) {
              failure = e;
            },
          );
          async.elapse(const Duration(seconds: 19));
          expect(failure, isNull);

          async.elapse(const Duration(seconds: 2));
          expect(failure, isA<NetworkException>());
        });
      });

      test('if the silence lasts 45 seconds, the stream gives up', () async {
        // The daemon beats every 15 seconds: otherwise a connection that died
        // without saying so would keep the stream open and silent forever.
        final clock = FakeAsync();
        Object? failure;
        clock.run((_) {
          final dio = Dio()..httpClientAdapter = _MuteBodyAdapter();
          _repositoryOver(dio).watchEvents().listen(
            (_) {},
            onError: (Object e) {
              failure = e;
            },
          );
        });
        // Leaving the `await for` cancels the stream, and the cancellation goes
        // through a Future of the root zone, which `fakeAsync` does not advance:
        // let it really run, then flush the fake queue.
        Future<void> settle() async {
          for (var turn = 0; turn < 5; turn++) {
            await Future<void>.delayed(Duration.zero);
            clock.flushMicrotasks();
          }
        }

        clock.elapse(const Duration(seconds: 44));
        await settle();
        expect(failure, isNull);

        clock.elapse(const Duration(seconds: 2));
        await settle();
        expect(failure, isA<NetworkException>());
      });

      test(
        'a listener that stops before the headers closes the connection',
        () async {
          // The cancelled generator stops only at the first `yield`, after the
          // headers: nobody read the body and the socket to the daemon stayed
          // open.
          final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
          addTearDown(() => server.close(force: true));
          final requestArrived = Completer<HttpRequest>();
          final socketClosed = Completer<void>();
          server.listen(requestArrived.complete);

          final dio = Dio(
            BaseOptions(baseUrl: 'http://127.0.0.1:${server.port}'),
          );
          final subscription = _repositoryOver(
            dio,
          ).watchEvents().listen((_) {}, onError: (Object _) {});

          final request = await requestArrived.future;
          // Not awaited: the generator ends only when the headers arrive, sent
          // below.
          unawaited(subscription.cancel());

          request.response
            ..statusCode = 200
            ..headers.contentType = ContentType('text', 'event-stream')
            ..headers.chunkedTransferEncoding = false
            ..persistentConnection = false;
          final socket = await request.response.detachSocket();
          socket.listen(
            (_) {},
            onDone: socketClosed.complete,
            onError: (Object _) {
              if (!socketClosed.isCompleted) socketClosed.complete();
            },
          );

          await socketClosed.future.timeout(const Duration(seconds: 5));
          socket.destroy();
        },
      );

      test('`:` comments are not events', () async {
        final transport = FakeTransport(
          (_) => FakeResponse(
            chunks: [
              utf8.encode(
                ': keepalive\n\n'
                'event: resync\n: keepalive\ndata: {"reason":"gap"}\n\n'
                ': keepalive\n\n',
              ),
            ],
          ),
        );

        final frames = await _repositoryOver(
          dioWith(transport),
        ).watchEvents().toList();

        expect(frames, hasLength(2));
        expect(frames.first.event, isA<EngineStreamOpenedEvent>());
        expect(frames.last.event, isA<EngineResyncEvent>());
      });

      test('several `data:` lines are joined with a newline', () async {
        final transport = FakeTransport(
          (_) => FakeResponse(
            chunks: [
              utf8.encode(
                'event: search_closed\ndata: {"search_id":\ndata: 42}\n\n',
              ),
            ],
          ),
        );

        final frames = await _repositoryOver(
          dioWith(transport),
        ).watchEvents().toList();

        expect(
          frames.last.event,
          isA<EngineSearchClosedEvent>().having(
            (e) => e.searchId,
            'searchId',
            42,
          ),
        );
      });

      test('sends Last-Event-ID back only when it has one', () async {
        final transport = FakeTransport(
          (_) => const FakeResponse(chunks: [<int>[]]),
        );
        final repository = repositoryOver(transport);

        await repository.watchEvents().toList();
        await repository.watchEvents(lastEventId: '41').toList();

        expect(
          transport.requests.first.headers.containsKey('Last-Event-ID'),
          isFalse,
        );
        expect(transport.requests.last.headers['Last-Event-ID'], '41');
      });

      test('a drop reaches the listener, it is not lost in a log', () async {
        final transport = FakeTransport.json(const {
          'error': {'code': 'ec_unavailable', 'message': 'not ready'},
        }, statusCode: 503);

        await expectLater(
          repositoryOver(transport).watchEvents().toList(),
          throwsA(isA<DaemonUnavailableException>()),
        );
      });

      test('an unreadable message does not close the stream', () async {
        final transport = FakeTransport(
          (_) => FakeResponse(
            chunks: [
              utf8.encode(
                'event: status_changed\ndata: {non json\n\n'
                'event: resync\ndata: {"reason":"gap"}\n\n',
              ),
            ],
          ),
        );

        final frames = await repositoryOver(transport).watchEvents().toList();

        expect(frames.last.event, isA<EngineResyncEvent>());
      });
    });

    test('decodes the status, search and download SSE events', () {
      final statusEvent = parseSseEngineEvent(
        'status_changed',
        '{"ec_connected":true,"search_all_supported":true,'
            '"ed2k":{"state":"connected","high_id":false,"user_id":1,"server_name":"ed2k-rust"},'
            '"kad":{"state":"connected","firewalled_tcp":true},'
            '"speeds":{"download_speed_bytes_per_second":100,"upload_speed_bytes_per_second":50}}',
      );
      expect(statusEvent, isA<EngineStatusChangedEvent>());

      final searchEvent = parseSseEngineEvent(
        'search_result_added',
        '{"search_id":12,"hash":"0123456789abcdef0123456789abcdef"}',
      );
      expect(
        searchEvent,
        isA<EngineSearchUpdatedEvent>().having(
          (e) => e.searchId,
          'searchId',
          12,
        ),
      );

      final downloadEvent = parseSseEngineEvent(
        'download_updated',
        '{"hash":"0123456789abcdef0123456789abcdef"}',
      );
      expect(downloadEvent, isA<EngineDownloadsUpdatedEvent>());
    });
  });

  group('eD2k servers and Kad', () {
    AmuleRepository repositoryOver(FakeTransport transport) {
      final dio = dioWith(transport);
      return AmuleRepository(apiClient: AmuleApiClient(dio), dio: dio);
    }

    test('the server list is asked for whole', () async {
      final transport = FakeTransport.json(
        serversPayload([serverPayload(ecid: 3)]),
      );

      final servers = await repositoryOver(transport).listServers();

      expect(servers.single.ecid, 3);
      final request = transport.requests.single;
      expect('${request.method} ${request.path}', 'GET /api/v1/servers');
      expect(request.queryParameters['limit'], 1000000000);
    });

    test('each command goes to its path, with its body', () async {
      final transport = FakeTransport((options) {
        if (options.method == 'PATCH') {
          return FakeResponse(body: serverPayload(ecid: 3, priority: 'high'));
        }
        if (options.method == 'DELETE') {
          return const FakeResponse(statusCode: 204);
        }
        if (options.path == '/api/v1/kad/bootstrap') {
          return const FakeResponse(
            statusCode: 202,
            body: {'ip': '203.0.113.5', 'port': 4672},
          );
        }
        return const FakeResponse(statusCode: 202);
      });
      final repository = repositoryOver(transport);

      await repository.addServer(address: '203.0.113.5:4242');
      await repository.addServer(address: '203.0.113.6:4242', name: 'Other');
      await repository.connectToServer(3);
      await repository.removeServer(3);
      final updated = await repository.setServerPriority(
        3,
        ServerPriority.high,
      );
      await repository.updateServerList('http://example.com/server.met');
      await repository.bootstrapKad('203.0.113.5', 4672);
      await repository.updateKadNodes('https://example.com/nodes.dat');

      expect(updated.priority, ServerPriority.high);
      expect(transport.requests.map((r) => '${r.method} ${r.path}'), [
        'POST /api/v1/servers',
        'POST /api/v1/servers',
        'POST /api/v1/servers/3/connect',
        'DELETE /api/v1/servers/3',
        'PATCH /api/v1/servers/3',
        'POST /api/v1/servers_update',
        'POST /api/v1/kad/bootstrap',
        'POST /api/v1/kad/update',
      ]);
      // On the bytes sent: without a name the key is absent, not `null`.
      expect(transport.requestBodies, [
        {'address': '203.0.113.5:4242'},
        {'address': '203.0.113.6:4242', 'name': 'Other'},
        {'priority': 'high'},
        {'url': 'http://example.com/server.met'},
        {'ip': '203.0.113.5', 'port': 4672},
        {'url': 'https://example.com/nodes.dat'},
      ]);
    });

    test('a server that is gone is a domain 404', () async {
      final transport = FakeTransport.json(const {
        'error': {'code': 'not_found', 'message': 'no such server'},
      }, statusCode: 404);

      await expectLater(
        repositoryOver(transport).connectToServer(3),
        throwsA(isA<NotFoundException>()),
      );
    });

    test('the daemon does not remove the server it is connected to', () async {
      final transport = FakeTransport.json(const {
        'error': {'code': 'amuled_rejected', 'message': 'connected'},
      }, statusCode: 400);

      await expectLater(
        repositoryOver(transport).removeServer(3),
        throwsA(
          isA<EngineRejectedException>()
              .having((e) => e.code, 'code', 'amuled_rejected')
              // The daemon's sentence, not dio's: the UI shows it.
              .having((e) => e.message, 'message', 'connected'),
        ),
      );
    });

    test('a malformed address does not pass for an engine refusal', () async {
      final transport = FakeTransport.json(const {
        'error': {'code': 'bad_request', 'message': 'malformed ip'},
      }, statusCode: 400);

      await expectLater(
        repositoryOver(transport).bootstrapKad('1.2.3.4:4672', 4672),
        throwsA(isA<UnexpectedException>()),
      );
    });

    test('a list update already in progress is a 409', () async {
      final transport = FakeTransport.json(const {
        'error': {'code': 'conflict', 'message': 'already downloading'},
      }, statusCode: 409);

      await expectLater(
        repositoryOver(transport).updateServerList('http://example.com/s.met'),
        throwsA(isA<ConflictException>()),
      );
    });
  });

  group('download detail', () {
    test('reads parts, part file, folder, priority and media', () async {
      final transport = FakeTransport.json(
        downloadDetailPayload(
          parts: '#._',
          media: const {
            'duration_seconds': 596,
            'bitrate_kilobits_per_second': 2000,
            'codec': 'H.264',
            'artist': '',
            'album': '',
            'title': '',
          },
        ),
      );

      final detail = await _repositoryOver(
        dioWith(transport),
      ).fetchDownloadDetail('551520eb1d4c2b09462c20ac911b0e9e');

      expect(
        transport.requests.single.path,
        '/api/v1/downloads/551520eb1d4c2b09462c20ac911b0e9e',
      );
      expect(detail.parts, [
        DownloadPartState.complete,
        DownloadPartState.pending,
        DownloadPartState.unavailable,
      ]);
      expect(detail.partFileName, '001.part');
      expect(detail.directory, '/data/amule/Temp');
      expect(detail.status, DownloadStatus.downloading);
      // The payload says `priority_auto: true`: it wins over `priority`.
      expect(detail.priority, DownloadPriority.auto);
      expect(detail.media?.duration, const Duration(seconds: 596));
    });

    test(
      'a finished file has no part file, and `media: null` stays null',
      () async {
        final transport = FakeTransport.json(
          downloadDetailPayload(
            status: 'completed',
            partFileName: null,
            directory: '/data/amule/Incoming',
          ),
        );

        final detail = await _repositoryOver(
          dioWith(transport),
        ).fetchDownloadDetail('551520eb1d4c2b09462c20ac911b0e9e');

        expect(detail.isCompleted, isTrue);
        expect(detail.partFileName, isNull);
        expect(detail.media, isNull);
      },
    );

    test('the priority travels alone in the PATCH', () async {
      final transport = FakeTransport.json(downloadPayload());

      await _repositoryOver(dioWith(transport)).setDownloadPriority(
        '551520eb1d4c2b09462c20ac911b0e9e',
        DownloadPriority.high,
      );

      expect(transport.requests.single.method, 'PATCH');
      // No `action`: one more field would be a command nobody gave.
      expect(transport.requestBodies.single, {'priority': 'high'});
    });

    test('a 404 becomes NotFoundException', () async {
      final transport = FakeTransport.json(const {
        'error': {'code': 'not_found', 'message': 'no partfile'},
      }, statusCode: 404);

      expect(
        _repositoryOver(dioWith(transport)).fetchDownloadDetail('00'),
        throwsA(isA<NotFoundException>()),
      );
    });
  });

  group('stop on low disk space', () {
    test(
      'writes only files.stop_on_low_disk_space, and returns the engine state',
      () async {
        final transport = FakeTransport.json(
          preferencesPayload(
            stopOnLowDiskSpace: false,
            minFreeSpaceMebibytes: 5120,
          ),
        );
        final dio = dioWith(transport);
        final repository = AmuleRepository(
          apiClient: AmuleApiClient(dio),
          dio: dio,
        );

        final prefs = await repository.setStopOnLowDiskSpace(false);

        final request = transport.requests.single;
        expect(
          '${request.method} ${request.path}',
          'PATCH /api/v1/preferences',
        );
        // The threshold does not travel: the switch must not be able to change
        // it.
        expect(transport.requestBodies.single, {
          'files': {'stop_on_low_disk_space': false},
        });
        expect(prefs.stopsOnLowDiskSpace, isFalse);
        expect(prefs.minFreeSpaceMib, 5120);
      },
    );

    test('an engine refusal arrives as a domain exception', () async {
      final transport = FakeTransport.json(const {
        'error': {'code': 'amuled_rejected', 'message': 'no'},
      }, statusCode: 502);
      final dio = dioWith(transport);
      final repository = AmuleRepository(
        apiClient: AmuleApiClient(dio),
        dio: dio,
      );

      await expectLater(
        repository.setStopOnLowDiskSpace(true),
        throwsA(isA<EngineRejectedException>()),
      );
    });
  });

  group('engine health probe', () {
    test(
      'reads /health without logging in, even when the password never arrives',
      () async {
        final transport = FakeTransport.json(
          healthPayload(snapshotReady: false),
        );
        final dio = dioWith(transport, baseUrl: 'http://127.0.0.1:4713');
        dio.interceptors.add(
          AmuleAuthInterceptor(
            dio: dio,
            passwordProvider: () => Completer<String>().future,
          ),
        );

        final health = await _repositoryOver(dio).fetchHealth();

        expect(health.ecConnected, isTrue);
        expect(health.snapshotReady, isFalse);
        expect(health.isReady, isFalse);
        expect(transport.requests.map((r) => r.path), ['/api/v1/health']);
        expect(transport.requests.single.headers['Authorization'], isNull);
      },
    );

    test('an engine that is down is a NetworkException', () async {
      final transport = FakeTransport(
        (_) => FakeResponse.failure(DioExceptionType.connectionError),
      );

      await expectLater(
        _repositoryOver(dioWith(transport)).fetchHealth(),
        throwsA(isA<NetworkException>()),
      );
    });
  });
}
