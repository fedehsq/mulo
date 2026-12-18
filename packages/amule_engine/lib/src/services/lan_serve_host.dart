import 'package:amule_api/amule_api.dart';
import 'package:flutter/foundation.dart';

import '../config/amule_engine_config.dart';
import '../models/engine_lifecycle.dart';
import '../models/lan_sharing.dart';
import '../models/lan_tls_front.dart';

/// The native TLS front of home sharing, where there is one (iOS,
/// docs/plans/ios.md, phase 6): the key that never leaves the phone, TLS 1.3
/// on the Wi-Fi and the Bonjour record are native, and every connection is
/// relayed to a Dart server on the loopback, which decides everything else.
abstract interface class LanTlsFront {
  /// Loads the TLS identity, creating it the first time; null if it cannot.
  Future<LanTlsFrontInfo?> prepare();

  ValueListenable<LanTlsFrontFacts> get facts;

  /// Listens on [address], the Wi-Fi's, relaying every connection to
  /// `127.0.0.1:[relayPort]` after a first line with [relaySecret].
  Future<LanTlsFrontOpen> open({
    required String address,
    required int port,
    required int relayPort,
    required String relaySecret,
    required bool advertise,
  });

  Future<void> close();

  /// A paired device is streaming: the background keep-alive holds the app.
  Future<void> setStreaming(bool streaming);
}

/// Home sharing served from Dart: what the gateway shows and forwards in its
/// place. The plugin does not know `amule_lan`, where the server is: the app
/// builds the host from it and hands it in through [LanServeHostFactory].
abstract interface class LanServeHost {
  ValueListenable<LanSharing> get sharing;
  ValueListenable<List<LanClient>> get clients;
  ValueListenable<List<LanPlayback>> get playbacks;

  /// Reads what it kept and starts following the front.
  Future<void> start();
  Future<void> setSharing(bool enabled);
  Future<void> revoke(String id);
  Future<void> stopPlayback(String clientId);
  Future<void> cancelPairing();
  Future<PairingOutcome> beginPairing(
    String host,
    int port,
    String secret,
    String name,
  );
}

/// What a [LanServeHost] is built from.
class LanServeContext {
  const LanServeContext({
    required this.front,
    required this.config,
    required this.repository,
    required this.lifecycle,
  });

  final LanTlsFront front;
  final AmuleLanShareConfig config;

  /// amuled's upload is lowered through it while a device plays (protocol,
  /// §5.5): on iOS the app's own client, as no Dart-less phase exists.
  final P2pEngineRepository repository;
  final ValueListenable<EngineLifecycle> lifecycle;
}

typedef LanServeHostFactory = LanServeHost Function(LanServeContext context);
