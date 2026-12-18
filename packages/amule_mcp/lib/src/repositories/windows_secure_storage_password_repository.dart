import 'dart:convert';

import '../powershell.dart';
import 'engine_password_repository.dart';
import 'macos_keychain_password_repository.dart';

/// PowerShell starts in a few seconds, and asks nobody anything: a minute is
/// enough, and after that it is killed.
const Duration windowsSecretsReadTimeout = Duration(minutes: 1);

/// The script's exit code for a file that does not exist.
const int _fileNotFound = 2;

/// The script that decrypts `flutter_secure_storage`'s file and writes its
/// content to stdout in base64.
///
/// On Windows `flutter_secure_storage_windows` 4.x does not use the Credential
/// Manager: it keeps every key in a JSON encrypted with DPAPI for the user
/// (`CryptProtectData`, no entropy), in the `flutter_secure_storage.dat` file
/// of the app's data folder
/// (docs/vendor/flutter_secure_storage_windows.md).
/// `Unprotect` with `CurrentUser` is the same decryption, and only that: the
/// script writes and deletes nothing — the plugin, which deletes a file it
/// cannot decrypt, is the app. Base64 keeps the console's code page out of
/// the picture.
String windowsSecretsReadScript(String filePath) => [
  r"$ErrorActionPreference = 'Stop'",
  '\$file = ${powershellLiteral(filePath)}',
  'if (-not [System.IO.File]::Exists(\$file)) { exit $_fileNotFound }',
  'Add-Type -AssemblyName System.Security',
  r'$plain = [System.Security.Cryptography.ProtectedData]::Unprotect('
      r"[System.IO.File]::ReadAllBytes($file), $null, 'CurrentUser')",
  r'[System.Convert]::ToBase64String($plain)',
].join('; ');

/// The `amuleapi` password from the decrypted file, `null` if it cannot be
/// read.
///
/// The file is `flutter_secure_storage`'s map (key → value, all strings); the
/// value of [key] is the secrets JSON the engine plugin writes, read by
/// [apiPasswordFromSecrets] as on macOS.
String? apiPasswordFromSecureStorage(String base64Text, {required String key}) {
  final Object? decoded;
  try {
    decoded = jsonDecode(utf8.decode(base64Decode(base64Text.trim())));
  } on FormatException {
    return null;
  }
  if (decoded is! Map<String, dynamic>) return null;
  final secrets = decoded[key];
  return secrets is String ? apiPasswordFromSecrets(secrets) : null;
}

/// Reads the password from the encrypted file in which `flutter_secure_storage`
/// keeps the app's secrets on Windows.
///
/// With PowerShell, read-only, once per process as on macOS (here there is no
/// prompt to spare, but the file changes only when the app regenerates the
/// secrets, and then [forget] reads it again). A failure is a
/// [KeychainException], because for the caller it is the same thing: the
/// app's secrets cannot be read.
class WindowsSecureStoragePasswordRepository
    implements EnginePasswordRepository {
  /// Without [runner], the real commands ([SystemCommands]).
  WindowsSecureStoragePasswordRepository({
    required this.filePath,
    required this.key,
    required this.powershell,
    CommandRunner? runner,
    this.timeout = windowsSecretsReadTimeout,
  }) : _commands = runner == null ? SystemCommands() : null,
       _injectedRunner = runner;

  /// The app's `flutter_secure_storage.dat`, absolute.
  final String filePath;

  /// The secrets' key inside the file: the one the app chose.
  final String key;

  /// The absolute `powershell.exe` ([powershellPath]).
  final String powershell;
  final Duration timeout;
  final SystemCommands? _commands;
  final CommandRunner? _injectedRunner;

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
      powershell,
      powershellArguments(windowsSecretsReadScript(filePath)),
      timeout: timeout,
    );
    if (result.exitCode == _fileNotFound) {
      throw KeychainException(
        'No secure storage file at "$filePath": start the app once, so that '
        'it creates the engine secrets.',
      );
    }
    if (result.exitCode != 0) {
      throw KeychainException(
        'Decrypting the secure storage file failed (PowerShell exit '
        '${result.exitCode}): it must belong to the user running this server.',
      );
    }
    final password = apiPasswordFromSecureStorage(result.stdout, key: key);
    if (password == null) {
      throw KeychainException(
        'The secure storage file holds no engine secrets under "$key".',
      );
    }
    return password;
  }
}
