import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mulo_shared/config/storage_keys.dart';
import 'package:mulo_shared/repositories/paired_phone_repository.dart';

import 'package:mulo_shared/testing.dart';

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  Future<Object?> stored(String key) async {
    final text = await const FlutterSecureStorage().read(key: key);
    return text == null ? null : jsonDecode(text);
  }

  test('the app\'s key does not change', () {
    // A new key is an empty store: every phone already paired would have to
    // be paired again with the QR (CLAUDE.md, *Persistence*).
    expect(pairedPhonesKey, 'mule.paired_phones');
  });

  test('saves under the key it receives, with the model\'s keys', () async {
    final repository = PairedPhoneRepository(key: 'test.key');
    await repository.save(testPhone());

    expect(await stored('test.key'), {
      'phones': [
        {
          'pin': testPhonePin,
          'token': testPhoneToken,
          'name': 'Galaxy di casa',
          'lastHost': '127.0.0.1',
          'lastPort': 4714,
          'pairedAtMs': 1763251200000,
        },
      ],
    }, reason: 'the keys written are the pairings\' storage');
    final again = await PairedPhoneRepository(key: 'test.key').list();
    expect(again.single.pin, testPhonePin);
  });

  test('the same pin replaces, another one is added', () async {
    final repository = testPhoneRepository();
    await repository.save(testPhone());
    await repository.save(testPhone(pin: 'b' * 64, name: 'Other'));
    await repository.save(testPhone(lastHost: '192.168.1.40'));

    final phones = await repository.list();
    expect(phones.map((phone) => phone.name), ['Galaxy di casa', 'Other']);
    expect(phones.first.lastHost, '192.168.1.40');
    expect((await repository.byPin('b' * 64))?.name, 'Other');
    expect(await repository.byPin('c' * 64), isNull);
  });

  test('two concurrent saves do not erase each other', () async {
    final repository = testPhoneRepository();
    await Future.wait([
      repository.save(testPhone()),
      repository.save(testPhone(pin: 'b' * 64)),
    ]);

    expect(await repository.list(), hasLength(2));
  });

  test('forgets a phone, and one that is not there is not an error', () async {
    final repository = testPhoneRepository();
    await repository.save(testPhone());
    await repository.remove('c' * 64);
    await repository.remove(testPhonePin);

    expect(await repository.list(), isEmpty);
  });

  test('an unreadable item is not overwritten: neither the read nor the '
      'save takes it for empty', () async {
    const corrupt = '{"phones":[{"pin":"x"}]}';
    FlutterSecureStorage.setMockInitialValues({'test.key': corrupt});
    final repository = PairedPhoneRepository(key: 'test.key');

    await expectLater(repository.list(), throwsFormatException);
    await expectLater(repository.save(testPhone()), throwsFormatException);
    await expectLater(repository.remove(testPhonePin), throwsFormatException);
    expect(
      await const FlutterSecureStorage().read(key: 'test.key'),
      corrupt,
      reason: 'the pairings there were stay where they are',
    );
  });

  group('pairedPhonesFromStorage', () {
    test('nothing stored is an empty list', () {
      expect(pairedPhonesFromStorage(null), isEmpty);
    });

    test('an unreadable text or one of another shape throws', () {
      for (final text in [
        'not json',
        '[1, 2]',
        '{"phones": 3}',
        '{"phones": [1]}',
        jsonEncode({
          'phones': [
            {'pin': 'x'},
            testPhone().toJson(),
          ],
        }),
      ]) {
        expect(
          () => pairedPhonesFromStorage(text),
          throwsFormatException,
          reason: text,
        );
      }
    });
  });
}
