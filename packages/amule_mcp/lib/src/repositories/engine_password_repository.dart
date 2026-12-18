/// Where the `amuleapi` password comes from.
///
/// The password is per install and is kept by whoever started the engine (on
/// the desktop the app, in the keychain): the server reads it, it does not
/// choose it.
abstract interface class EnginePasswordRepository {
  /// The password, read once per process.
  Future<String> password();

  /// Forgets the one read: the engine rejected it, and the next [password]
  /// reads it again (the app may have regenerated it meanwhile).
  void forget();

  /// Stops a read still in progress: the server is exiting.
  void dispose();
}

/// The password given by the environment (`AMULE_API_PASSWORD`): there is
/// nothing to read again.
class EnvPasswordRepository implements EnginePasswordRepository {
  const EnvPasswordRepository(this._password);

  final String _password;

  @override
  Future<String> password() async => _password;

  @override
  void forget() {}

  @override
  void dispose() {}
}
