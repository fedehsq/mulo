import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:amule_api/models.dart';
import 'package:amule_api/testing.dart';
import 'package:amule_engine/src/models/preview.dart';
import 'package:amule_engine/src/services/preview_readiness.dart';
import 'package:amule_engine/src/services/preview_service.dart';
import 'package:amule_engine/src/repositories/preview_file_repository.dart';
import 'package:amule_engine/src/services/preview_stream_server.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

const String _hash = '551520eb1d4c2b09462c20ac911b0e9e';
const int _p = ed2kPartSize;
const int _size = 3 * _p; // three parts
const Duration _poll = Duration(milliseconds: 20);

/// The byte at offset [o] of the finished file: every range read is checked
/// against this.
int _byteAt(int o) => (o * 31 + 7) & 0xff;

Uint8List _bytes(int start, int end) =>
    Uint8List.fromList([for (var o = start; o < end; o++) _byteAt(o)]);

/// Writes the [complete] parts at their offset, in a sparse file [_size] long.
void _writeParts(File file, Iterable<int> complete) {
  final raf = file.openSync(mode: FileMode.append);
  for (final index in complete) {
    final range = partRange(index, _size);
    raf
      ..setPositionSync(range.start)
      ..writeFromSync(_bytes(range.start, range.end));
  }
  raf.closeSync();
}

List<DownloadPartState> _parts(String letters) => [
  for (final letter in letters.split(''))
    letter == '#' ? DownloadPartState.complete : DownloadPartState.pending,
];

DownloadDetail _detail(
  String parts, {
  required String directory,
  String name = 'film.mkv',
  bool completed = false,
  DownloadPriority priority = DownloadPriority.auto,
}) => DownloadDetail(
  hash: _hash,
  name: name,
  sizeBytes: _size,
  status: completed ? DownloadStatus.completed : DownloadStatus.downloading,
  parts: _parts(parts),
  directory: directory,
  partFileName: completed ? null : '001.part',
  priority: priority,
);

/// A real request to the server, with the given `Range`.
Future<HttpClientResponse> _get(
  HttpClient client,
  Uri url, {
  String? range,
  String method = 'GET',
}) async {
  final request = await client.openUrl(method, url);
  if (range != null) request.headers.set(HttpHeaders.rangeHeader, range);
  return request.close();
}

/// A download's file read with synchronous calls: under `fakeAsync` a real
/// disk read would never return. The path stays the real one.
class _SyncFiles extends PreviewFileRepository {
  const _SyncFiles();

  @override
  Future<PreviewFileReader> open(DownloadDetail detail) async =>
      _SyncReader(fileOf(detail));
}

class _SyncReader implements PreviewFileReader {
  _SyncReader(this.file);

  final File file;

  @override
  Future<Uint8List> read(int start, int length) async {
    final raf = file.openSync();
    try {
      raf.setPositionSync(start);
      return raf.readSync(length);
    } finally {
      raf.closeSync();
    }
  }

  @override
  Future<void> close() async {}
}

/// A file that fails to open for any reason, not the expected one.
class _BrokenFiles extends PreviewFileRepository {
  const _BrokenFiles();

  @override
  Future<PreviewFileReader> open(DownloadDetail detail) async =>
      throw StateError('broken');
}

/// Ten bytes on disk and then a gap that never fills; reading its size stops
/// [server] at the first microtask, i.e. after the response asked to detach
/// from `HttpServer` (which from then on no longer knows it) and before the
/// detached socket arrives: the race window.
class _StoppingSource implements PreviewSource {
  _StoppingSource(this.server, this.file);

  final PreviewStreamServer server;
  final File file;

  @override
  int get sizeBytes {
    scheduleMicrotask(() => unawaited(server.stop()));
    return _size;
  }

  @override
  bool isAvailable(int offset) => offset < 10;

  @override
  int availableEnd(int offset) => 10;

  @override
  Future<void> waitFor(int offset, {required Future<void> cancel}) => cancel;

  @override
  Future<PreviewFileReader> openReader() async => _SyncReader(file);
}

/// The fake repository that also records the order in which priorities reach
/// the engine, not only the order in which they are sent.
class _LandingRepository extends FakeEngineRepository {
  final List<DownloadPriority> landed = [];

  @override
  Future<void> setDownloadPriority(
    String hash,
    DownloadPriority priority,
  ) async {
    await super.setDownloadPriority(hash, priority);
    landed.add(priority);
  }
}

Future<void> _until(bool Function() condition) async {
  for (var i = 0; i < 500 && !condition(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(condition(), isTrue);
}

void main() {
  late Directory temp;
  late Directory incoming;
  late File partFile;
  late FakeEngineRepository repository;
  late PreviewService service;
  late HttpClient client;
  // The periodic re-reads opened by the sessions: to see them stop without
  // waiting for them.
  late List<Timer> polls;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('preview_service');
    incoming = Directory('${temp.path}/Incoming')..createSync();
    partFile = File('${temp.path}/001.part')..createSync();
    repository = FakeEngineRepository();
    polls = [];
    service = PreviewService(
      repository: repository,
      pollInterval: _poll,
      periodicTimer: (interval, tick) {
        final timer = Timer.periodic(interval, tick);
        polls.add(timer);
        return timer;
      },
    );
    client = HttpClient();
  });

  tearDown(() {
    client.close(force: true);
    temp.deleteSync(recursive: true);
  });

  Future<ServedPreviewSession> openReady(String parts) async {
    _writeParts(partFile, [
      for (var i = 0; i < parts.length; i++)
        if (parts[i] == '#') i,
    ]);
    repository.detailAnswers[_hash] = _detail(parts, directory: temp.path);
    final session = service.open(_hash);
    addTearDown(session.close);
    await _until(() => session.state.value.phase == PreviewPhase.ready);
    return session;
  }

  group('the loopback server', () {
    test('serves a present range with a 206', () async {
      final session = await openReady('#..');
      final url = session.state.value.url!;
      expect(url.host, '127.0.0.1');

      final response = await _get(client, url, range: 'bytes=100-199');
      expect(response.statusCode, HttpStatus.partialContent);
      expect(
        response.headers.value(HttpHeaders.contentRangeHeader),
        'bytes 100-199/$_size',
      );
      final body = await response.fold<List<int>>([], (a, b) => a..addAll(b));
      expect(body, _bytes(100, 200));
    });

    test('a request starting in a gap: 416 at once', () async {
      final session = await openReady('#..');

      final response = await _get(
        client,
        session.state.value.url!,
        range: 'bytes=${_p + 10}-',
      );
      expect(response.statusCode, HttpStatus.requestedRangeNotSatisfiable);
      expect(
        response.headers.value(HttpHeaders.contentRangeHeader),
        'bytes */$_size',
      );
      await response.drain<void>();
    });

    test('a wrong token serves nothing', () async {
      final session = await openReady('#..');
      final url = session.state.value.url!;
      final token = url.pathSegments.first;
      final wrong = url.replace(
        pathSegments: [
          '${token.substring(0, token.length - 1)}x',
          url.pathSegments.last,
        ],
      );

      final response = await _get(client, wrong, range: 'bytes=0-9');
      expect(response.statusCode, HttpStatus.notFound);
      await response.drain<void>();
      // And no other file, by name.
      final other = await _get(
        client,
        url.replace(pathSegments: [token, '001.part']),
      );
      expect(other.statusCode, HttpStatus.notFound);
      await other.drain<void>();
    });

    test('a read that reaches a gap stays open, and resumes when the part '
        'arrives', () async {
      final session = await openReady('#.#');
      final response = await _get(
        client,
        session.state.value.url!,
        range: 'bytes=0-${2 * _p - 1}',
      );
      expect(response.statusCode, HttpStatus.partialContent);
      final received = BytesBuilder(copy: false);
      final done = response.forEach(received.add);

      // Stopped at part 1: the session says so. The server holds the read as
      // soon as it has handed part 0 to the kernel, not when the client has
      // read it: the bytes are awaited too, or in CI 28 KiB were still in
      // flight (2026-11-17). Once held, nothing arrives beyond part 0.
      await _until(
        () => session.state.value.heldPart == 1 && received.length >= _p,
      );
      expect(received.length, _p);

      // The part arrives: on disk, then in the engine's detail.
      _writeParts(partFile, [1]);
      repository.detailAnswers[_hash] = _detail('###', directory: temp.path);
      await done;

      expect(received.length, 2 * _p);
      expect(received.takeBytes(), _bytes(0, 2 * _p));
      expect(session.state.value.heldPart, isNull);
    });

    test('a player that closes while waiting cancels the wait', () async {
      final session = await openReady('#..');
      final response = await _get(
        client,
        session.state.value.url!,
        range: 'bytes=0-',
      );
      final subscription = response.listen((_) {});
      await _until(() => session.state.value.heldPart == 1);

      await subscription.cancel();
      client.close(force: true);

      await _until(() => session.state.value.heldPart == null);
    });

    test('a finished file is read from its new folder', () async {
      final session = await openReady('#..');
      // amuled finishes and moves it: no more .part.
      _writeParts(File('${incoming.path}/film.mkv')..createSync(), [0, 1, 2]);
      partFile.deleteSync();
      repository.detailAnswers[_hash] = _detail(
        '',
        directory: incoming.path,
        completed: true,
      );
      await _until(() => session.isAvailable(_p + 5));

      final response = await _get(
        client,
        session.state.value.url!,
        range: 'bytes=${_p + 5}-${_p + 104}',
      );
      expect(response.statusCode, HttpStatus.partialContent);
      final body = await response.fold<List<int>>([], (a, b) => a..addAll(b));
      expect(body, _bytes(_p + 5, _p + 105));
    });

    test('the file finished between two re-reads: the detail is re-read and '
        'served from the new folder', () async {
      // Periodic re-read far off: the request arrives after the move and
      // before the session knows.
      service = PreviewService(
        repository: repository,
        pollInterval: const Duration(hours: 1),
      );
      final session = await openReady('#..');
      _writeParts(File('${incoming.path}/film.mkv')..createSync(), [0, 1, 2]);
      partFile.deleteSync();
      repository.detailAnswers[_hash] = _detail(
        '',
        directory: incoming.path,
        completed: true,
      );

      final response = await _get(
        client,
        session.state.value.url!,
        range: 'bytes=10-109',
      );
      expect(response.statusCode, HttpStatus.partialContent);
      final body = await response.fold<List<int>>([], (a, b) => a..addAll(b));
      expect(body, _bytes(10, 110));
    });

    test('HEAD: the range headers, no body', () async {
      final session = await openReady('#..');

      final response = await _get(
        client,
        session.state.value.url!,
        range: 'bytes=100-199',
        method: 'HEAD',
      );
      expect(response.statusCode, HttpStatus.partialContent);
      expect(response.headers.value(HttpHeaders.contentLengthHeader), '100');
      expect(
        response.headers.value(HttpHeaders.contentRangeHeader),
        'bytes 100-199/$_size',
      );
      final body = await response.fold<List<int>>([], (a, b) => a..addAll(b));
      expect(body, isEmpty);
    });

    test('a method other than GET or HEAD: 405 with Allow', () async {
      final session = await openReady('#..');

      final response = await _get(
        client,
        session.state.value.url!,
        method: 'POST',
      );
      expect(response.statusCode, HttpStatus.methodNotAllowed);
      expect(response.headers.value(HttpHeaders.allowHeader), 'GET, HEAD');
      await response.drain<void>();
    });

    test('with the session closed, the server no longer listens', () async {
      final session = await openReady('#..');
      final url = session.state.value.url!;
      await session.close();

      await expectLater(
        _get(client, url, range: 'bytes=0-9'),
        throwsA(isA<SocketException>()),
      );
    });
  });

  test('with the session closed, a response in progress stops', () async {
    // The socket detached from HttpServer: its close did not see it, and the
    // player received the whole file with the session closed.
    final session = await openReady('###');
    final response = await _get(client, session.state.value.url!);
    expect(response.statusCode, HttpStatus.ok);

    await session.close();
    var received = 0;
    await response
        .forEach((chunk) => received += chunk.length)
        .catchError((Object _) {});
    expect(received, lessThan(_size));
  });

  test('a stop while the response detaches closes that socket too', () async {
    // The socket arrived after stop had emptied the list of detached ones:
    // it stayed open, stuck on the gap, with the server stopped.
    _writeParts(partFile, [0]);
    final server = PreviewStreamServer();
    addTearDown(server.stop);
    final url = await server.start(
      _StoppingSource(server, partFile),
      extension: 'mkv',
    );

    // With the socket closed the request ends, with an error or a truncated
    // body; left open it would never end.
    await _get(client, url, range: 'bytes=0-')
        .then((response) => response.drain<void>())
        .then<void>((_) {}, onError: (Object _) {})
        .timeout(const Duration(seconds: 5));
  });

  group('the session', () {
    test('raises the priority and puts it back at close', () async {
      final session = await openReady('#..');
      expect(repository.commands, ['priority:$_hash:high']);

      await session.close();
      expect(repository.commands, [
        'priority:$_hash:high',
        'priority:$_hash:auto',
      ]);
    });

    test('waits for the parts it needs, then starts', () async {
      repository.detailAnswers[_hash] = _detail(
        '..#',
        directory: temp.path,
        name: 'film.avi',
      );
      final session = service.open(_hash);
      addTearDown(session.close);
      await _until(() => session.state.value.phase == PreviewPhase.waiting);
      expect(session.state.value.missingParts, [0]);

      _writeParts(partFile, [0, 2]);
      repository.detailAnswers[_hash] = _detail(
        '#.#',
        directory: temp.path,
        name: 'film.avi',
      );
      await _until(() => session.state.value.phase == PreviewPhase.ready);
      expect(session.state.value.available, [
        const ByteRange(0, _p),
        const ByteRange(2 * _p, 3 * _p),
      ]);
    });

    test('a download cancelled while watched: notFound', () async {
      final session = await openReady('#..');
      repository.detailAnswers.remove(_hash);
      await _until(() => session.state.value.phase == PreviewPhase.failed);
      expect(session.state.value.failure, PreviewFailure.notFound);
    });

    test('a format we cannot read does not open the server', () async {
      repository.detailAnswers[_hash] = _detail(
        '###',
        directory: temp.path,
        name: 'disco.iso',
      );
      final session = service.open(_hash);
      addTearDown(session.close);
      await _until(() => session.state.value.phase == PreviewPhase.failed);
      expect(session.state.value.failure, PreviewFailure.unsupportedFormat);
      expect(session.state.value.url, isNull);
    });

    test('closed while the priority PATCH is in flight: puts it back '
        'anyway', () async {
      // The case: the user leaves at once, `close` does not know yet there is
      // a priority to put back, the PATCH finishes later and the file stays
      // high.
      final gate = Completer<void>();
      repository
        ..downloadPriorityGate = gate
        ..detailAnswers[_hash] = _detail('#..', directory: temp.path);
      final session = service.open(_hash);
      await _until(() => repository.commands.isNotEmpty);

      // The close waits for the PATCH in flight and its restore.
      final closing = session.close();
      gate.complete();
      await closing;
      expect(repository.commands, [
        'priority:$_hash:high',
        'priority:$_hash:auto',
      ]);
      expect(session.state.value.url, isNull);
    });

    test('a failure stays a failure: releases the waiters, stops server and '
        're-read, and a good re-read does not bring it back up', () async {
      final session = await openReady('#..');
      final url = session.state.value.url!;
      final response = await _get(client, url, range: 'bytes=0-');
      final done = response.drain<void>().catchError((_) {});
      await _until(() => session.state.value.heldPart == 1);

      repository.detailAnswers.remove(_hash);
      await _until(() => session.state.value.phase == PreviewPhase.failed);
      // The player stuck on part 1 is let go.
      await done;
      expect(session.state.value.heldPart, isNull);
      // The server is stopped: the address does not stay in a failed state.
      expect(session.state.value.url, isNull);
      // The re-read is stopped: an engine that answers again does not bring the
      // session back up.
      expect(polls.single.isActive, isFalse);
      expect(session.state.value.phase, PreviewPhase.failed);
      expect(session.state.value.failure, PreviewFailure.notFound);
      await expectLater(
        _get(client, url, range: 'bytes=0-9'),
        throwsA(isA<SocketException>()),
      );
      // And the priority is already put back, without waiting for the close.
      expect(repository.commands.last, 'priority:$_hash:auto');
    });

    test(
      'the app in the background suspends the session; resume reopens it',
      () async {
        final session = await openReady('#..');
        final url = session.state.value.url!;

        service.onAppPaused();
        expect(session.state.value.phase, PreviewPhase.suspended);
        expect(session.state.value.url, isNull);
        await _until(() => repository.commands.length == 2);
        expect(repository.commands.last, 'priority:$_hash:auto');
        await expectLater(
          _get(client, url, range: 'bytes=0-9'),
          throwsA(isA<SocketException>()),
        );
        expect(polls.single.isActive, isFalse, reason: 'no re-read');

        session.resume();
        await _until(() => session.state.value.phase == PreviewPhase.ready);
        final again = session.state.value.url!;
        expect(again, isNot(url));
        expect(repository.commands.last, 'priority:$_hash:high');
        final response = await _get(client, again, range: 'bytes=0-9');
        expect(response.statusCode, HttpStatus.partialContent);
        await response.drain<void>();
      },
    );

    test('a new session closes the previous one', () async {
      final first = await openReady('#..');
      final url = first.state.value.url!;
      final second = service.open(_hash);
      addTearDown(second.close);
      await _until(() => second.state.value.phase == PreviewPhase.ready);

      await expectLater(
        _get(client, url, range: 'bytes=0-9'),
        throwsA(isA<SocketException>()),
      );
    });
  });

  group('the same preview reopened', () {
    test('on the same file the new one starts after the old one put the '
        'priority back', () async {
      // Before, the restore landed after the new one's raise: watched file at auto.
      await openReady('#..');
      final second = service.open(_hash);
      addTearDown(second.close);
      await _until(() => second.state.value.phase == PreviewPhase.ready);

      expect(repository.commands, [
        'priority:$_hash:high',
        'priority:$_hash:auto',
        'priority:$_hash:high',
      ]);
    });

    test(
      'suspended while waiting for the old one to close: does not start',
      () async {
        // The generation number was taken only after the wait: the new session
        // started anyway, server listening and file high in the background.
        await openReady('#..');
        // The old one's restore held back: the new one waits for exactly that.
        final restoreGate = Completer<void>();
        repository.downloadPriorityGate = restoreGate;
        final second = service.open(_hash);
        addTearDown(second.close);
        service.onAppPaused();

        await _until(() => repository.commands.length >= 2);
        repository.downloadPriorityGate = null;
        restoreGate.complete();
        // The old one's close finishes in microtasks: after that, the new one
        // has either started (and already asked for high) or never will.
        await pumpEventQueue();
        expect(second.state.value.phase, PreviewPhase.suspended);
        expect(second.state.value.url, isNull);
        expect(repository.commands, [
          'priority:$_hash:high',
          'priority:$_hash:auto',
        ]);
      },
    );

    test(
      'resume right after the suspension starts again after the restore',
      () async {
        final session = await openReady('#..');

        service.onAppPaused();
        session.resume();
        await _until(() => session.state.value.phase == PreviewPhase.ready);

        expect(repository.commands, [
          'priority:$_hash:high',
          'priority:$_hash:auto',
          'priority:$_hash:high',
        ]);
      },
    );
  });

  group('a teardown already in progress', () {
    late _LandingRepository landing;

    setUp(() {
      landing = _LandingRepository();
      repository = landing;
      service = PreviewService(repository: landing, pollInterval: _poll);
    });

    test('close waits for the restore of a failure\'s teardown', () async {
      // Before, close returned at once: the failure's restore to auto was
      // still in flight, and reopening the same file raised before it.
      final session = await openReady('#..');
      final restoreGate = Completer<void>();
      landing
        ..downloadPriorityGate = restoreGate
        ..detailAnswers.remove(_hash);
      await _until(() => landing.commands.length == 2);
      expect(session.state.value.phase, PreviewPhase.failed);

      var closed = false;
      final closing = session.close().then((_) => closed = true);
      await pumpEventQueue();
      expect(closed, isFalse);

      restoreGate.complete();
      await closing;
      expect(landing.landed, [DownloadPriority.high, DownloadPriority.auto]);
    });

    test('the PATCH to high in flight at the suspension: the resume raises '
        'after its restore', () async {
      // Before, the resume raised at once, and the old PATCH's restore,
      // landing later, left the watched file at auto.
      _writeParts(partFile, [0]);
      landing.detailAnswers[_hash] = _detail('#..', directory: temp.path);
      final raiseGate = Completer<void>();
      landing.downloadPriorityGate = raiseGate;
      final session = service.open(_hash);
      addTearDown(session.close);
      await _until(() => landing.commands.isNotEmpty);
      landing.downloadPriorityGate = null;

      service.onAppPaused();
      session.resume();
      await pumpEventQueue();
      raiseGate.complete();
      await _until(() => session.state.value.phase == PreviewPhase.ready);

      expect(landing.landed, [
        DownloadPriority.high,
        DownloadPriority.auto,
        DownloadPriority.high,
      ]);
    });
  });

  test('any error reading the readiness: unavailable', () async {
    // Before, it escaped at start as an unhandled error, and the session stayed
    // «opening».
    service = PreviewService(
      repository: repository,
      files: const _BrokenFiles(),
      pollInterval: _poll,
    );
    repository.detailAnswers[_hash] = _detail(
      '#..',
      directory: temp.path,
      name: 'film.mp4',
    );
    final session = service.open(_hash);
    addTearDown(session.close);
    await _until(() => session.state.value.phase == PreviewPhase.failed);
    expect(session.state.value.failure, PreviewFailure.unavailable);
  });

  group('which downloads can be previewed', () {
    DownloadItem item({
      int completedBytes = 1,
      String name = 'film.mkv',
      DownloadPriority? priority,
    }) => DownloadItem(
      hash: _hash,
      name: name,
      sizeBytes: _size,
      completedBytes: completedBytes,
      speedBytesPerSecond: 0,
      status: DownloadStatus.downloading,
      progressPercent: 0,
      totalSources: 1,
      transferringSources: 1,
      priority: priority,
    );

    test('ready by the readiness function: listed', () async {
      repository.detailAnswers[_hash] = _detail('#..', directory: temp.path);
      service.onDownloads([item()]);
      await _until(() => service.previewable.value.contains(_hash));
    });

    test('not ready yet: not listed, and not re-read at every list', () {
      fakeAsync((async) {
        var now = DateTime(2026);
        service = PreviewService(repository: repository, now: () => now);
        repository.detailAnswers[_hash] = _detail('..#', directory: temp.path);

        service.onDownloads([item()]);
        async.flushMicrotasks();
        expect(repository.detailReads, 1);
        // New bytes, but too soon.
        now = now.add(const Duration(seconds: 1));
        service.onDownloads([item(completedBytes: 2)]);
        // Time is up, but the same bytes as the check: nothing new.
        now = now.add(previewCheckInterval);
        service.onDownloads([item()]);
        async.flushMicrotasks();
        expect(repository.detailReads, 1);
        expect(service.previewable.value, isEmpty);
      });
    });

    test('an unknown format is not even read', () {
      fakeAsync((async) {
        service.onDownloads([item(name: 'disco.iso')]);
        async.flushMicrotasks();
        expect(repository.detailReads, 0);
      });
    });

    test('a failed list read does not empty the previewable set', () async {
      repository.detailAnswers[_hash] = _detail('#..', directory: temp.path);
      service.onSyncedDownloads(SyncedData([item()]));
      await _until(() => service.previewable.value.contains(_hash));

      service
        ..onSyncedDownloads(const SyncedFailure('engine down'))
        ..onSyncedDownloads(const SyncedLoading());
      expect(service.previewable.value, {_hash});
    });

    test('a file that leaves the list leaves the previewable set', () async {
      repository.detailAnswers[_hash] = _detail('#..', directory: temp.path);
      service.onDownloads([item()]);
      await _until(() => service.previewable.value.contains(_hash));

      service.onDownloads(const []);
      expect(service.previewable.value, isEmpty);
    });

    test('an MP4 with moov at the tail waits for the tail, read from disk', () {
      // ftyp, then an mdat reaching halfway into the third part.
      final head = BytesBuilder()
        ..add([0, 0, 0, 32, ...'ftyp'.codeUnits, ...List.filled(24, 0)])
        ..add([
          ...(ByteData(4)..setUint32(0, 2 * _p + 100)).buffer.asUint8List(),
          ...'mdat'.codeUnits,
        ]);
      File('${temp.path}/001.part').writeAsBytesSync(head.takeBytes());
      repository.detailAnswers[_hash] = _detail(
        '#..',
        directory: temp.path,
        name: 'film.mp4',
      );
      fakeAsync((async) {
        service = PreviewService(
          repository: repository,
          files: const _SyncFiles(),
        );
        service.onDownloads([item(name: 'film.mp4')]);
        async.flushMicrotasks();
        expect(repository.detailReads, 1);
        expect(service.previewable.value, isEmpty);
      });
    });
  });

  group('the priority left high', () {
    final now = DateTime(2026);
    DownloadItem item(
      String hash,
      DownloadPriority? priority, {
      DownloadStatus status = DownloadStatus.downloading,
    }) => DownloadItem(
      hash: hash,
      name: 'film.mkv',
      sizeBytes: _size,
      completedBytes: 1,
      speedBytesPerSecond: 0,
      status: status,
      progressPercent: 0,
      totalSources: 1,
      transferringSources: 1,
      priority: priority,
    );

    test(
      'with no session open, only the downloads at high and not finished',
      () {
        expect(
          priorityRestoresDue(
            downloads: [
              item('a', DownloadPriority.high),
              item('b', DownloadPriority.auto),
              item('c', DownloadPriority.normal),
              item('d', null),
              item(
                'e',
                DownloadPriority.high,
                status: DownloadStatus.completed,
              ),
            ],
            sessionOpen: false,
            lastAttempts: const {},
            now: now,
          ),
          ['a'],
        );
      },
    );

    test('with a session open, none: the high is its own', () {
      expect(
        priorityRestoresDue(
          downloads: [item('a', DownloadPriority.high)],
          sessionOpen: true,
          lastAttempts: const {},
          now: now,
        ),
        isEmpty,
      );
    });

    test('a recent attempt is not repeated', () {
      List<String> due(Duration since) => priorityRestoresDue(
        downloads: [item('a', DownloadPriority.high)],
        sessionOpen: false,
        lastAttempts: {'a': now.subtract(since)},
        now: now,
      );
      expect(due(const Duration(seconds: 1)), isEmpty);
      expect(due(previewCheckInterval), ['a']);
    });

    test('the list puts it back to auto, and not while watching', () async {
      var now = DateTime(2026);
      service = PreviewService(repository: repository, now: () => now);
      final high = item(_hash, DownloadPriority.high);

      service.onDownloads([high]);
      await _until(() => repository.commands.isNotEmpty);
      expect(repository.commands, ['priority:$_hash:auto']);
      // Right after, same list: not written again.
      service.onDownloads([high]);
      await Future<void>.delayed(Duration.zero);
      expect(repository.commands, hasLength(1));

      // While a preview is open the high is intended.
      repository.detailAnswers[_hash] = _detail(
        '#..',
        directory: temp.path,
        priority: DownloadPriority.high,
      );
      final session = service.open(_hash);
      now = now.add(previewCheckInterval);
      service.onDownloads([high]);
      await Future<void>.delayed(Duration.zero);
      expect(repository.commands, hasLength(1));

      // Once closed, the next read puts it back.
      await session.close();
      service.onDownloads([high]);
      await _until(() => repository.commands.length == 2);
      expect(repository.commands.last, 'priority:$_hash:auto');
    });
  });

  test('decideRange: the forms of Range', () {
    bool all(int _) => true;
    expect(decideRange(null, 100, all), isA<ServeRange>());
    final suffix = decideRange('bytes=-10', 100, all) as ServeRange;
    expect((suffix.start, suffix.end, suffix.partial), (90, 99, true));
    final open = decideRange('bytes=10-', 100, all) as ServeRange;
    expect((open.start, open.end), (10, 99));
    final clamped = decideRange('bytes=10-500', 100, all) as ServeRange;
    expect(clamped.end, 99);
    for (final header in [
      'bytes=0-1,5-6',
      'items=0-1',
      'bytes=100-',
      'bytes=9-3',
    ]) {
      expect(decideRange(header, 100, all), isA<RejectRange>(), reason: header);
    }
  });

  test('a copy out of failed does not carry the failure along', () {
    const failed = PreviewState(
      phase: PreviewPhase.failed,
      failure: PreviewFailure.unavailable,
    );
    expect(failed.copyWith(heldPart: () => null).failure, isNotNull);
    expect(failed.copyWith(phase: PreviewPhase.opening).failure, isNull);
  });

  test('the token is compared in full', () {
    expect(tokensMatch('abcd', 'abcd'), isTrue);
    expect(tokensMatch('abce', 'abcd'), isFalse);
    expect(tokensMatch('abc', 'abcd'), isFalse);
  });
}
