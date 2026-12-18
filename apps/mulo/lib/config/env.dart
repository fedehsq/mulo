/// The application's environment constants.
///
/// Fixed in the code, but for [apiBaseUrl], which comes from `--dart-define`
/// so that a build can point at another engine without touching the code.
class Env {
  const Env._();

  static const String appName = 'Mulo.';

  /// The scheme of the pairing link the computer's QR carries
  /// (`<scheme>://lan/pair?…`). The same value is in the `<intent-filter>` of
  /// `android/app/src/main/AndroidManifest.xml`: change one without the other
  /// and the camera no longer opens the app. The plugin never sees it.
  static const String pairingScheme = 'mulo';

  /// The `amuleapi` origin passed with `API_BASE_URL`; null without it: then
  /// it is `engineConfig.apiOrigin`, from the port the engine actually uses.
  static const String? apiBaseUrl = bool.hasEnvironment('API_BASE_URL')
      ? String.fromEnvironment('API_BASE_URL')
      : null;
}
