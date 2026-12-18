import 'dart:async';

import 'package:amule_engine/models.dart';
import 'package:amule_engine/testing.dart';

/// The fake gateway with home sharing driven by the test: the switch changes
/// the state as the native side would, and pairing answers when the test
/// completes [pairingAnswer].
///
/// It lives here and not in the plugin's `FakeEngineGateway`, which records
/// nothing of these methods: it is the app that has to see what the screens
/// ask for.
class LanFakeEngineGateway extends FakeEngineGateway {
  LanFakeEngineGateway({super.lanSharing, super.lanClients, super.lifecycle});

  final List<bool> sharingCalls = [];
  final List<String> revoked = [];
  final List<({String host, int port, String secret, String name})> pairings =
      [];
  int cancelCalls = 0;

  /// The outcome of the last pairing asked for: the test completes it. It is
  /// created in `beginPairing`, that is in the test's zone: a `Completer`
  /// created in `setUp` would complete outside `testWidgets`' fake time, and
  /// the wait would never end.
  Completer<PairingOutcome> pairingAnswer = Completer();

  @override
  Future<void> setLanSharing(bool enabled) async {
    sharingCalls.add(enabled);
    final current = lanSharingNotifier.value;
    lanSharingNotifier.value = LanSharing(
      available: current.available,
      enabled: enabled,
      listening: enabled && current.wifiPrefix != null,
      reason: enabled ? null : LanSharingReason.off,
      wifiPrefix: current.wifiPrefix,
      onKnownNetwork: current.onKnownNetwork,
      port: current.port,
      uploadLowered: current.uploadLowered,
    );
  }

  @override
  Future<void> revokeLanClient(String id) {
    revoked.add(id);
    return super.revokeLanClient(id);
  }

  @override
  Future<void> cancelPairing() async {
    cancelCalls += 1;
    if (!pairingAnswer.isCompleted) {
      pairingAnswer.complete(PairingOutcome.cancelled);
    }
  }

  @override
  Future<PairingOutcome> beginPairing(
    String host,
    int port,
    String secret,
    String name,
  ) {
    pairings.add((host: host, port: port, secret: secret, name: name));
    pairingAnswer = Completer();
    return pairingAnswer.future;
  }
}

/// Sharing on and listening on an already known network.
const LanSharing listeningSharing = LanSharing(
  available: true,
  enabled: true,
  listening: true,
  wifiPrefix: '192.168.1.0/24',
  onKnownNetwork: true,
  port: 4714,
);

/// The secret of the test links: 32 lowercase hex digits.
const String testSecret = '00112233445566778899aabbccddeeff';

/// The query of a valid pairing link, as the QR carries it.

String pairingQuery({
  String hosts = '192.168.1.20',
  String secret = testSecret,
  String name = 'Mac%20di%20casa',
}) => 'v=1&h=$hosts&p=40000&s=$secret&n=$name';
