import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:amule_lan/amule_lan.dart';
import 'package:flutter/foundation.dart';
import '../models/paired_phones.dart';
import '../repositories/paired_phone_repository.dart';
import '../services/paired_phones_service.dart';

/// The test phones' token: 64 lowercase hex digits.
const String testPhoneToken =
    '4444444444444444444444444444444444444444444444444444444444444444';

/// The pin of the phone's test certificate,
/// `packages/amule_lan/test/support/certs/phone_cert.pem` (SHA-256 of the DER,
/// `openssl x509 -outform der | shasum -a 256`).
const String testPhonePin =
    '9b766f37e9b75aeb4f295963bccfeb32d4d996a1a8214baafe94955260f9c62c';

/// A paired test phone.
PairedPhone testPhone({
  String pin = testPhonePin,
  String name = 'Galaxy di casa',
  String lastHost = '127.0.0.1',
  int lastPort = 4714,
  int pairedAtMs = 1763251200000,
}) => PairedPhone(
  pin: pin,
  token: testPhoneToken,
  name: name,
  lastHost: lastHost,
  lastPort: lastPort,
  pairedAtMs: pairedAtMs,
);

/// A finished test file on the phone.
PhoneFile testPhoneFile({
  String id = '1870a8574271178938d92ccf4636f5a7',
  String name = 'Film.mkv',
  int sizeBytes = 1048576,
  PhoneFileKind kind = PhoneFileKind.video,
}) => PhoneFile(
  id: id,
  name: name,
  sizeBytes: sizeBytes,
  mimeType: kind == PhoneFileKind.video ? 'video/x-matroska' : 'audio/mpeg',
  kind: kind,
  completedAtMs: 1763251200000,
);

/// A fake phone's server, on the loopback, with `amule_lan`'s test
/// certificate: the client pinned to [testPhonePin] accepts it as the real
/// phone. It answers `info`, `files`, `clients/self` and the content, and
/// [revoked] makes it answer `401` to everything; [playbackStopped] makes the
/// content answer `409 playback_stopped`, as after «Interrompi».
class FakePhoneServer {
  FakePhoneServer._(this._server);

  static Future<FakePhoneServer> start() async {
    // `amule_lan`'s test certificates: every suite that uses it runs from its
    // own folder, `apps/<name>/`, two levels below the repository root.
    const certs = '../../packages/amule_lan/test/support/certs';
    final context = SecurityContext()
      ..useCertificateChain('$certs/phone_cert.pem')
      ..usePrivateKey('$certs/phone_key.pem');
    final server = await HttpServer.bindSecure(
      InternetAddress.loopbackIPv4,
      0,
      context,
    );
    final phone = FakePhoneServer._(server);
    server.listen(phone._handle);
    return phone;
  }

  final HttpServer _server;

  /// The files `GET /api/v1/files` lists; their bytes are [content].
  List<PhoneFile> files = [testPhoneFile(sizeBytes: 10)];
  List<int> content = List.generate(10, (index) => index);
  bool revoked = false;
  bool playbackStopped = false;
  final List<String> requests = [];

  int get port => _server.port;

  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    final path = request.uri.path;
    requests.add('${request.method} $path');
    final response = request.response;
    if (request.headers.value(HttpHeaders.authorizationHeader) !=
            'Bearer $testPhoneToken' ||
        revoked) {
      response
        ..statusCode = HttpStatus.unauthorized
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'error': {'code': 'unauthorized', 'message': 'test'},
          }),
        );
      await response.close();
      return;
    }
    switch ((request.method, path)) {
      case ('GET', '/api/v1/info'):
        _json(response, {
          'protocolVersions': [1],
          'clientId': '0123456789abcdef0123456789abcdef',
          'clientName': 'Desktop',
          'maxStreamsPerClient': 2,
        });
      case ('GET', '/api/v1/files'):
        _json(response, {
          'files': [
            for (final file in files)
              {
                'id': file.id,
                'name': file.name,
                'sizeBytes': file.sizeBytes,
                'mimeType': file.mimeType,
                'kind': file.kind.name,
                'state': 'complete',
                'completedAtMs': file.completedAtMs,
              },
          ],
        });
      case ('DELETE', '/api/v1/clients/self'):
        response.statusCode = HttpStatus.noContent;
      case ('GET' || 'HEAD', _)
          when path.endsWith('/content') && playbackStopped:
        response
          ..statusCode = HttpStatus.conflict
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'error': {'code': 'playback_stopped', 'message': 'test'},
            }),
          );
      case ('GET' || 'HEAD', _) when path.endsWith('/content'):
        response
          ..statusCode = HttpStatus.ok
          ..headers.set(HttpHeaders.acceptRangesHeader, 'bytes')
          ..contentLength = content.length;
        if (request.method == 'GET') response.add(content);
      default:
        response.statusCode = HttpStatus.notFound;
    }
    await response.close();
  }

  static void _json(HttpResponse response, Object body) {
    response
      ..statusCode = HttpStatus.ok
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body));
  }
}

/// A DNS-SD browser that answers [addresses], without multicast.
class FakeServiceBrowser implements LanServiceBrowser {
  FakeServiceBrowser([this.addresses = const []]);

  List<LanServiceAddress> addresses;

  @override
  Future<List<LanServiceAddress>> browse(String serviceType) async => addresses;
}

/// The phones service faked by hand, for the screens: the test decides the
/// list and what the files answer, and looks at what it was asked.
///
/// The screens open no real sockets: inside `testWidgets` time is fake, and a
/// server on the loopback would never answer.
class FakePairedPhonesService implements PairedPhonesService {
  FakePairedPhonesService({
    List<PairedPhone> phones = const [],
    PairedPhonesStatus status = PairedPhonesStatus.ready,
  }) : phonesNotifier = ValueNotifier(
         PairedPhones(status: status, phones: phones),
       );

  final ValueNotifier<PairedPhones> phonesNotifier;

  /// What [files] answers; the test changes it between one call and the next.
  PhoneFilesResult filesAnswer = const PhoneFilesLoaded([]);
  final List<String> forgotten = [];

  /// When set, [forget] throws it instead of removing the phone: the keychain
  /// refusing the removal.
  Object? forgetError;
  int reloads = 0;
  int filesCalls = 0;

  @override
  ValueListenable<PairedPhones> get phones => phonesNotifier;

  @override
  Future<void> reload() async => reloads += 1;

  /// When set, [files] waits for the test to complete it: the search in
  /// progress.
  Completer<void>? filesHold;

  @override
  Future<PhoneFilesResult> files(String pin) async {
    filesCalls += 1;
    await filesHold?.future;
    return filesAnswer;
  }

  @override
  Future<void> forget(String pin) async {
    if (forgetError case final error?) throw error;
    forgotten.add(pin);
    phonesNotifier.value = PairedPhones(
      status: PairedPhonesStatus.ready,
      phones: [...phonesNotifier.value.phones.where((p) => p.pin != pin)],
    );
  }

  @override
  Future<PhoneReach> reach(String pin) async => const PhoneUnreachable();
}

/// The real repository, on the fake keychain the test prepared with
/// `FlutterSecureStorage.setMockInitialValues`.
PairedPhoneRepository testPhoneRepository() =>
    PairedPhoneRepository(key: 'test.paired_phones');

/// The fake listener: the test picks the state, as the real announce and
/// `claim` would.
class FakePairingListener implements PairingListenerService {
  final _ListenerState _state = _ListenerState();
  int opens = 0;
  int closes = 0;

  void emit(PairingListenerState state) => _state.set(state);

  @override
  ObservableValue<PairingListenerState> get state => _state;

  /// When set, [open] throws this, like `NetworkInterface.list` failing to
  /// read the network interfaces.
  Object? openError;

  @override
  Future<void> open() async {
    opens += 1;
    if (openError case final error?) throw error;
    emit(const PairingWaiting('mulo://lan/pair?v=1'));
  }

  @override
  Future<void> close() async {
    closes += 1;
    emit(const PairingIdle());
  }
}

/// An [ObservableValue] written by the test.
class _ListenerState implements ObservableValue<PairingListenerState> {
  PairingListenerState _value = const PairingIdle();
  final List<void Function()> _listeners = [];

  void set(PairingListenerState next) {
    _value = next;
    for (final listener in List.of(_listeners)) {
      listener();
    }
  }

  @override
  PairingListenerState get value => _value;

  @override
  void addListener(void Function() listener) => _listeners.add(listener);

  @override
  void removeListener(void Function() listener) => _listeners.remove(listener);
}
