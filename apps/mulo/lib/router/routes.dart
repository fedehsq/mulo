/// Route constants.
///
/// They live apart from the graph (`router.dart`): almost every caller wants
/// just the string, and importing the graph for a string pulls in every screen
/// of the app.
///
/// Careful: a route can be referenced outside Dart too (deep links in
/// `AndroidManifest.xml` / `Info.plist`). Before renaming one, check the native
/// side: the breakage is silent. The Android manifest declares one deep link
/// only, the pairing one: see [pairLink].
class Routes {
  const Routes._();

  static const String home = '/';

  /// Network state, reconnection and details for whoever wants to understand.
  static const String technicalDetails = '/technical-details';

  /// The preview of a download while it arrives. The parameter is the file's
  /// hash: the screen loads what it needs by itself.
  static const String preview = '/downloads/:hash/play';

  /// [preview] with the hash in its place.
  static String previewOf(String hash) =>
      preview.replaceFirst(':hash', Uri.encodeComponent(hash));

  /// The QR's pairing link, `<Env.pairingScheme>://lan/pair?…`: only the
  /// platform reaches it, from the `<intent-filter>` of
  /// `android/app/src/main/AndroidManifest.xml` (host `lan`, path `/pair`).
  /// Renaming it breaks the link without an error. Nothing navigates there
  /// from Dart: its redirect hands over the offer and goes to [pairConfirm].
  static const String pairLink = '/pair';

  /// The pairing confirmation. No parameters: the offer's secret stays in the
  /// service, not in the router's location nor in the history.
  static const String pairConfirm = '/pair/confirm';

  /// The QR a phone pairs with this computer through.
  static const String phonePairing = '/phones/pair';

  /// The finished files of a paired phone. The parameter is the phone's pin,
  /// the fingerprint of its certificate: the screen loads the rest by itself.
  static const String phoneFiles = '/phones/:pin';

  /// [phoneFiles] with the pin in its place.
  static String phoneFilesOf(String pin) =>
      phoneFiles.replaceFirst(':pin', Uri.encodeComponent(pin));

  /// A phone's file in the player: the phone's pin and the file's opaque id
  /// (`PhonePlayArgs`).
  static const String phonePlay = '/phones/:pin/files/:fileId/play';

  /// [phonePlay] with pin and id in their places.
  static String phonePlayOf(String pin, String fileId) => phonePlay
      .replaceFirst(':pin', Uri.encodeComponent(pin))
      .replaceFirst(':fileId', Uri.encodeComponent(fileId));
}
