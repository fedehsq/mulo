import 'dart:async';
import 'dart:io';

import 'package:amule_api/amule_api.dart';
import 'package:dart_mcp/stdio.dart';
import 'package:dio/dio.dart';
import 'package:logger/logger.dart';

import 'config/amule_mcp_config.dart';
import 'powershell.dart';
import 'repositories/engine_password_repository.dart';
import 'repositories/macos_keychain_password_repository.dart';
import 'repositories/windows_secure_storage_password_repository.dart';
import 'server/amule_mcp_server.dart';
import 'services/engine_launcher.dart';
import 'services/engine_readiness_service.dart';
import 'services/engine_tool_service.dart';

/// The version the server declares to the client: the pubspec's, which a
/// compiled executable cannot read; a test compares the two.
const String amuleMcpVersion = '0.1.0';

/// The login waits for the person's «Allow» on the keychain: the
/// interceptor's default (10 s) would time it out while they read the prompt.
const Duration _passwordTimeout = Duration(minutes: 2);

/// The server's composition: one `Dio` per process, the interceptor, the
/// repository, the services and the MCP server on [input]/[output]. Returns
/// when the client closes the connection.
///
/// The one question about the platform is here: where to read the password
/// from (the macOS keychain, the Windows encrypted file) and who opens the
/// app. A missing value throws [FormatException].
Future<void> runAmuleMcp(
  AmuleMcpConfig config, {
  required Stream<List<int>> input,
  required StreamSink<List<int>> output,
  Logger? logger,
}) async {
  final log = logger ?? silentLogger();
  final passwords = _passwordRepository(config);
  final launcher = config.canLaunch ? _launcher(config) : null;

  // The app's same limits (`lib/bootstrap.dart`): a hung engine must not hold
  // a call, and with it the tools' queue. Without the SSE stream no response
  // stays open on purpose.
  final dio = Dio(
    BaseOptions(
      baseUrl: config.apiOrigin,
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
    ),
  );
  final auth = AmuleAuthInterceptor(
    dio: dio,
    passwordProvider: passwords.password,
    passwordTimeout: _passwordTimeout,
    logger: log,
  );
  dio.interceptors.add(auth);
  final repository = AmuleRepository(
    apiClient: AmuleApiClient(dio),
    dio: dio,
    logger: log,
  );
  final search = SearchService(repository: repository, logger: log);
  // Without `start()`: no stream or polling, each tool reads when it needs to.
  // And without `onStatus` or `ServerPriorityService`: the app writes the
  // servers' priorities.
  // Two copies per file: the server serves the desktop app, which copies each
  // finished file into Downloads, and space must be counted as it counts it.
  final sync = EngineSyncService(
    repository: repository,
    refreshSearch: search.refresh,
    diskCopiesPerDownload: 2,
    logger: log,
  );
  final readiness = EngineReadinessService(
    repository: repository,
    launcher: launcher,
    timeout: config.launchTimeout,
    logger: log,
  );
  final server = AmuleMcpServer(
    stdioChannel(input: input, output: output),
    version: amuleMcpVersion,
    tools: EngineToolService(
      repository: repository,
      sync: sync,
      search: search,
      ensureReady: readiness.ensureReady,
      renewCredentials: () {
        passwords.forget();
        auth.resetLoginBackoff();
      },
      logger: log,
    ),
  );

  log.i('MCP server started: engine at ${config.apiOrigin}');
  await server.done;
  search.dispose();
  await sync.dispose();
  dio.close(force: true);
  // A `security` still waiting for consent must not outlive the server, with
  // its prompt open; nor must a hung opening of the app.
  passwords.dispose();
  launcher?.dispose();
}

EnginePasswordRepository _passwordRepository(AmuleMcpConfig config) {
  final fromEnvironment = config.apiPassword;
  if (fromEnvironment != null) return EnvPasswordRepository(fromEnvironment);
  if (!Platform.isMacOS && !Platform.isWindows) {
    throw const FormatException(
      'Set $apiPasswordVariable: the app\'s secrets are read on macOS and '
      'Windows only.',
    );
  }
  final account = config.keychainAccount;
  if (account == null || account.isEmpty) {
    throw const FormatException(
      'Pass --keychain-account (the key the app stores the engine secrets '
      'under), or set $apiPasswordVariable.',
    );
  }
  if (Platform.isMacOS) {
    return MacosKeychainPasswordRepository(
      service: config.keychainService,
      account: account,
    );
  }
  final file = config.secureStorageFile;
  if (file == null || !File(file).isAbsolute) {
    throw const FormatException(
      'Pass --secure-storage-file (the absolute path of the app\'s '
      'flutter_secure_storage.dat), or set $apiPasswordVariable.',
    );
  }
  return WindowsSecureStoragePasswordRepository(
    filePath: file,
    key: account,
    powershell: powershellPath(Platform.environment),
  );
}

EngineLauncher _launcher(AmuleMcpConfig config) {
  if (Platform.isMacOS) {
    return MacosEngineLauncher(
      appPath: config.launchAppPath,
      bundleId: config.launchBundleId,
    );
  }
  final exe = config.launchAppPath;
  if (Platform.isWindows && exe != null && File(exe).isAbsolute) {
    return WindowsEngineLauncher(
      exePath: exe,
      powershell: powershellPath(Platform.environment),
    );
  }
  throw const FormatException(
    '--launch-bundle-id works on macOS only, --launch-app on macOS and on '
    'Windows (the absolute path of the app\'s .exe).',
  );
}
