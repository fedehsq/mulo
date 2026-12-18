import '../models/lan_serve.dart';
import '../observable_value.dart';

/// The native TLS front the Dart server sits behind (iOS: the engine plugin's
/// Swift side, docs/plans/ios.md, phase 6). It holds the key, which never
/// leaves the device, terminates TLS 1.3 on the Wi-Fi address and relays
/// every connection to this package's loopback server; every decision is the
/// server's. The app implements it over the plugin's bridge: this package
/// does not know the plugin.
abstract interface class LanServeFront {
  /// The TLS identity, created the first time, and the folders. Null where
  /// the key cannot be made.
  Future<LanFrontIdentity?> prepare();

  ObservableValue<LanFrontFacts> get facts;

  /// Listens on [address] and [port], relaying to the loopback [relayPort]
  /// after a first line carrying [relaySecret]. Already listening there, it
  /// only adds or removes the Bonjour record ([advertise]).
  Future<LanFrontOpenResult> open({
    required String address,
    required int port,
    required int relayPort,
    required String relaySecret,
    required bool advertise,
  });

  /// Closes the listener, its record and every relayed connection.
  Future<void> close();

  /// A paired device is streaming: the background keep-alive holds the app.
  void setStreaming(bool streaming);
}

/// amuled's bandwidth limits, through the app's own engine client (§5.5).
abstract interface class LanServeBandwidth {
  /// Null when they cannot be read now (login refused, no answer).
  Future<LanBandwidthLimits?> read();

  /// The upload only, the download left as it is. True if accepted.
  Future<bool> setUpload(int kibps);
}
