import 'dart:io';

import 'package:amule_api/amule_api.dart';
import 'package:args/args.dart';

/// The environment variable with the `amuleapi` password: when set, it applies
/// on every platform and the keychain is not read.
const String apiPasswordVariable = 'AMULE_API_PASSWORD';

/// The keychain item's service: `flutter_secure_storage`'s default on macOS,
/// with which the engine plugin writes it.
const String defaultKeychainService = 'flutter_secure_storage_service';

/// How long to wait for a launched (or starting) engine to be ready. A cold
/// start takes seconds, minutes when the bootstrap files must be downloaded
/// (docs/vendor/amule.md).
const Duration defaultLaunchTimeout = Duration(seconds: 90);

/// How the server starts: everything that comes from the command line and the
/// environment, already checked.
class AmuleMcpConfig {
  const AmuleMcpConfig({
    required this.apiOrigin,
    this.apiPassword,
    this.keychainAccount,
    this.keychainService = defaultKeychainService,
    this.secureStorageFile,
    this.launchAppPath,
    this.launchBundleId,
    this.launchTimeout = defaultLaunchTimeout,
    this.verbose = false,
  });

  /// The bare origin of `amuleapi`: the client's paths already carry `/api/v1`.
  final String apiOrigin;

  /// From [apiPasswordVariable]; when set, the keychain is not read.
  final String? apiPassword;

  /// The keychain item's account: the key the app chose for the engine
  /// secrets. On Windows the same key, inside [secureStorageFile].
  final String? keychainAccount;
  final String keychainService;

  /// Windows: the file in which `flutter_secure_storage` keeps the app's
  /// secrets, encrypted: `flutter_secure_storage.dat` in
  /// `%APPDATA%\<CompanyName>\<ProductName>`.
  final String? secureStorageFile;

  /// The app to open when the engine does not answer; without it, no automatic
  /// start. On macOS the `.app`, on Windows the executable.
  final String? launchAppPath;
  final String? launchBundleId;
  final Duration launchTimeout;

  /// The log, on stderr: stdout is the protocol.
  final bool verbose;

  bool get canLaunch => launchAppPath != null || launchBundleId != null;
}

/// What the command line asks for.
sealed class AmuleMcpCommand {
  const AmuleMcpCommand();
}

/// `--help`: the usage, to write to stderr.
final class AmuleMcpHelp extends AmuleMcpCommand {
  const AmuleMcpHelp(this.usage);

  final String usage;
}

/// Start the server with [config].
final class AmuleMcpRun extends AmuleMcpCommand {
  const AmuleMcpRun(this.config);

  final AmuleMcpConfig config;
}

ArgParser _parser() => ArgParser()
  ..addOption(
    'api-url',
    help: 'Origin of amuleapi; loopback only.',
    defaultsTo:
        'http://${AmuleEndpoints.loopbackHost}:${AmuleEndpoints.apiPort}',
  )
  ..addOption(
    'keychain-account',
    help:
        'The key the app stores the engine secrets under: on macOS the '
        'account of the keychain item, on Windows the key inside '
        '--secure-storage-file. Not needed with $apiPasswordVariable.',
  )
  ..addOption(
    'keychain-service',
    help: 'macOS: service of that keychain item.',
    defaultsTo: defaultKeychainService,
  )
  ..addOption(
    'secure-storage-file',
    help:
        'Windows: the app\'s flutter_secure_storage.dat (in %APPDATA%), '
        'encrypted for the user. Not needed with $apiPasswordVariable.',
  )
  ..addOption(
    'launch-app',
    help:
        'Path of the app to open when the engine does not answer: the .app '
        'on macOS, the .exe on Windows.',
  )
  ..addOption(
    'launch-bundle-id',
    help:
        'macOS: bundle id of the app to open when the engine does not '
        'answer.',
  )
  ..addOption(
    'launch-timeout',
    help: 'Seconds to wait for the engine to be ready.',
    defaultsTo: '${defaultLaunchTimeout.inSeconds}',
  )
  ..addFlag('verbose', negatable: false, help: 'Log to stderr.')
  ..addFlag('help', abbr: 'h', negatable: false, help: 'Show this help.');

/// Reads the command line and the environment. A bad value throws a
/// [FormatException] with a message to show as it is.
AmuleMcpCommand parseAmuleMcpArguments(
  List<String> arguments, {
  required Map<String, String> environment,
}) {
  final parser = _parser();
  final ArgResults results;
  try {
    results = parser.parse(arguments);
  } on ArgParserException catch (error) {
    throw FormatException(error.message);
  }
  if (results.flag('help')) {
    return AmuleMcpHelp(
      'Usage: amule_mcp [options]\n\n'
      'MCP server (stdio) for a running aMule engine (amuleapi).\n'
      'The amuleapi password comes from $apiPasswordVariable or, on macOS, '
      'from the login keychain, on Windows from the app\'s secure storage '
      'file.\n\n${parser.usage}',
    );
  }
  if (results.rest.isNotEmpty) {
    throw FormatException('Unexpected arguments: ${results.rest.join(' ')}');
  }

  final apiOrigin = loopbackOrigin(results.option('api-url')!);

  final launchApp = results.option('launch-app');
  final launchBundleId = results.option('launch-bundle-id');
  if (launchApp != null && launchBundleId != null) {
    throw const FormatException(
      'Pass either --launch-app or --launch-bundle-id, not both.',
    );
  }

  final seconds = int.tryParse(results.option('launch-timeout')!);
  if (seconds == null || seconds < 1) {
    throw const FormatException(
      '--launch-timeout must be a whole number of seconds, at least 1.',
    );
  }

  final password = environment[apiPasswordVariable];
  return AmuleMcpRun(
    AmuleMcpConfig(
      apiOrigin: apiOrigin,
      apiPassword: password == null || password.isEmpty ? null : password,
      keychainAccount: results.option('keychain-account'),
      keychainService: results.option('keychain-service')!,
      secureStorageFile: results.option('secure-storage-file'),
      launchAppPath: launchApp,
      launchBundleId: launchBundleId,
      launchTimeout: Duration(seconds: seconds),
      verbose: results.flag('verbose'),
    ),
  );
}

/// The origin of [url], only if it is an `http` URL on the loopback.
///
/// Off the loopback the password would travel in clear text to another
/// machine, and `amuleapi` does not listen elsewhere (docs/vendor/amule.md):
/// such an address is a mistake, not a choice.
String loopbackOrigin(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != 'http' || uri.host.isEmpty) {
    throw FormatException('--api-url must be an http URL: $url');
  }
  final host = uri.host;
  final loopback =
      host == 'localhost' ||
      (InternetAddress.tryParse(host)?.isLoopback ?? false);
  if (!loopback) {
    throw FormatException('--api-url must point to the loopback: $url');
  }
  if ((uri.path.isNotEmpty && uri.path != '/') ||
      uri.hasQuery ||
      uri.hasFragment) {
    throw FormatException('--api-url is the bare origin, without a path: $url');
  }
  return Uri(scheme: 'http', host: host, port: uri.port).toString();
}
