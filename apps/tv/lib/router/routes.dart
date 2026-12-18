/// The TV's route constants.
///
/// Separate from the graph (`router.dart`): whoever wants a string does not
/// import every screen. No route is reached from outside Dart: the TV has no
/// deep links (it shows the pairing link, it does not receive it).
class Routes {
  const Routes._();

  /// The paired phones, and the card that pairs one.
  static const String home = '/';

  /// The QR a phone pairs with this TV through.
  static const String pairing = '/pair';

  /// A paired phone's finished files. The parameter is the phone's pin, the
  /// fingerprint of its certificate.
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
