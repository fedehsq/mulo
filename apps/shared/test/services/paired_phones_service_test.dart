import 'dart:io';

import 'package:amule_lan/amule_lan.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mulo_shared/models/paired_phones.dart';
import 'package:mulo_shared/repositories/paired_phone_repository.dart';
import 'package:mulo_shared/services/paired_phones_service.dart';

import 'package:mulo_shared/testing.dart';

/// A loopback port nobody listens on.
Future<int> deadPort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}

// A keychain that does not answer: on macOS the person can deny access.
class _LockedRepository extends PairedPhoneRepository {
  _LockedRepository() : super(key: 'test.paired_phones');

  @override
  Future<List<PairedPhone>> list() async => throw Exception('denied');
}

// A keychain that reads but refuses the removal.
class _ReadOnlyRepository extends PairedPhoneRepository {
  _ReadOnlyRepository() : super(key: 'test.paired_phones');

  @override
  Future<void> remove(String pin) async => throw Exception('denied');
}

void main() {
  late FakePhoneServer phone;
  late PairedPhoneRepository repository;
  late FakeServiceBrowser browser;
  late PairedPhonesService service;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    phone = await FakePhoneServer.start();
    addTearDown(phone.close);
    repository = testPhoneRepository();
    browser = FakeServiceBrowser();
    const clients = PinnedHttpClientFactory();
    service = PairedPhonesService(
      repository: repository,
      discovery: PhoneDiscoveryService(clients: clients, browser: browser),
      clients: clients,
    );
  });

  test(
    'reload reads the keychain again; before that it is "loading"',
    () async {
      expect(service.phones.value.status, PairedPhonesStatus.loading);
      await repository.save(testPhone(lastPort: phone.port));

      await service.reload();

      expect(service.phones.value.status, PairedPhonesStatus.ready);
      expect(service.phones.value.phones.single.pin, testPhonePin);
    },
  );

  test(
    'a keychain that does not answer is "failed", not an empty list',
    () async {
      const clients = PinnedHttpClientFactory();
      final locked = PairedPhonesService(
        repository: _LockedRepository(),
        discovery: PhoneDiscoveryService(clients: clients, browser: browser),
        clients: clients,
      );

      await locked.reload();

      expect(locked.phones.value.status, PairedPhonesStatus.failed);
    },
  );

  test('the phone\'s files, at the last address', () async {
    await repository.save(testPhone(lastPort: phone.port));

    final result = await service.files(testPhonePin);

    expect(result, isA<PhoneFilesLoaded>());
    expect((result as PhoneFilesLoaded).files.single.name, 'Film.mkv');
    expect(phone.requests, ['GET /api/v1/info', 'GET /api/v1/files']);
  });

  test(
    'with a changed address, discovery finds it again and remembers it',
    () async {
      await repository.save(testPhone(lastPort: await deadPort()));
      browser.addresses = [LanServiceAddress('127.0.0.1', phone.port)];

      final result = await service.files(testPhonePin);

      expect(result, isA<PhoneFilesLoaded>());
      expect(
        (await repository.byPin(testPhonePin))?.lastPort,
        phone.port,
        reason: 'the address that answered becomes the last one (§11)',
      );
    },
  );

  test('no address with its certificate: not found', () async {
    await repository.save(testPhone(lastPort: await deadPort()));

    expect(await service.files(testPhonePin), isA<PhoneFilesNotFound>());
  });

  test(
    'another certificate is not the phone, and does not get the token',
    () async {
      // The same server, but the remembered pin is another phone's: the
      // client refuses the handshake before sending the request.
      await repository.save(testPhone(pin: 'a' * 64, lastPort: phone.port));

      expect(await service.files('a' * 64), isA<PhoneFilesNotFound>());
      expect(phone.requests, isEmpty);
    },
  );

  test('a 401 is "revoked", and nobody re-pairs', () async {
    await repository.save(testPhone(lastPort: phone.port));
    phone.revoked = true;

    expect(await service.files(testPhonePin), isA<PhoneFilesRevoked>());
    expect(await repository.byPin(testPhonePin), isNotNull);
  });

  test('«Dimentica» tells the phone and removes it from here', () async {
    await repository.save(testPhone(lastPort: phone.port));
    await service.reload();

    await service.forget(testPhonePin);

    expect(phone.requests, ['DELETE /api/v1/clients/self']);
    expect(await repository.list(), isEmpty);
    expect(service.phones.value.phones, isEmpty);
  });

  test('«Dimentica» also removes a phone that does not answer', () async {
    await repository.save(testPhone(lastPort: await deadPort()));

    await service.forget(testPhonePin);

    expect(await repository.list(), isEmpty);
  });

  test('«Dimentica» refused by the keychain throws, for the screen to say so, '
      'and the phone stays', () async {
    await repository.save(testPhone(lastPort: phone.port));
    const clients = PinnedHttpClientFactory();
    final readOnly = PairedPhonesService(
      repository: _ReadOnlyRepository(),
      discovery: PhoneDiscoveryService(clients: clients, browser: browser),
      clients: clients,
    );

    await expectLater(readOnly.forget(testPhonePin), throwsException);

    expect(await repository.byPin(testPhonePin), isNotNull);
  });
}
