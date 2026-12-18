import 'package:amule_api/amule_api.dart';
import 'package:amule_api/testing.dart';
import 'package:amule_engine/amule_engine.dart';
import 'package:amule_engine/testing.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

const String _hash = '551520eb1d4c2b09462c20ac911b0e9e';

const _config = AmuleEngineConfig(
  portMappingDescription: 'test',
  desktopConfigDirName: 'test',
  secretsKey: 'test.secrets',
);

/// The engine behind the fake transport: login, an MKV download in progress
/// and its detail, an event stream that closes at once; the rest does not
/// answer.
FakeTransport _engineTransport() => FakeTransport(
  (options) => switch (options.path) {
    '/api/v1/auth/login' => const FakeResponse(body: {'token': 't'}),
    '/api/v1/downloads' => FakeResponse(
      body: downloadsPayload([downloadPayload(hash: _hash, name: 'film.mkv')]),
    ),
    '/api/v1/events' => const FakeResponse(chunks: []),
    '/api/v1/downloads/$_hash' => FakeResponse(
      body: downloadDetailPayload(hash: _hash, name: 'film.mkv'),
    ),
    _ => FakeResponse.failure(DioExceptionType.connectionError),
  },
);

void main() {
  test('authentication goes on the app\'s client, and the gateway is the '
      'started one', () async {
    final transport = _engineTransport();
    final dio = dioWith(transport, baseUrl: _config.apiOrigin);
    final gateway = FakeEngineGateway();

    final engine = await AmuleEngine.start(
      config: _config,
      httpClient: dio,
      testGateway: gateway,
    );
    addTearDown(engine.onAppPaused);

    expect(engine.gateway, same(gateway));
    expect(dio.interceptors.whereType<AmuleAuthInterceptor>(), hasLength(1));
    // The reads start with the login: the password is the gateway's.
    await _until(() => transport.requests.isNotEmpty);
    expect(transport.requests.first.path, '/api/v1/auth/login');
    expect(transport.requestBodies.first, {'password': 'segreto'});
  });

  test('the preview receives every downloads list the sync reads', () async {
    // Without the listener on `sync.downloads` no file becomes watchable, and
    // the preview is never offered.
    final transport = _engineTransport();
    final engine = await AmuleEngine.start(
      config: _config,
      httpClient: dioWith(transport, baseUrl: _config.apiOrigin),
      testGateway: FakeEngineGateway(),
    );
    addTearDown(engine.onAppPaused);

    await _until(
      () => transport.requests.any(
        (request) => request.path == '/api/v1/downloads/$_hash',
      ),
    );
  });

  test('a stopped engine starts not a single read', () async {
    // The lifecycle wiring goes before `sync.start()`.
    final transport = _engineTransport();
    final engine = await AmuleEngine.start(
      config: _config,
      httpClient: dioWith(transport, baseUrl: _config.apiOrigin),
      testGateway: FakeEngineGateway(
        lifecycle: const EngineLifecycle(phase: EngineRunPhase.stopped),
      ),
    );
    addTearDown(engine.onAppPaused);

    await pumpEventQueue();
    expect(transport.requests, isEmpty);
  });

  group('space for a download', () {
    // 1000 bytes free, no queue, no threshold read: a 600-byte file fits
    // once, not twice.
    FakeTransport spaceTransport() => FakeTransport(
      (options) => switch (options.path) {
        '/api/v1/auth/login' => const FakeResponse(body: {'token': 't'}),
        '/api/v1/status' => FakeResponse(
          body: statusPayload()
            ..['disk'] = {'temp_free_bytes': 1000, 'incoming_free_bytes': null},
        ),
        '/api/v1/downloads' => FakeResponse(body: downloadsPayload(const [])),
        '/api/v1/events' => const FakeResponse(chunks: []),
        _ => FakeResponse.failure(DioExceptionType.connectionError),
      },
    );

    Future<(AmuleEngine, FakeTransport)> startWith(
      AmuleEngineConfig config,
    ) async {
      final transport = spaceTransport();
      final engine = await AmuleEngine.start(
        config: config,
        httpClient: dioWith(transport, baseUrl: config.apiOrigin),
        testGateway: FakeEngineGateway(),
      );
      addTearDown(engine.onAppPaused);
      await engine.sync.refreshStatus();
      return (engine, transport);
    }

    test('with copies in Downloads it counts twice', () async {
      final (engine, transport) = await startWith(
        const AmuleEngineConfig(
          portMappingDescription: 'test',
          desktopConfigDirName: 'test',
          secretsKey: 'test.secrets',
          export: AmuleExportConfig(folderName: 'copie'),
        ),
      );

      await expectLater(
        engine.sync.startSearchDownload(aSearchResult(sizeBytes: 600)),
        throwsA(isA<InsufficientSpaceException>()),
      );
      expect(
        transport.requests.map((r) => r.path),
        isNot(contains(endsWith('/download'))),
      );
    });

    test('without copies it counts once, and the request goes out', () async {
      final (engine, transport) = await startWith(_config);

      // The fake engine does not answer the command: what counts is that it
      // arrived, and that the space check did not stop it first.
      await expectLater(
        engine.sync.startSearchDownload(aSearchResult(sizeBytes: 600)),
        throwsA(isNot(isA<InsufficientSpaceException>())),
      );
      expect(
        transport.requests.map((r) => r.path),
        contains(endsWith('/download')),
      );
    });
  });

  test('a loopback baseUrl on another port does not pass', () async {
    await expectLater(
      AmuleEngine.start(
        config: _config,
        httpClient: dioWith(
          _engineTransport(),
          baseUrl: 'http://127.0.0.1:${_config.apiPort + 1}',
        ),
        testGateway: FakeEngineGateway(),
      ),
      throwsA(isA<AssertionError>()),
    );
  });
}

Future<void> _until(bool Function() condition) async {
  for (var i = 0; i < 500 && !condition(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(condition(), isTrue);
}
