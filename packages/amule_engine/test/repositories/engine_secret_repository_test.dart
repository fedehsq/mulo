import 'dart:math';

import 'package:amule_engine/src/repositories/engine_secret_repository.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // The app chooses the key: what counts here is that the repository reads and
  // writes that very one, and no other.
  const key = 'test.engine_secrets';

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  Future<String?> stored() => const FlutterSecureStorage().read(key: key);

  test('keeps them under the key it receives', () async {
    final secrets = await EngineSecretRepository(key: key).loadOrCreate();

    expect(parseEngineSecrets(await stored()), secrets);
  });

  test(
    'generates them on the first request, then always returns those',
    () async {
      final repository = EngineSecretRepository(key: key, random: Random(1));

      final first = await repository.loadOrCreate();
      final again = await EngineSecretRepository(
        key: key,
        random: Random(2),
      ).loadOrCreate();

      expect(first.apiPassword, hasLength(64));
      expect(first.ecPasswordDigest, matches(RegExp(r'^[0-9a-f]{32}$')));
      expect(first.apiApplied, isFalse);
      expect(again, first);
      expect(parseEngineSecrets(await stored()), first);
    },
  );

  test('two concurrent requests get the same secrets', () async {
    final repository = EngineSecretRepository(key: key);

    final both = await Future.wait([
      repository.apiPassword(),
      repository.apiPassword(),
    ]);

    expect(both.first, both.last);
  });

  test('once the password is applied, it remembers', () async {
    await EngineSecretRepository(key: key).markApiApplied();

    final reloaded = await EngineSecretRepository(key: key).loadOrCreate();

    expect(reloaded.apiApplied, isTrue);
  });

  test(
    'a truncated value is regenerated instead of breaking the login',
    () async {
      FlutterSecureStorage.setMockInitialValues({
        key: '{"api":"x","ec":"non-esadecimale"}',
      });

      final secrets = await EngineSecretRepository(key: key).loadOrCreate();

      expect(secrets.ecPasswordDigest, matches(RegExp(r'^[0-9a-f]{32}$')));
      expect(secrets.apiPassword, isNot('x'));
    },
  );
}
