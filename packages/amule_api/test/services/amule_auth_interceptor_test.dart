import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:fake_async/fake_async.dart';
import 'package:amule_api/src/api/amule_api_client.dart';
import 'package:amule_api/src/exceptions/amule_exception.dart';
import 'package:amule_api/src/models/engine_event.dart';
import 'package:amule_api/src/repositories/amule_repository.dart';
import 'package:amule_api/src/services/amule_auth_interceptor.dart';
import 'package:amule_api/testing.dart';
import 'package:test/test.dart';

/// A real `amuleapi` on localhost: request order, the single login and the
/// races between concurrent retries cannot be seen with a fake adapter.
class _Daemon {
  late final HttpServer _server;
  int logins = 0;
  int statusRequests = 0;

  /// The token the server accepts: changing it simulates a restart.
  String? validToken;

  /// When true, even the token just issued is rejected.
  bool rejectEverything = false;

  /// Holds the requests to `/slow`: it is what makes a `401` arrive after the
  /// token has already been renewed.
  final Completer<void> slowGate = Completer<void>();
  final Completer<void> slowArrived = Completer<void>();

  String get baseUrl => 'http://127.0.0.1:${_server.port}';

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((request) async {
      await request.drain<void>();
      final response = request.response;
      response.headers.contentType = ContentType.json;
      if (request.uri.path.endsWith('/events') &&
          !rejectEverything &&
          request.headers.value('authorization') == 'Bearer $validToken') {
        response.headers.contentType = ContentType('text', 'event-stream');
        response.write('event: resync\ndata: {"reason":"gap"}\n\n');
      } else if (request.uri.path.endsWith('/auth/login')) {
        logins += 1;
        // The login takes time: it is what makes the waiters overlap.
        await Future<void>.delayed(const Duration(milliseconds: 30));
        validToken = 'token-$logins';
        response.write(jsonEncode({'token': validToken}));
      } else {
        statusRequests += 1;
        if (request.uri.path.endsWith('/slow') && !slowGate.isCompleted) {
          slowArrived.complete();
          await slowGate.future;
        }
        final header = request.headers.value('authorization');
        if (rejectEverything || header != 'Bearer $validToken') {
          response.statusCode = 401;
          response.write(
            jsonEncode({
              'error': {'code': 'unauthorized', 'message': 'no'},
            }),
          );
        } else {
          response.write(jsonEncode({'ok': true}));
        }
      }
      await response.close();
    });
  }

  Future<void> stop() => _server.close(force: true);
}

void main() {
  late _Daemon daemon;
  late Dio dio;

  setUp(() async {
    daemon = _Daemon();
    await daemon.start();
    dio = Dio(BaseOptions(baseUrl: daemon.baseUrl));
    dio.interceptors.add(
      AmuleAuthInterceptor(dio: dio, passwordProvider: () async => 'secret'),
    );
  });

  tearDown(() async {
    dio.close(force: true);
    await daemon.stop();
  });

  test(
    'the login waits for the password from the gateway, and uses it',
    () async {
      final password = Completer<String>();
      final waiting = Dio(BaseOptions(baseUrl: daemon.baseUrl));
      addTearDown(() => waiting.close(force: true));
      waiting.interceptors.add(
        AmuleAuthInterceptor(
          dio: waiting,
          passwordProvider: () => password.future,
        ),
      );

      final request = waiting.get<dynamic>('/api/v1/status');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(daemon.logins, 0);

      password.complete('secret');
      final response = await request;

      expect(response.statusCode, 200);
      expect(daemon.logins, 1);
    },
  );

  test(
    'a password that never arrives does not leave the request hanging',
    () async {
      final waiting = Dio(BaseOptions(baseUrl: daemon.baseUrl));
      addTearDown(() => waiting.close(force: true));
      waiting.interceptors.add(
        AmuleAuthInterceptor(
          dio: waiting,
          passwordProvider: () => Completer<String>().future,
          passwordTimeout: const Duration(milliseconds: 20),
        ),
      );

      await expectLater(
        waiting.get<dynamic>('/api/v1/status'),
        throwsA(isA<DioException>()),
      );
      expect(daemon.logins, 0);
    },
  );

  test('on a 401 it signs in again and retries the request once', () async {
    await dio.get<dynamic>('/api/v1/status');
    expect(daemon.logins, 1);

    // The daemon restarts: the token the client holds is no longer valid.
    daemon.validToken = 'token-after-restart';
    daemon.statusRequests = 0;

    final response = await dio.get<dynamic>('/api/v1/status');

    expect(response.statusCode, 200);
    expect(daemon.logins, 2);
    expect(daemon.statusRequests, 2);
  });

  test('a second 401 is the real answer: no endless loop', () async {
    await dio.get<dynamic>('/api/v1/status');
    daemon.rejectEverything = true;
    daemon.statusRequests = 0;

    await expectLater(
      dio.get<dynamic>('/api/v1/status'),
      throwsA(
        isA<DioException>().having(
          (e) => e.response?.statusCode,
          'status',
          401,
        ),
      ),
    );
    expect(daemon.statusRequests, 2);
  });

  test('concurrent rejected requests make a single login', () async {
    await dio.get<dynamic>('/api/v1/status');
    daemon.validToken = 'token-after-restart';
    daemon.logins = 0;

    final responses = await Future.wait([
      for (var i = 0; i < 5; i++) dio.get<dynamic>('/api/v1/status'),
    ]);

    expect(responses.map((r) => r.statusCode), everyElement(200));
    expect(daemon.logins, 1);
  });

  test('a late 401 does not discard the token just renewed', () async {
    await dio.get<dynamic>('/api/v1/status');

    // It starts with the old token and stays pending.
    final slow = dio.get<dynamic>('/api/v1/slow');
    await daemon.slowArrived.future;

    // Meanwhile another request discovers the restart and renews the token.
    daemon.validToken = 'token-after-restart';
    await dio.get<dynamic>('/api/v1/status');
    expect(daemon.logins, 2);

    // Now the first one's `401` arrives: it is about the old token, not the
    // current one, so no other login is needed.
    daemon.slowGate.complete();
    final response = await slow;

    expect(response.statusCode, 200);
    expect(daemon.logins, 2);
  });

  group('event stream', () {
    AmuleRepository repositoryOver(Dio client) =>
        AmuleRepository(apiClient: AmuleApiClient(client), dio: client);

    test('a 401 on the stream signs in again and reopens it', () async {
      // The restarted daemon rejects the token just as the client reopens the
      // stream: if the `401` did not go through the interceptor, the stream
      // would never come back and nobody would notice.
      await dio.get<dynamic>('/api/v1/status');
      daemon.validToken = 'token-after-restart';

      final frames = await repositoryOver(dio).watchEvents().toList();

      expect(daemon.logins, 2);
      expect(frames.first.event, isA<EngineStreamOpenedEvent>());
      expect(frames.last.event, isA<EngineResyncEvent>());
    });

    test('a second 401 reaches the listener as a rejection', () async {
      await dio.get<dynamic>('/api/v1/status');
      daemon.rejectEverything = true;

      await expectLater(
        repositoryOver(dio).watchEvents().toList(),
        throwsA(isA<UnauthorizedException>()),
      );
    });
  });

  test('a 401 on the login does not sign in again', () async {
    final login = Dio(BaseOptions(baseUrl: daemon.baseUrl));
    addTearDown(login.close);
    login.interceptors.add(
      AmuleAuthInterceptor(dio: login, passwordProvider: () async => 'secret'),
    );
    final before = daemon.logins;

    await login.post<dynamic>('/api/v1/auth/login');

    expect(daemon.logins, before + 1);
  });

  group('wrong password', () {
    test('the wait between two rejected logins grows, up to 5 minutes', () {
      expect(
        [for (var n = 1; n <= 7; n++) loginBackoff(n).inSeconds],
        [15, 30, 60, 120, 240, 300, 300],
      );
      expect(
        loginBackoff(1, retryAfter: const Duration(minutes: 5)),
        const Duration(minutes: 5),
      );
    });

    test('only a server rejection counts: a starting engine does not', () {
      DioException answered(int status) => DioException(
        requestOptions: RequestOptions(),
        response: Response<void>(
          requestOptions: RequestOptions(),
          statusCode: status,
        ),
      );

      expect(isRejectedLogin(answered(401)), isTrue);
      expect(isRejectedLogin(answered(429)), isTrue);
      expect(isRejectedLogin(answered(503)), isFalse);
      expect(
        isRejectedLogin(
          DioException(
            requestOptions: RequestOptions(),
            type: DioExceptionType.connectionError,
          ),
        ),
        isFalse,
      );
      expect(isRejectedLogin(TimeoutException('password')), isFalse);
    });

    test('after a rejected login, requests do not sign in again until the '
        'wait is over', () {
      fakeAsync((async) {
        // Every request used to make its own login: with polling every 3
        // seconds, `amuleapi` blocked the address after 15 seconds.
        var logins = 0;
        final transport = FakeTransport((options) {
          if (options.path.endsWith('/auth/login')) {
            logins += 1;
            return const FakeResponse(statusCode: 401, body: {});
          }
          return const FakeResponse(body: {'ok': true});
        });
        final start = DateTime(2026);
        final client = dioWith(transport);
        client.interceptors.add(
          AmuleAuthInterceptor(
            dio: client,
            passwordProvider: () async => 'wrong',
            now: () => start.add(async.elapsed),
          ),
        );
        Future<void> poll() async {
          try {
            await client.get<dynamic>('/api/v1/status');
          } on DioException {
            // Expected: the password is wrong.
          }
        }

        unawaited(poll());
        // Dio goes through zero-length timers: `flushMicrotasks` is not enough.
        async.elapse(Duration.zero);
        expect(logins, 1);

        for (var i = 0; i < 4; i++) {
          async.elapse(const Duration(seconds: 3));
          unawaited(poll());
          async.elapse(Duration.zero);
        }
        expect(logins, 1);

        async.elapse(const Duration(seconds: 3));
        unawaited(poll());
        async.elapse(Duration.zero);
        expect(logins, 2);
      });
    });

    test(
      'a restarted engine is tried at once, without waiting for the backoff',
      () {
        fakeAsync((async) {
          // The wait used to remain even after the engine restarted with the
          // right password: up to 5 minutes without a login.
          var accept = false;
          var logins = 0;
          final transport = FakeTransport((options) {
            if (options.path.endsWith('/auth/login')) {
              logins += 1;
              return accept
                  ? const FakeResponse(body: {'token': 'new'})
                  : const FakeResponse(statusCode: 401, body: {});
            }
            return const FakeResponse(body: {'ok': true});
          });
          final start = DateTime(2026);
          final client = dioWith(transport);
          final interceptor = AmuleAuthInterceptor(
            dio: client,
            passwordProvider: () async => 'right',
            now: () => start.add(async.elapsed),
          );
          client.interceptors.add(interceptor);
          Object? outcome;
          void poll() {
            client
                .get<dynamic>('/api/v1/status')
                .then<void>(
                  (_) => outcome = 'ok',
                  onError: (Object e) {
                    outcome = e;
                  },
                );
          }

          poll();
          async.elapse(Duration.zero);
          expect(logins, 1);

          accept = true;
          interceptor.resetLoginBackoff();
          poll();
          async.elapse(Duration.zero);

          expect(logins, 2);
          expect(outcome, 'ok');
        });
      },
    );
  });
}
