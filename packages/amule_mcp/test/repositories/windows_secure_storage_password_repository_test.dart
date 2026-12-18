import 'dart:async';
import 'dart:convert';

import 'package:amule_mcp/src/powershell.dart';
import 'package:amule_mcp/src/repositories/macos_keychain_password_repository.dart';
import 'package:amule_mcp/src/repositories/windows_secure_storage_password_repository.dart';
import 'package:test/test.dart';

/// A fake PowerShell: records the calls and answers with [answers], in
/// order.
class _FakePowershell {
  _FakePowershell(this.answers);

  final List<Object> answers;
  final List<List<String>> calls = [];

  Future<CommandResult> call(
    String executable,
    List<String> arguments, {
    required Duration timeout,
  }) async {
    calls.add([executable, ...arguments]);
    final answer = answers.removeAt(0);
    if (answer is Exception) throw answer;
    return answer as CommandResult;
  }
}

/// The decrypted file as `flutter_secure_storage_windows` 4.2.2 writes it —
/// the map of all the keys, the secrets' value as a JSON string — and as the
/// script prints it: in base64. The shape seen on the PC on 2026-11-15.
String _storage(Map<String, String> entries) =>
    '${base64Encode(utf8.encode(jsonEncode(entries)))}\r\n';

const String _key = 'org.example.engine_secrets';
const String _file =
    r'C:\Users\u\AppData\Roaming\Org\App\flutter_secure_storage.dat';
const String _powershell =
    r'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe';

WindowsSecureStoragePasswordRepository _repository(_FakePowershell fake) =>
    WindowsSecureStoragePasswordRepository(
      filePath: _file,
      key: _key,
      powershell: _powershell,
      runner: fake.call,
    );

void main() {
  group('secrets on Windows', () {
    test(
      'decrypts the file with absolute PowerShell and reads the key',
      () async {
        final fake = _FakePowershell([
          (
            exitCode: 0,
            stdout: _storage({
              'other': 'x',
              _key: '{"api":"abc123","ec":"00","applied":true}',
            }),
          ),
        ]);

        expect(await _repository(fake).password(), 'abc123');
        expect(fake.calls.single, [
          _powershell,
          ...powershellArguments(windowsSecretsReadScript(_file)),
        ]);
      },
    );

    test('the script only reads: no writes, the file as a literal', () {
      final script = windowsSecretsReadScript(r"C:\it's\f.dat");

      expect(script, contains(r"$file = 'C:\it''s\f.dat'"));
      expect(script, contains('::Unprotect('));
      expect(script, contains("'CurrentUser'"));
      expect(
        RegExp(
          r'::Protect\(|Write|Remove-Item|Delete|Set-Content|Out-File|Move-Item',
        ).hasMatch(script),
        isFalse,
      );
    });

    test('one read per process, and after forget it reads again', () async {
      final fake = _FakePowershell([
        (exitCode: 0, stdout: _storage({_key: '{"api":"before"}'})),
        (exitCode: 0, stdout: _storage({_key: '{"api":"after"}'})),
      ]);
      final repository = _repository(fake);

      expect(await repository.password(), 'before');
      expect(await repository.password(), 'before');
      expect(fake.calls, hasLength(1));

      repository.forget();
      expect(await repository.password(), 'after');
    });

    test('missing file (exit 2): an error that says to open the app', () async {
      await expectLater(
        _repository(_FakePowershell([(exitCode: 2, stdout: '')])).password(),
        throwsA(
          isA<KeychainException>().having(
            (error) => error.message,
            'message',
            contains('start the app'),
          ),
        ),
      );
    });

    test('failed decryption: a keychain error, and it retries', () async {
      final fake = _FakePowershell([
        (exitCode: 1, stdout: ''),
        TimeoutException('hung'),
        (exitCode: 0, stdout: _storage({_key: '{"api":"abc123"}'})),
      ]);
      final repository = _repository(fake);

      await expectLater(
        repository.password(),
        throwsA(isA<KeychainException>()),
      );
      await expectLater(
        repository.password(),
        throwsA(isA<TimeoutException>()),
      );
      expect(await repository.password(), 'abc123');
    });

    test('without the key, or with unreadable content: nothing', () {
      expect(
        apiPasswordFromSecureStorage(_storage({'other': 'x'}), key: _key),
        isNull,
      );
      expect(
        apiPasswordFromSecureStorage(_storage({_key: 'abc'}), key: _key),
        isNull,
      );
      expect(apiPasswordFromSecureStorage('not base64!', key: _key), isNull);
      expect(
        apiPasswordFromSecureStorage(
          base64Encode(utf8.encode('[1]')),
          key: _key,
        ),
        isNull,
      );
    });
  });
}
