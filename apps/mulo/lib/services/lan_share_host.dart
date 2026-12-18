import 'package:amule_api/amule_api.dart'
    show AmuleException, P2pEngineRepository;
import 'package:amule_engine/amule_engine.dart';
import 'package:amule_lan/amule_lan.dart';
import 'package:flutter/foundation.dart';
import 'package:logger/logger.dart';

/// Home sharing served from Dart, where the native side is only its TLS
/// front (the iPhone, docs/plans/ios.md, phase 6): `amule_lan`'s
/// [LanShareService], fed by the plugin's front, amuled's limits and the
/// engine's state, and shown by the gateway in the native side's place.
///
/// The app joins the two because the two packages do not see each other:
/// the plugin does not depend on `amule_lan` (CLAUDE.md, *Home sharing*).
LanServeHost buildLanShareHost(
  LanServeContext context, {
  required Logger logger,
}) => LanShareHost(
  LanShareService(
    front: TlsFrontPort(context.front),
    bandwidth: EngineBandwidth(context.repository),
    engineActive: EngineRunning(context.lifecycle),
    port: context.config.port,
    streamUploadCapKibps: context.config.streamUploadCapKibps,
    log: logger.i,
  ),
  logger: logger,
);

/// The service as the gateway shows it: the same values in the plugin's
/// models.
class LanShareHost implements LanServeHost {
  LanShareHost(this._service, {required this._logger}) {
    _service.state.addListener(_mirror);
    _service.clients.addListener(_mirror);
    _service.playbacks.addListener(_mirror);
  }

  final LanShareService _service;
  final Logger _logger;

  late final ValueNotifier<LanSharing> _sharing = ValueNotifier(
    lanSharingOf(_service.state.value),
  );
  late final ValueNotifier<List<LanClient>> _clients = ValueNotifier(
    lanClientsOf(_service.clients.value),
  );
  late final ValueNotifier<List<LanPlayback>> _playbacks = ValueNotifier(
    lanPlaybacksOf(_service.playbacks.value),
  );

  void _mirror() {
    _sharing.value = lanSharingOf(_service.state.value);
    _clients.value = lanClientsOf(_service.clients.value);
    _playbacks.value = lanPlaybacksOf(_service.playbacks.value);
  }

  @override
  ValueListenable<LanSharing> get sharing => _sharing;

  @override
  ValueListenable<List<LanClient>> get clients => _clients;

  @override
  ValueListenable<List<LanPlayback>> get playbacks => _playbacks;

  // Not awaited by whoever starts it: a failure must reach the log, not the
  // zone.
  @override
  Future<void> start() async {
    try {
      await _service.start();
    } on Object catch (error, stackTrace) {
      _logger.w(
        'Home sharing did not start',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  @override
  Future<void> setSharing(bool enabled) => _service.setEnabled(enabled);

  @override
  Future<void> revoke(String id) => _service.revoke(id);

  @override
  Future<void> stopPlayback(String clientId) async =>
      _service.stopPlayback(clientId);

  @override
  Future<void> cancelPairing() => _service.cancelPairing();

  // A link the parser would not have let through is the Android bridge's
  // refusal: unavailable, and written to the log.
  @override
  Future<PairingOutcome> beginPairing(
    String host,
    int port,
    String secret,
    String name,
  ) async {
    try {
      return pairingOutcomeOf(
        await _service.beginPairing(
          host: host,
          port: port,
          secretHex: secret,
          name: name,
        ),
      );
    } on ArgumentError catch (error) {
      _logger.w('Pairing refused by the server', error: error);
      return PairingOutcome.unavailable;
    }
  }
}

/// The server's state as the settings show it. Available by construction:
/// the host exists only where the feature does.
LanSharing lanSharingOf(LanServeState state) => LanSharing(
  available: true,
  enabled: state.enabled,
  listening: state.listening,
  reason: switch (state.reason) {
    null => null,
    LanServePauseReason.off => LanSharingReason.off,
    LanServePauseReason.serviceStopped => LanSharingReason.serviceStopped,
    LanServePauseReason.noWifi => LanSharingReason.noWifi,
    LanServePauseReason.noIpv4 => LanSharingReason.noIpv4,
    LanServePauseReason.unknownNetwork => LanSharingReason.unknownNetwork,
    LanServePauseReason.bindFailed => LanSharingReason.bindFailed,
  },
  wifiPrefix: state.wifiPrefix,
  onKnownNetwork: state.onKnownNetwork,
  port: state.port,
  uploadLowered: state.uploadLowered,
);

List<LanClient> lanClientsOf(List<LanServedClient> clients) =>
    List.unmodifiable([
      for (final client in clients)
        LanClient(
          id: client.id,
          name: client.name,
          pairedAtMs: client.pairedAtMs,
        ),
    ]);

List<LanPlayback> lanPlaybacksOf(List<LanServedPlayback> playbacks) =>
    List.unmodifiable([
      for (final playback in playbacks)
        LanPlayback(
          clientId: playback.clientId,
          clientName: playback.clientName,
          fileName: playback.fileName,
        ),
    ]);

PairingOutcome pairingOutcomeOf(LanServePairingOutcome outcome) =>
    switch (outcome) {
      LanServePairingOutcome.paired => PairingOutcome.paired,
      LanServePairingOutcome.unavailable => PairingOutcome.unavailable,
      LanServePairingOutcome.sharingOff => PairingOutcome.sharingOff,
      LanServePairingOutcome.serviceStopped => PairingOutcome.serviceStopped,
      LanServePairingOutcome.bindFailed => PairingOutcome.bindFailed,
      LanServePairingOutcome.noWifi => PairingOutcome.noWifi,
      LanServePairingOutcome.noIpv4 => PairingOutcome.noIpv4,
      LanServePairingOutcome.notSameNetwork => PairingOutcome.notSameNetwork,
      LanServePairingOutcome.announceFailed => PairingOutcome.announceFailed,
      LanServePairingOutcome.expired => PairingOutcome.expired,
      LanServePairingOutcome.cancelled => PairingOutcome.cancelled,
    };

/// The plugin's front, as the server asks for it.
class TlsFrontPort implements LanServeFront {
  TlsFrontPort(this._front);

  final LanTlsFront _front;

  @override
  late final ObservableValue<LanFrontFacts> facts = _Mapped(
    _front.facts,
    (facts) => LanFrontFacts(
      held: facts.held,
      wifiUp: facts.wifiUp,
      address: facts.address,
      prefixLength: facts.prefixLength,
      gateway: facts.gateway,
      dnsServers: facts.dnsServers,
    ),
  );

  @override
  Future<LanFrontIdentity?> prepare() async {
    final info = await _front.prepare();
    if (info == null) return null;
    return LanFrontIdentity(
      fingerprint: info.fingerprint,
      dataDir: info.dataDir,
      incomingDir: info.incomingDir,
      deviceName: info.deviceName,
    );
  }

  @override
  Future<LanFrontOpenResult> open({
    required String address,
    required int port,
    required int relayPort,
    required String relaySecret,
    required bool advertise,
  }) async => switch (await _front.open(
    address: address,
    port: port,
    relayPort: relayPort,
    relaySecret: relaySecret,
    advertise: advertise,
  )) {
    LanTlsFrontOpen.listening => LanFrontOpenResult.listening,
    LanTlsFrontOpen.bindFailed => LanFrontOpenResult.bindFailed,
  };

  @override
  Future<void> close() => _front.close();

  @override
  void setStreaming(bool streaming) => _front.setStreaming(streaming);
}

/// amuled's limits through the app's own client (protocol, §5.5). A limit
/// that cannot be read is `null`, as the policy expects; a write that fails
/// is `false`, and the record stays for the next attempt.
class EngineBandwidth implements LanServeBandwidth {
  EngineBandwidth(this._repository);

  final P2pEngineRepository _repository;

  @override
  Future<LanBandwidthLimits?> read() async {
    try {
      final preferences = await _repository.fetchPreferences();
      return LanBandwidthLimits(
        down: preferences.maxDownloadKibps,
        up: preferences.maxUploadKibps,
      );
    } on AmuleException {
      return null;
    }
  }

  // The upload only, as on Android: the download is written back as it was
  // read just before, since amuleapi's write takes both.
  @override
  Future<bool> setUpload(int kibps) async {
    try {
      final preferences = await _repository.fetchPreferences();
      await _repository.updateBandwidthLimits(
        maxDownloadKibps: preferences.maxDownloadKibps,
        maxUploadKibps: kibps,
      );
      return true;
    } on AmuleException {
      return false;
    }
  }
}

/// amuled is on the networks: the only state in which the upload policy
/// acts (protocol, §5.5, `engineActive`).
class EngineRunning extends _Mapped<EngineLifecycle, bool> {
  EngineRunning(ValueListenable<EngineLifecycle> lifecycle)
    : super(lifecycle, (value) => value.phase == EngineRunPhase.running);
}

/// A Flutter listenable read as `amule_lan`'s: the package is pure Dart.
/// Notifies only when the mapped value changes.
class _Mapped<S, T> implements ObservableValue<T> {
  _Mapped(this._source, this._map);

  final ValueListenable<S> _source;
  final T Function(S value) _map;
  final Map<void Function(), VoidCallback> _wrapped = {};

  @override
  T get value => _map(_source.value);

  @override
  void addListener(void Function() listener) {
    var last = value;
    void onChange() {
      final next = value;
      if (next == last) return;
      last = next;
      listener();
    }

    _wrapped[listener] = onChange;
    _source.addListener(onChange);
  }

  @override
  void removeListener(void Function() listener) {
    final wrapped = _wrapped.remove(listener);
    if (wrapped != null) _source.removeListener(wrapped);
  }
}
