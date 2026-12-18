import 'dart:async';
import 'dart:io';

import 'package:amule_mcp/src/repositories/macos_keychain_password_repository.dart';
import 'package:test/test.dart';

/// A fake `security`: records the calls and answers with [answers], in
/// order.
class _FakeSecurity {
  _FakeSecurity(this.answers);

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

const String _secrets = '{"api":"abc123","ec":"00","applied":true}';

void main() {
  group('macOS keychain', () {
    test('reads the item of the service and the account, read-only', () async {
      final security = _FakeSecurity([(exitCode: 0, stdout: '$_secrets\n')]);
      final repository = MacosKeychainPasswordRepository(
        service: 'svc',
        account: 'acct',
        runner: security.call,
      );

      expect(await repository.password(), 'abc123');
      expect(security.calls.single, [
        '/usr/bin/security',
        'find-generic-password',
        '-s',
        'svc',
        '-a',
        'acct',
        '-w',
      ]);
    });

    test('one read per process: each read is a prompt', () async {
      final security = _FakeSecurity([(exitCode: 0, stdout: _secrets)]);
      final repository = MacosKeychainPasswordRepository(
        service: 'svc',
        account: 'acct',
        runner: security.call,
      );

      await repository.password();
      await repository.password();

      expect(security.calls, hasLength(1));
    });

    test('after forget it reads again, and finds the new password', () async {
      final security = _FakeSecurity([
        (exitCode: 0, stdout: _secrets),
        (exitCode: 0, stdout: '{"api":"new","ec":"00"}'),
      ]);
      final repository = MacosKeychainPasswordRepository(
        service: 'svc',
        account: 'acct',
        runner: security.call,
      );

      await repository.password();
      repository.forget();

      expect(await repository.password(), 'new');
    });

    test(
      'missing item (exit 44): an error that says to open the app',
      () async {
        final repository = MacosKeychainPasswordRepository(
          service: 'svc',
          account: 'acct',
          runner: _FakeSecurity([(exitCode: 44, stdout: '')]).call,
        );

        await expectLater(
          repository.password(),
          throwsA(
            isA<KeychainException>().having(
              (error) => error.message,
              'message',
              contains('start the app'),
            ),
          ),
        );
      },
    );

    test('a failure is not kept: the next request tries again', () async {
      final security = _FakeSecurity([
        TimeoutException('no consent'),
        (exitCode: 0, stdout: _secrets),
      ]);
      final repository = MacosKeychainPasswordRepository(
        service: 'svc',
        account: 'acct',
        runner: security.call,
      );

      await expectLater(
        repository.password(),
        throwsA(isA<TimeoutException>()),
      );
      expect(await repository.password(), 'abc123');
    });

    test('a value that is not the secrets JSON gives no password', () {
      expect(apiPasswordFromSecrets('abc'), isNull);
      expect(apiPasswordFromSecrets('{"ec":"00"}'), isNull);
      expect(apiPasswordFromSecrets('{"api":""}'), isNull);
      expect(apiPasswordFromSecrets(_secrets), 'abc123');
    });
  });

  // Real, short commands: this is the shell, and what it must prove is that
  // no process survives. No long wait: the 30 s wait is killed. On Windows
  // there is no `sleep` or `echo`: `ping` to the loopback waits a second per
  // attempt, and `echo` belongs to `cmd`.
  group('system commands', () {
    test('at the timeout the command is killed', () async {
      final watch = Stopwatch()..start();

      await expectLater(
        SystemCommands().run(
          _sleep30.executable,
          _sleep30.arguments,
          timeout: const Duration(milliseconds: 100),
        ),
        throwsA(isA<TimeoutException>()),
      );

      expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
    });

    test(
      'an output held open after the command exited still times out',
      () async {
        // `sh` exits at once; the `sleep` it leaves behind keeps its stdout.
        await expectLater(
          SystemCommands().run('/bin/sh', const [
            '-c',
            'sleep 3 &',
          ], timeout: const Duration(milliseconds: 100)),
          throwsA(isA<TimeoutException>()),
        );
      },
      testOn: '!windows',
    );

    test('when the server exits the running commands are killed', () async {
      final commands = SystemCommands();
      final running = commands.run(
        _sleep30.executable,
        _sleep30.arguments,
        timeout: const Duration(minutes: 1),
      );
      // The process must have started before it is killed.
      await Future<void>.delayed(const Duration(milliseconds: 100));

      commands.killRunning();
      final result = await running.timeout(const Duration(seconds: 5));

      expect(result.exitCode, isNot(0));
    });

    test('a command that finishes returns its output', () async {
      final result = await SystemCommands().run(
        _echo.executable,
        _echo.arguments,
        timeout: const Duration(seconds: 5),
      );

      expect(result.exitCode, 0);
      expect(result.stdout.trimRight(), 'hello');
    });
  });
}

String get _system32 =>
    '${Platform.environment['SystemRoot'] ?? r'C:\Windows'}\\System32';

({String executable, List<String> arguments}) get _sleep30 => Platform.isWindows
    ? (
        executable: '$_system32\\PING.EXE',
        arguments: const ['-n', '31', '127.0.0.1'],
      )
    : (executable: '/bin/sleep', arguments: const ['30']);

({String executable, List<String> arguments}) get _echo => Platform.isWindows
    ? (executable: '$_system32\\cmd.exe', arguments: const ['/c', 'echo hello'])
    : (executable: '/bin/echo', arguments: const ['hello']);
