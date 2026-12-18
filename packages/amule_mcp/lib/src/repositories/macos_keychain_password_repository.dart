import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'engine_password_repository.dart';

/// `security`'s exit code for an item that does not exist.
const int _itemNotFound = 44;

/// `security` waits for the person's «Allow»: long enough to read the prompt,
/// not forever.
const Duration keychainReadTimeout = Duration(minutes: 2);

/// The outcome of a system command.
typedef CommandResult = ({int exitCode, String stdout});

/// Runs a command and returns its outcome; after [timeout] it kills it and
/// throws [TimeoutException].
typedef CommandRunner =
    Future<CommandResult> Function(
      String executable,
      List<String> arguments, {
      required Duration timeout,
    });

/// The real [CommandRunner], which keeps track of the processes still alive.
///
/// A `security` left hanging on a prompt nobody looks at is killed: when
/// [run] times out, or with [killRunning] when the server exits. An orphaned
/// child process would keep the prompt open after the server is gone.
class SystemCommands {
  final Set<Process> _running = {};

  Future<CommandResult> run(
    String executable,
    List<String> arguments, {
    required Duration timeout,
  }) async {
    final process = await Process.start(executable, arguments);
    _running.add(process);
    final output = process.stdout.transform(utf8.decoder).join();
    // stderr is discarded, but read: a full pipe would block the child.
    unawaited(process.stderr.drain<void>());
    // The timeout covers the output too: a child the command left behind can
    // keep stdout open after the command exited, and the wait would have no
    // end.
    Future<CommandResult> finished() async =>
        (exitCode: await process.exitCode, stdout: await output);
    try {
      return await finished().timeout(timeout);
    } on TimeoutException {
      process.kill();
      rethrow;
    } finally {
      _running.remove(process);
    }
  }

  /// Kills the commands still running.
  void killRunning() {
    for (final process in _running) {
      process.kill();
    }
    _running.clear();
  }
}

/// The `security` arguments to read an item's password.
List<String> keychainReadArguments({
  required String service,
  required String account,
}) => ['find-generic-password', '-s', service, '-a', account, '-w'];

/// The `amuleapi` password from the item's value, `null` if it cannot be read.
///
/// The format is the one `EngineSecretRepository` writes in the engine plugin
/// (`_serializeEngineSecrets`: JSON with `api`, `ec`, `applied`): the two
/// sides change together, and a guard test reads both.
String? apiPasswordFromSecrets(String text) {
  final Object? decoded;
  try {
    decoded = jsonDecode(text);
  } on FormatException {
    return null;
  }
  if (decoded is! Map<String, dynamic>) return null;
  final api = decoded['api'];
  return api is String && api.isNotEmpty ? api : null;
}

/// The keychain item does not exist or cannot be read.
final class KeychainException implements Exception {
  const KeychainException(this.message);

  final String message;

  @override
  String toString() => 'KeychainException: $message';
}

/// Reads the password from macOS's «login» keychain, where the app writes it.
///
/// With `/usr/bin/security`, read-only: the server never writes the item.
/// macOS asks the person to allow the read at every server start; «Always
/// Allow» would bind the item to an executable that is not the app, and is
/// not recommended.
class MacosKeychainPasswordRepository implements EnginePasswordRepository {
  /// Without [runner], the real commands ([SystemCommands]).
  MacosKeychainPasswordRepository({
    required this.service,
    required this.account,
    CommandRunner? runner,
    this.timeout = keychainReadTimeout,
  }) : _commands = runner == null ? SystemCommands() : null,
       _injectedRunner = runner;

  final String service;
  final String account;
  final Duration timeout;
  final SystemCommands? _commands;
  final CommandRunner? _injectedRunner;

  // One read per process: each read is a prompt for the person. A failure is
  // not kept, the next request tries again.
  Future<String>? _password;

  @override
  Future<String> password() => _password ??= _read().catchError((Object error) {
    _password = null;
    throw error;
  });

  @override
  void forget() => _password = null;

  @override
  void dispose() => _commands?.killRunning();

  Future<String> _read() async {
    final result = await (_injectedRunner ?? _commands!.run)(
      '/usr/bin/security',
      keychainReadArguments(service: service, account: account),
      timeout: timeout,
    );
    if (result.exitCode == _itemNotFound) {
      throw KeychainException(
        'No keychain item for account "$account": start the app once, so '
        'that it creates the engine secrets.',
      );
    }
    if (result.exitCode != 0) {
      throw KeychainException(
        'Reading the keychain failed (security exit ${result.exitCode}): '
        'the request may have been denied.',
      );
    }
    final password = apiPasswordFromSecrets(result.stdout.trim());
    if (password == null) {
      throw const KeychainException(
        'The keychain item does not hold the engine secrets.',
      );
    }
    return password;
  }
}
