/// The TV application's constants.
class Env {
  const Env._();

  /// The name on the launcher and in the list of open apps. The same value is
  /// in the manifest's `android:label`, and the guard test compares them.
  static const String appName = 'Mulo. TV';

  /// The scheme of the pairing link the QR carries (`<scheme>://lan/pair?…`):
  /// the one the phone app listens to, in its `<intent-filter>` and its
  /// `Env.pairingScheme`. Change one without the other and the phone's camera
  /// no longer opens the app.
  static const String pairingScheme = 'mulo';

  /// The name the TV introduces itself to the phone with, which shows it among
  /// its paired devices. Fixed: the device's name would need one more native
  /// channel (docs/plans/tv_app.md, question 6), and the phone tells two «TV»
  /// apart by the pairing date.
  static const String pairingDeviceName = 'TV';
}
