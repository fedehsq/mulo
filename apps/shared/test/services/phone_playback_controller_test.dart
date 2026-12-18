import 'dart:async';
import 'dart:io';

import 'package:amule_lan/amule_lan.dart';
import 'package:amule_player/amule_player.dart';
import 'package:amule_player/testing.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mulo_shared/models/phone_playback_state.dart';
import 'package:mulo_shared/repositories/paired_phone_repository.dart';
import 'package:mulo_shared/services/paired_phones_service.dart';
import 'package:mulo_shared/services/phone_playback_controller.dart';

import 'package:mulo_shared/testing.dart';

/// Waits for the controller to leave "opening", without a fixed delay.
Future<PhonePlaybackState> settled(PhonePlaybackController controller) {
  final state = controller.state;
  if (state.value.phase != PhonePlaybackPhase.opening) {
    return Future.value(state.value);
  }
  final done = Completer<PhonePlaybackState>();
  void listener() {
    if (state.value.phase == PhonePlaybackPhase.opening) return;
    state.removeListener(listener);
    done.complete(state.value);
  }

  state.addListener(listener);
  return done.future;
}

/// A proxy that does not bind: the loopback with no free ports, say.
class _BrokenProxy extends LanStreamProxy {
  @override
  Future<Uri> start(
    PhoneApiClient phone,
    String fileId, {
    required String extension,
  }) async => throw const SocketException('no port');
}

/// The real search for the phone, held until the test lets it go: the screen
/// can go away while it runs.
class _HeldReach extends PairedPhonesService {
  _HeldReach({
    required super.repository,
    required super.discovery,
    required super.clients,
  });

  final Completer<void> hold = Completer();
  Future<PhoneReach>? reached;

  @override
  Future<PhoneReach> reach(String pin) async {
    await hold.future;
    return reached = super.reach(pin);
  }
}

/// The real proxy, whose start is held until the test lets it go.
class _HeldProxy extends LanStreamProxy {
  final Completer<void> entered = Completer();
  final Completer<void> hold = Completer();
  final Completer<void> stoppedOnceStarted = Completer();
  Uri? url;

  @override
  Future<Uri> start(
    PhoneApiClient phone,
    String fileId, {
    required String extension,
  }) async {
    entered.complete();
    await hold.future;
    return url = await super.start(phone, fileId, extension: extension);
  }

  @override
  Future<void> stop() async {
    // `start` stops first too: only a stop after it returned counts.
    final started = url != null;
    await super.stop();
    if (started && !stoppedOnceStarted.isCompleted) {
      stoppedOnceStarted.complete();
    }
  }
}

void main() {
  group('the format from the name', () {
    test('the extension as the phone reads it', () {
      expect(phoneFileExtension('x.MKV '), 'mkv');
      expect(phoneFileExtension('film.tar.gz..'), 'gz');
      expect(phoneFileExtension('noext'), '');
    });

    test('picks the demuxer options', () {
      expect(phoneFileFormat('a.webm'), PreviewFormat.matroska);
      expect(phoneFileFormat('a.mka'), PreviewFormat.matroska);
      expect(phoneFileFormat('a.MOV'), PreviewFormat.mp4);
      expect(phoneFileFormat('a.m4a'), PreviewFormat.mp4);
      expect(phoneFileFormat('a.mp3'), PreviewFormat.mp3);
      expect(phoneFileFormat('a.avi'), PreviewFormat.avi);
      expect(phoneFileFormat('a.flac'), PreviewFormat.other);
    });
  });

  group('playback', () {
    late FakePhoneServer phone;
    late PairedPhoneRepository repository;
    late PairedPhonesService phones;
    late FakePreviewPlayerGateway player;

    setUp(() async {
      FlutterSecureStorage.setMockInitialValues({});
      phone = await FakePhoneServer.start();
      addTearDown(phone.close);
      repository = testPhoneRepository();
      await repository.save(testPhone(lastPort: phone.port));
      const clients = PinnedHttpClientFactory();
      phones = PairedPhonesService(
        repository: repository,
        discovery: PhoneDiscoveryService(
          clients: clients,
          browser: FakeServiceBrowser(),
        ),
        clients: clients,
      );
      player = FakePreviewPlayerGateway();
    });

    PhonePlaybackController open(String fileId) => PhonePlaybackController(
      pin: testPhonePin,
      fileId: fileId,
      phones: phones,
      player: player,
    );

    test('the player reads the file from the proxy on the loopback, in clear, '
        'and dispose closes everything', () async {
      final controller = open(testPhoneFile().id);

      final state = await settled(controller);
      expect(state.phase, PhonePlaybackPhase.playing);
      expect(state.file?.name, 'Film.mkv');

      final call = player.opens.single;
      expect(call.format, PreviewFormat.matroska);
      expect(call.url.scheme, 'http');
      expect(call.url.host, InternetAddress.loopbackIPv4.address);
      expect(call.url.pathSegments.last, 'media.mkv');

      // What mpv would read: the phone's bytes, passed through the proxy.
      final client = HttpClient();
      addTearDown(client.close);
      final response = await (await client.getUrl(call.url)).close();
      final bytes = await response.fold<List<int>>([], (a, c) => a..addAll(c));
      expect(response.statusCode, HttpStatus.ok);
      expect(bytes, phone.content);

      await controller.dispose();
      expect(player.disposed, isTrue);
      await expectLater(
        client.getUrl(call.url),
        throwsA(isA<SocketException>()),
        reason: 'the proxy no longer listens after the screen',
      );
    });

    test('the player is told whether the file is a video, from the phone\'s '
        'kind', () async {
      // A player that can refuse a file (Media3 on the TV) falls back when a
      // video track is missing: an audio file must not count as one.
      phone.files = [
        testPhoneFile(sizeBytes: 10),
        testPhoneFile(
          id: '2870a8574271178938d92ccf4636f5a7',
          name: 'Song.mp3',
          sizeBytes: 10,
          kind: PhoneFileKind.audio,
        ),
      ];
      final video = open(testPhoneFile().id);
      expect((await settled(video)).phase, PhonePlaybackPhase.playing);
      await video.dispose();
      final audio = open('2870a8574271178938d92ccf4636f5a7');
      expect((await settled(audio)).phase, PhonePlaybackPhase.playing);
      await audio.dispose();

      expect(
        [for (final call in player.opens) call.expectsVideo],
        [true, false],
      );
    });

    test('«Interrompi» from the phone: the player stops and the state says '
        'so', () async {
      final controller = open(testPhoneFile().id);
      addTearDown(controller.dispose);
      expect((await settled(controller)).phase, PhonePlaybackPhase.playing);
      final stopped = Completer<void>();
      controller.state.addListener(() {
        if (controller.state.value.phase == PhonePlaybackPhase.stoppedByPhone &&
            !stopped.isCompleted) {
          stopped.complete();
        }
      });

      // mpv asks for another range, and the phone now refuses.
      phone.playbackStopped = true;
      final client = HttpClient();
      addTearDown(client.close);
      final response = await (await client.getUrl(
        player.opens.single.url,
      )).close();
      await response.drain<void>();
      await stopped.future.timeout(const Duration(seconds: 5));

      expect(response.statusCode, HttpStatus.conflict);
      expect(player.stops, 1);
      expect(controller.state.value.file?.name, 'Film.mkv');
    });

    test('a file no longer in the list does not open the player', () async {
      final controller = open('f' * 32);
      addTearDown(controller.dispose);

      expect((await settled(controller)).phase, PhonePlaybackPhase.fileGone);
      expect(player.opens, isEmpty);
    });

    test('a proxy that does not start ends the wait, instead of saying '
        '"opening" forever', () async {
      final controller = PhonePlaybackController(
        pin: testPhonePin,
        fileId: testPhoneFile().id,
        phones: phones,
        player: player,
        proxy: _BrokenProxy(),
      );
      addTearDown(controller.dispose);

      expect((await settled(controller)).phase, PhonePlaybackPhase.failed);
      expect(player.opens, isEmpty);
    });

    test('the screen gone while the phone is searched for: the connection '
        'found afterwards is closed, and nothing opens', () async {
      const clients = PinnedHttpClientFactory();
      final held = _HeldReach(
        repository: repository,
        discovery: PhoneDiscoveryService(
          clients: clients,
          browser: FakeServiceBrowser(),
        ),
        clients: clients,
      );
      final controller = PhonePlaybackController(
        pin: testPhonePin,
        fileId: testPhoneFile().id,
        phones: held,
        player: player,
      );

      await controller.dispose();
      held.hold.complete();
      while (held.reached == null) {
        await Future<void>.delayed(Duration.zero);
      }
      final reach = await held.reached!;

      expect(reach, isA<PhoneReached>());
      await expectLater(
        (reach as PhoneReached).connection.api.files(),
        throwsA(anything),
        reason: 'a pinned client left open would outlive the screen',
      );
      expect(player.opens, isEmpty);
      expect(phone.requests, isNot(contains('GET /api/v1/files')));
    });

    test('the screen gone while the proxy starts: the proxy is stopped again '
        'once started, and the player never opens', () async {
      final proxy = _HeldProxy();
      final controller = PhonePlaybackController(
        pin: testPhonePin,
        fileId: testPhoneFile().id,
        phones: phones,
        player: player,
        proxy: proxy,
      );
      await proxy.entered.future.timeout(const Duration(seconds: 5));

      await controller.dispose();
      proxy.hold.complete();
      await proxy.stoppedOnceStarted.future.timeout(const Duration(seconds: 5));

      expect(player.opens, isEmpty);
      final client = HttpClient();
      addTearDown(client.close);
      await expectLater(
        client.getUrl(proxy.url!),
        throwsA(isA<SocketException>()),
        reason: 'the proxy started after the dispose no longer listens',
      );
    });

    test('a phone that revoked us says so', () async {
      phone.revoked = true;
      final controller = open(testPhoneFile().id);
      addTearDown(controller.dispose);

      expect((await settled(controller)).phase, PhonePlaybackPhase.revoked);
      expect(player.opens, isEmpty);
    });
  });
}
