import 'dart:convert';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// The desktop engine's secrets for this install.
///
/// - [apiPassword]: `amuleapi`'s admin password, the login one.
/// - [ecPasswordDigest]: the hex MD5 `amuled` wants in `ECPassword`.
///   Nobody uses the password it would come from: `amuleapi` gets in with the
///   one-time token. 16 random bytes have the same shape, with no password.
/// - [apiApplied]: [apiPassword] has already been written into
///   `amuleapi-passwords`.
typedef EngineSecrets = ({
  String apiPassword,
  String ecPasswordDigest,
  bool apiApplied,
});

const int _apiPasswordBytes = 32;
const int _ecDigestBytes = 16;
final RegExp _ecDigest = RegExp(r'^[0-9a-f]{32}$');

/// New secrets from [random]: the same shape as Android's
/// (`AmuleDaemonDecisions.kt`, `newSecrets`).
EngineSecrets _newEngineSecrets(Random random) {
  List<int> randomBytes(int size) =>
      List<int>.generate(size, (_) => random.nextInt(256));
  return (
    apiPassword: _toHex(randomBytes(_apiPasswordBytes)),
    ecPasswordDigest: _toHex(randomBytes(_ecDigestBytes)),
    apiApplied: false,
  );
}

// Also read by the MCP server (`apiPasswordFromSecrets`): a guard compares the two.
String _serializeEngineSecrets(EngineSecrets secrets) => jsonEncode({
  'api': secrets.apiPassword,
  'ec': secrets.ecPasswordDigest,
  'applied': secrets.apiApplied,
});

/// `null` if missing or truncated: it is regenerated, and at the next start
/// the daemon service realigns `amule.conf` and `amuleapi`.
EngineSecrets? parseEngineSecrets(String? text) {
  if (text == null) return null;
  final Object? decoded;
  try {
    decoded = jsonDecode(text);
  } on FormatException {
    return null;
  }
  if (decoded is! Map<String, dynamic>) return null;
  final api = decoded['api'];
  final ec = decoded['ec'];
  if (api is! String || api.isEmpty) return null;
  if (ec is! String || !_ecDigest.hasMatch(ec)) return null;
  return (
    apiPassword: api,
    ecPasswordDigest: ec,
    apiApplied: decoded['applied'] == true,
  );
}

String _toHex(List<int> bytes) =>
    bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

/// Keeps the desktop engine's secrets with `flutter_secure_storage`: in the
/// login keychain on macOS, in a file encrypted with DPAPI for the user on
/// Windows.
///
/// Generated here per install and not written in the code: `amuleapi` listens
/// on the loopback, where any of the user's programs can talk to it, and a
/// password shared by every install protects nothing.
class EngineSecretRepository {
  EngineSecretRepository({
    required this.key,
    // macOS: the "login" keychain, not the default "data protection" one.
    // That one needs the keychain-access-groups entitlement, which signs only
    // with a team and a provisioning profile (build of 2026-11-13: «"Runner"
    // has entitlements that require signing with a development certificate»).
    // The items stay bound to the app's signature: with the ad hoc signature
    // of a development build, macOS asks for permission after every rebuild.
    this._storage = const FlutterSecureStorage(
      mOptions: MacOsOptions(usesDataProtectionKeychain: false),
    ),
    Random? random,
  }) : _random = random ?? Random.secure();

  /// The keychain key, chosen by the app (`AmuleEngineConfig.secretsKey`).
  /// Stable: changing it means new secrets, and an already configured daemon
  /// that refuses the login until it applies them again.
  final String key;
  final FlutterSecureStorage _storage;
  final Random _random;

  // Both the daemon and the login ask for it, at start and together: two
  // generations in parallel would give the login a password different from
  // the one applied.
  Future<EngineSecrets>? _loading;

  Future<EngineSecrets> loadOrCreate() {
    return _loading ??= _loadOrCreate().catchError((Object error) {
      // A keychain that does not answer today may answer tomorrow.
      _loading = null;
      throw error;
    });
  }

  Future<String> apiPassword() async => (await loadOrCreate()).apiPassword;

  /// To be called after `amuleapi` has accepted [EngineSecrets.apiPassword].
  Future<void> markApiApplied() async {
    final current = await loadOrCreate();
    if (current.apiApplied) return;
    final applied = (
      apiPassword: current.apiPassword,
      ecPasswordDigest: current.ecPasswordDigest,
      apiApplied: true,
    );
    await _storage.write(key: key, value: _serializeEngineSecrets(applied));
    _loading = Future.value(applied);
  }

  Future<EngineSecrets> _loadOrCreate() async {
    final stored = parseEngineSecrets(await _storage.read(key: key));
    if (stored != null) return stored;
    final created = _newEngineSecrets(_random);
    await _storage.write(key: key, value: _serializeEngineSecrets(created));
    return created;
  }
}
