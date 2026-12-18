import 'package:amule_mcp/src/config/amule_mcp_config.dart';
import 'package:test/test.dart';

AmuleMcpConfig _config(
  List<String> arguments, {
  Map<String, String> environment = const {},
}) =>
    (parseAmuleMcpArguments(arguments, environment: environment) as AmuleMcpRun)
        .config;

void main() {
  group('configuration', () {
    test('no arguments: the engine on the loopback, no launch', () {
      final config = _config(const []);

      expect(config.apiOrigin, 'http://127.0.0.1:4713');
      expect(config.canLaunch, isFalse);
      expect(config.apiPassword, isNull);
      expect(config.keychainService, defaultKeychainService);
      expect(config.launchTimeout, defaultLaunchTimeout);
      expect(config.verbose, isFalse);
    });

    test('the password from the environment; an empty one does not count', () {
      expect(
        _config(
          const [],
          environment: {apiPasswordVariable: 's3cret'},
        ).apiPassword,
        's3cret',
      );
      expect(
        _config(const [], environment: {apiPasswordVariable: ''}).apiPassword,
        isNull,
      );
    });

    test('an address off the loopback is an error', () {
      for (final url in [
        'http://192.168.1.10:4713',
        'http://example.com',
        'https://127.0.0.1:4713',
        'http://127.0.0.1:4713/api/v1',
      ]) {
        expect(
          () => _config(['--api-url', url]),
          throwsFormatException,
          reason: url,
        );
      }
    });

    test('the loopback in any form, reduced to the origin', () {
      expect(
        _config(['--api-url', 'http://localhost:9000']).apiOrigin,
        'http://localhost:9000',
      );
      expect(
        _config(['--api-url', 'http://[::1]:9000/']).apiOrigin,
        'http://[::1]:9000',
      );
    });

    test('the app to open: by path or by bundle id, not both', () {
      expect(
        _config(['--launch-app', '/Applications/X.app']).canLaunch,
        isTrue,
      );
      expect(
        () => _config([
          '--launch-app',
          '/Applications/X.app',
          '--launch-bundle-id',
          'org.example.x',
        ]),
        throwsFormatException,
      );
    });

    test('the Windows secrets file, only when given', () {
      expect(_config(const []).secureStorageFile, isNull);
      expect(
        _config([
          '--secure-storage-file',
          r'C:\Users\u\AppData\Roaming\Org\App\flutter_secure_storage.dat',
          '--keychain-account',
          'org.example.engine_secrets',
        ]).secureStorageFile,
        r'C:\Users\u\AppData\Roaming\Org\App\flutter_secure_storage.dat',
      );
    });

    test('a wait that is not a number of seconds is an error', () {
      expect(() => _config(['--launch-timeout', '0']), throwsFormatException);
      expect(() => _config(['--launch-timeout', 'x']), throwsFormatException);
      expect(
        _config(['--launch-timeout', '30']).launchTimeout,
        const Duration(seconds: 30),
      );
    });

    test('--help returns the usage, an unknown option is an error', () {
      expect(
        parseAmuleMcpArguments(['--help'], environment: const {}),
        isA<AmuleMcpHelp>(),
      );
      expect(() => _config(['--nope']), throwsFormatException);
      expect(() => _config(['extra']), throwsFormatException);
    });
  });
}
