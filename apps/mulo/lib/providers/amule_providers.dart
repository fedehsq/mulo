import 'dart:async';

import 'package:amule_api/amule_api.dart';
import 'package:amule_engine/models.dart';
import 'package:amule_lan/amule_lan.dart';
import 'package:amule_player/amule_player.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:mulo_shared/models/paired_phones.dart';
import 'package:mulo_shared/models/phone_playback_state.dart';
import 'package:mulo_shared/services/paired_phones_service.dart';
import 'package:mulo_shared/services/phone_pairing_session.dart';
import 'package:mulo_shared/services/phone_playback_controller.dart';

import '../models/pairing_offer_facts.dart';
import '../models/search_groups.dart';
import '../services/preview_controller.dart';
import '../services/search_grouping.dart';
import '../services/season_downloads.dart';
import 'engine_gateway.dart';
import 'engine_sync_service.dart';
import 'paired_phones_service.dart';
import 'pairing_offer_service.dart';
import 'phone_pairing_session_factory.dart';
import 'phone_playback_factory.dart';
import 'preview_controller_factory.dart';
import 'preview_service.dart';
import 'search_service.dart';

part 'amule_providers.g.dart';

/// Repository to query and command the local `amuleapi` daemon.
///
/// Stub: the instance is built by `bootstrap.dart`, because the services on top
/// of it are born before the first frame and there must stay one instance.
/// Typed on the interface, like the services: a screen is tested with the fake
/// repository.
@Riverpod(keepAlive: true)
P2pEngineRepository amuleRepository(Ref ref) =>
    throw UnimplementedError('overridden in bootstrap.dart');

/// State of the eD2k and Kad networks: `EngineSyncService` owns it, here it is
/// mirrored.
@Riverpod(keepAlive: true)
class EngineStatusNotifier extends _$EngineStatusNotifier {
  @override
  SyncedValue<EngineStatus> build() {
    final source = ref.watch(engineSyncServiceProvider).status;
    void sync() => state = source.value;
    source.addListener(sync);
    ref.onDispose(() => source.removeListener(sync));
    return source.value;
  }

  /// Re-reads the status and the results of the active search, together.
  Future<void> refreshDetails() =>
      ref.read(engineSyncServiceProvider).refreshDetails();

  /// Asks to reconnect the networks that are down. A failure reaches the
  /// caller, which is who must tell the user.
  Future<ReconnectOutcome> reconnect() =>
      ref.read(engineSyncServiceProvider).reconnectNetworks();

  /// Starts Kad from a known node. The outcome shows in Kad's state, later:
  /// the daemon confirms it sent the request, not that the node answers.
  Future<void> bootstrapKad(String ip, int port) =>
      ref.read(amuleRepositoryProvider).bootstrapKad(ip, port);

  /// Downloads a `nodes.dat` from [url]; once downloaded amuled restarts Kad.
  Future<void> updateKadNodes(String url) =>
      ref.read(amuleRepositoryProvider).updateKadNodes(url);
}

/// Where the engine stands as seen from the side that starts it: the gateway
/// owns it, here it is mirrored.
@Riverpod(keepAlive: true)
class EngineLifecycleNotifier extends _$EngineLifecycleNotifier {
  @override
  EngineLifecycle build() {
    final source = ref.watch(engineGatewayProvider).lifecycle;
    void sync() => state = source.value;
    source.addListener(sync);
    ref.onDispose(() => source.removeListener(sync));
    return source.value;
  }

  /// Restarts the stopped or given-up engine, and revokes the user's stop.
  Future<void> restart() => ref.read(engineGatewayProvider).startEngine();

  /// Stops the engine until someone taps «Riavvia».
  Future<void> stop() => ref.read(engineGatewayProvider).stopEngine();

  Future<void> answerNotificationOffer({required bool accepted}) {
    final gateway = ref.read(engineGatewayProvider);
    return accepted
        ? gateway.requestNotificationPermission()
        : gateway.declineNotificationPermission();
  }

  Future<void> openNotificationSettings() =>
      ref.read(engineGatewayProvider).openNotificationSettings();

  /// The switch moves when the native side confirms: it is the one that
  /// decides and keeps the value. False if it refused: whoever touched it says so.
  Future<bool> setWifiOnly(bool wifiOnly) =>
      ref.read(engineGatewayProvider).setWifiOnly(wifiOnly);

  /// The background keep-alive's switch, like [setWifiOnly].
  Future<bool> setBackgroundKeepAlive(bool enabled) =>
      ref.read(engineGatewayProvider).setBackgroundKeepAlive(enabled);
}

/// The copies in the public folder: the gateway owns them, here they are mirrored.
@Riverpod(keepAlive: true)
class FileExportsNotifier extends _$FileExportsNotifier {
  @override
  FileExports build() {
    final source = ref.watch(engineGatewayProvider).exports;
    void sync() => state = source.value;
    source.addListener(sync);
    ref.onDispose(() => source.removeListener(sync));
    return source.value;
  }

  Future<OpenFileResult> open(DownloadItem item) =>
      ref.read(engineGatewayProvider).openExport(item.name, item.sizeBytes);

  /// Desktop only ([FileExports.inPlace]): the file in the file manager.
  Future<OpenFileResult> showInFolder(DownloadItem item) =>
      ref.read(engineGatewayProvider).showInFolder(item.name, item.sizeBytes);

  /// Desktop only ([FileExports.inPlace]), before asking for confirmation:
  /// there it costs a stat, and without a copy the question is another one
  /// («I delete the file»). On Android it compares the bytes, and whoever
  /// removes the file already does that.
  Future<ExportCheck> checkCopy(DownloadItem item) => ref
      .read(engineGatewayProvider)
      .confirmExported(item.name, item.sizeBytes);
}

/// Where the copies go: the gateway owns it, here it is mirrored.
@Riverpod(keepAlive: true)
class SaveFolderNotifier extends _$SaveFolderNotifier {
  @override
  SaveFolder build() {
    final source = ref.watch(engineGatewayProvider).saveFolder;
    void sync() => state = source.value;
    source.addListener(sync);
    ref.onDispose(() => source.removeListener(sync));
    return source.value;
  }

  /// False if the chosen folder could not be used: whoever chose it says so.
  Future<bool> choose() => ref.read(engineGatewayProvider).chooseSaveFolder();

  Future<void> reset() => ref.read(engineGatewayProvider).resetSaveFolder();
}

/// The phone's home sharing: the gateway owns it, here it is mirrored. Where it
/// does not exist it is `available: false`, and the UI does not show it.
@Riverpod(keepAlive: true)
class LanSharingNotifier extends _$LanSharingNotifier {
  @override
  LanSharing build() {
    final source = ref.watch(engineGatewayProvider).lanSharing;
    void sync() => state = source.value;
    source.addListener(sync);
    ref.onDispose(() => source.removeListener(sync));
    return source.value;
  }

  /// The switch moves when the native side confirms: the real state comes
  /// from the gateway, not from here.
  Future<void> setEnabled(bool enabled) =>
      ref.read(engineGatewayProvider).setLanSharing(enabled);

  /// Opens the system camera for the computer's QR. The outcome matters only
  /// to whoever tapped the button: it is nobody's state.
  Future<PairingCameraResult> openPairingCamera() =>
      ref.read(engineGatewayProvider).openPairingCamera();
}

/// The devices paired with the phone: the gateway owns them, here they are
/// mirrored.
@Riverpod(keepAlive: true)
class LanClientsNotifier extends _$LanClientsNotifier {
  @override
  List<LanClient> build() {
    final source = ref.watch(engineGatewayProvider).lanClients;
    void sync() => state = source.value;
    source.addListener(sync);
    ref.onDispose(() => source.removeListener(sync));
    return source.value;
  }

  /// Removes the device: its token stops being valid. The new list comes from
  /// the gateway.
  Future<void> revoke(String id) =>
      ref.read(engineGatewayProvider).revokeLanClient(id);
}

/// Who is playing a file of the phone: the gateway owns it, here it is
/// mirrored. Where the phone does not serve it stays empty.
@Riverpod(keepAlive: true)
class LanPlaybacksNotifier extends _$LanPlaybacksNotifier {
  @override
  List<LanPlayback> build() {
    final source = ref.watch(engineGatewayProvider).lanPlaybacks;
    void sync() => state = source.value;
    source.addListener(sync);
    ref.onDispose(() => source.removeListener(sync));
    return source.value;
  }

  /// «Interrompi»: the device stays paired. The new list comes from the
  /// gateway.
  Future<void> stop(String clientId) =>
      ref.read(engineGatewayProvider).stopLanPlayback(clientId);
}

/// The pairing offer that arrived with the QR: `PairingOfferService` owns it,
/// here it is mirrored.
@Riverpod(keepAlive: true)
class PairingOfferNotifier extends _$PairingOfferNotifier {
  @override
  PairingOfferState build() {
    final source = ref.watch(pairingOfferServiceProvider).state;
    void sync() => state = source.value;
    source.addListener(sync);
    ref.onDispose(() => source.removeListener(sync));
    return source.value;
  }

  /// «Abbina»: announces the phone to the computer of [offer], at the address
  /// [host] the decision chose. It does not throw: every outcome is a
  /// [PairingOutcome], and the screen that asked for it says so.
  Future<PairingOutcome> pair(PairingOffer offer, String host) => ref
      .read(engineGatewayProvider)
      .beginPairing(host, offer.port, offer.secret, offer.name);

  /// «Annulla», or the screen left: the offer goes away, and the pairing in
  /// progress is cancelled.
  void dismiss() => ref.read(pairingOfferServiceProvider).dismiss();
}

/// What the confirmation shows for the current offer, with the current
/// sharing: decided again at every change of either (sharing turned on from
/// here, the Wi-Fi arriving).
@riverpod
PairingOfferDecision pairingOfferDecision(Ref ref) => decidePairingOffer(
  ref.watch(pairingOfferProvider).offer,
  pairingOfferFactsOf(ref.watch(lanSharingProvider)),
);

/// This device acts as a home sharing client: «Sul telefono» is shown.
/// `bootstrap()` decides, by building the service or not.
@Riverpod(keepAlive: true)
bool phoneClientAvailable(Ref ref) =>
    ref.watch(pairedPhonesServiceProvider) != null;

// The service, where «Sul telefono» exists: whoever asks for it elsewhere is a
// mistake of whoever showed it.
PairedPhonesService _pairedPhones(Ref ref) =>
    ref.watch(pairedPhonesServiceProvider) ??
    (throw StateError('no home sharing client'));

/// The phones paired with this computer: `PairedPhonesService` owns them, here
/// they are mirrored.
@Riverpod(keepAlive: true)
class PairedPhonesNotifier extends _$PairedPhonesNotifier {
  @override
  PairedPhones build() {
    final source = _pairedPhones(ref).phones;
    void sync() => state = source.value;
    source.addListener(sync);
    ref.onDispose(() => source.removeListener(sync));
    return source.value;
  }

  /// Re-reads from the keychain: after a denied access, with «Riprova».
  Future<void> reload() => _pairedPhones(ref).reload();

  /// «Dimentica»: the phone forgets it as best it can, here it disappears anyway.
  Future<void> forget(String pin) => _pairedPhones(ref).forget(pin);
}

/// The finished files of a paired phone, while its screen looks at them.
/// Whoever enters re-reads them: the phone may have finished other files, or
/// changed address.
@riverpod
class PhoneFilesController extends _$PhoneFilesController {
  @override
  Future<PhoneFilesResult> build(String pin) => _pairedPhones(ref).files(pin);

  /// «Riprova»: looks for the phone again, with the previous outcome on screen.
  void retry() => ref.invalidateSelf();
}

/// A phone's pairing, while the QR screen looks at it.
///
/// The second exception, after [Preview], to opening something in `build()`
/// (docs/plans/home_streaming_protocol.md, §13): the listener on the LAN must
/// exist *only* while the QR is on screen, and `autoDispose` closes it when the
/// screen goes. Before the screen there is nothing to listen to.
@riverpod
class PhonePairing extends _$PhonePairing {
  @override
  PhonePairingState build() {
    final session = ref.watch(phonePairingSessionFactoryProvider)();
    _session = session;
    void sync() => state = session.state.value;
    session.state.addListener(sync);
    ref.onDispose(() {
      session.state.removeListener(sync);
      unawaited(session.dispose());
    });
    unawaited(session.open());
    return session.state.value;
  }

  late PhonePairingSession _session;

  /// «Mostra un nuovo codice», after an expiry or a failure.
  Future<void> showNewCode() => _session.open();
}

/// A phone's file in the player, while its screen looks at it: the same
/// exception as [Preview], for the same reason — the loopback proxy and the
/// player exist only while someone is watching.
@riverpod
class PhonePlayback extends _$PhonePlayback {
  @override
  PhonePlaybackState build(String pin, String fileId) {
    final controller = ref.watch(phonePlaybackFactoryProvider)(pin, fileId);
    _controller = controller;
    void sync() => state = controller.state.value;
    controller.state.addListener(sync);
    ref.onDispose(() {
      controller.state.removeListener(sync);
      unawaited(controller.dispose());
    });
    return controller.state.value;
  }

  late PhonePlaybackController _controller;

  /// The player of this playback: the screen draws it.
  PreviewPlayerGateway get player => _controller.player;
}

/// The engine answers, and the daemon behind `amuleapi` is attached: with
/// `ec_connected:false` `/status` answers and little else (`503`). A boolean of
/// its own so that whoever depends on it rebuilds only on a change, not at
/// every speed update.
@Riverpod(keepAlive: true)
bool engineReachable(Ref ref) =>
    ref.watch(engineStatusProvider).valueOrNull?.ecConnected ?? false;

/// The search in progress: [SearchService] owns it, here it is mirrored.
@Riverpod(keepAlive: true)
class SearchController extends _$SearchController {
  @override
  SearchState build() {
    final source = ref.watch(searchServiceProvider).state;
    void sync() => state = source.value;
    source.addListener(sync);
    ref.onDispose(() => source.removeListener(sync));
    return source.value;
  }

  /// Starts a new search. The outcome is read from the state.
  Future<void> submitSearch(
    String query, {
    SearchScope scope = SearchScope.global,
    SearchFileType fileType = SearchFileType.any,
  }) {
    return ref
        .read(searchServiceProvider)
        .submit(
          SearchRequest(query: query.trim(), scope: scope, fileType: fileType),
        );
  }

  /// Relaunches the search that failed or that the engine closed.
  Future<void> retry() => ref.read(searchServiceProvider).retry();

  /// Downloads a result, then re-reads the search. Throws if the file does not
  /// fit or if the engine refuses it.
  Future<void> download(SearchResultItem item) =>
      ref.read(engineSyncServiceProvider).downloadSearchResult(item);

  /// Downloads a season's episodes together, then re-reads the search.
  /// Throws if they do not all fit; an engine refusal on some is told by the
  /// outcome.
  Future<SearchDownloadsOutcome> downloadSeason(List<SearchResultItem> items) =>
      ref.read(engineSyncServiceProvider).startSearchDownloads(items);

  /// The space missing for a season's episodes, before asking for
  /// confirmation; `null` if they fit or if it is not known.
  Future<int?> missingSpaceForSeason(List<SearchResultItem> items) =>
      ref.read(engineSyncServiceProvider).missingSpaceForResults(items);
}

/// The results of the search shown, gathered into series
/// (docs/plans/series_grouping.md): empty until there are some.
///
/// Derived here and not in the tab, so grouping happens once per read of the
/// search and not at every rebuild of the tab. From the results already past
/// the anti-fake filter: a suspicious file does not become an episode.
@Riverpod(keepAlive: true)
List<SearchEntry> searchEntries(Ref ref) =>
    switch (ref.watch(searchControllerProvider)) {
      SearchShowing(:final session) => groupSearchResults(
        session.results,
        query: session.query,
      ),
      _ => const [],
    };

/// The files «Scarica N episodi» would start for season [season] of series
/// [seriesKey] (`null`: the episodes without a season); empty if nothing is
/// left to download or if the series is no longer among the results.
///
/// By key and number, not by [SeasonGroup]: the series is rebuilt at every
/// read of the search, and the season is found again from here. It also
/// follows the downloads and the requested ones, like each episode's button.
@riverpod
List<SearchResultItem> seasonDownloads(Ref ref, String seriesKey, int? season) {
  final group = ref
      .watch(searchEntriesProvider)
      .whereType<SeriesGroup>()
      .where((series) => series.key == seriesKey)
      .firstOrNull
      ?.seasons
      .where((candidate) => candidate.season == season)
      .firstOrNull;
  if (group == null) return const [];
  return seasonDownloadsOf(
    group,
    ref.watch(downloadsControllerProvider).valueOrNull,
    ref.watch(requestedDownloadsProvider),
  );
}

/// The hashes of the downloads that can already be previewed.
@Riverpod(keepAlive: true)
class PreviewableDownloads extends _$PreviewableDownloads {
  @override
  Set<String> build() {
    final source = ref.watch(previewServiceProvider).previewable;
    void sync() => state = source.value;
    source.addListener(sync);
    ref.onDispose(() => source.removeListener(sync));
    return source.value;
  }
}

/// A download's preview, while the screen looks at it.
///
/// Here, and not in `bootstrap()`, the session is born: it is the one thing
/// that must exist *only* while someone is watching — the loopback server
/// listens and the engine is re-read every two seconds while the screen is
/// open, and `autoDispose` closes them when it goes. It is not listening to an
/// external source that the laziness of `build()` would lose (CLAUDE.md,
/// *External Event Sources*): before the screen there is nothing to listen to.
/// What to do and in which order is decided by `PreviewController`, not by
/// this notifier.
@riverpod
class Preview extends _$Preview {
  @override
  PreviewState build(String hash) {
    final controller = ref.watch(previewControllerFactoryProvider)(hash);
    _controller = controller;
    void sync() => state = controller.state.value;
    controller.state.addListener(sync);
    ref.onDispose(() {
      controller.state.removeListener(sync);
      unawaited(controller.dispose());
    });
    return controller.state.value;
  }

  late PreviewController _controller;

  /// The player of this preview: the screen draws it.
  PreviewPlayerGateway get player => _controller.player;

  /// Resumes the preview suspended while the app was in the background.
  void resume() => _controller.resume();
}

/// The hashes the engine accepted that are not among the downloads yet.
@Riverpod(keepAlive: true)
class RequestedDownloads extends _$RequestedDownloads {
  @override
  Set<String> build() {
    final source = ref.watch(engineSyncServiceProvider).requestedDownloads;
    void sync() => state = source.value;
    source.addListener(sync);
    ref.onDispose(() => source.removeListener(sync));
    return source.value;
  }
}

/// The returns to the foreground that re-read (not those with the engine held
/// stopped, nor after the service's dispose): `EngineSyncService` counts them,
/// here they are mirrored. For whoever holds a value the stream does not update.
@Riverpod(keepAlive: true)
class EngineResumes extends _$EngineResumes {
  @override
  int build() {
    final source = ref.watch(engineSyncServiceProvider).resumes;
    void sync() => state = source.value;
    source.addListener(sync);
    ref.onDispose(() => source.removeListener(sync));
    return source.value;
  }
}

/// The list of active and completed downloads: `EngineSyncService` owns it,
/// here it is mirrored.
@Riverpod(keepAlive: true)
class DownloadsController extends _$DownloadsController {
  @override
  SyncedValue<List<DownloadItem>> build() {
    final source = ref.watch(engineSyncServiceProvider).downloads;
    void sync() => state = source.value;
    source.addListener(sync);
    ref.onDispose(() => source.removeListener(sync));
    return source.value;
  }

  /// Re-reads the list of downloads from the daemon.
  Future<void> refresh() =>
      ref.read(engineSyncServiceProvider).refreshDownloads();

  /// Starts the download from an `ed2k://` or `magnet:` link.
  Future<void> startFromLink(String link) =>
      ref.read(engineSyncServiceProvider).startLinkDownload(link);

  /// Toggles pause and resume of a transfer.
  Future<void> togglePause(DownloadItem item) =>
      ref.read(engineSyncServiceProvider).togglePause(item);

  /// Cancels a download in progress or removes a completed one from the list.
  /// For a shared completed one it deletes the original, only if the public
  /// copy is there, or with [deletesOnlyCopy] if the person accepted it is not.
  Future<void> removeDownload(
    DownloadItem item, {
    bool deletesOnlyCopy = false,
  }) => ref
      .read(engineSyncServiceProvider)
      .removeDownload(item, deletesOnlyCopy: deletesOnlyCopy);
}

/// The list of eD2k servers amuled knows, for the technical details.
///
/// It lives as long as the screen that looks at it: whoever enters re-reads it
/// from scratch, and every write below invalidates it after writing.
/// Writes throw instead of ending up in the state: whoever asked for them says so.
@riverpod
class ServerListController extends _$ServerListController {
  @override
  Future<List<Ed2kServer>> build() {
    // Deliberate dependency, as for the settings: re-reads the list when the
    // engine is ready again after a failed read.
    ref.watch(engineReachableProvider);
    return ref.watch(amuleRepositoryProvider).listServers();
  }

  /// Re-reads the list; the previous one stays on screen until the new one
  /// arrives.
  ///
  /// After a write the screen may already be closed, and the list disposed
  /// with it: then there is nothing to re-read.
  void refresh() {
    if (ref.mounted) ref.invalidateSelf();
  }

  /// Asks amuled to leave the current server and connect to this one.
  Future<void> connect(Ed2kServer server) async {
    await ref.read(amuleRepositoryProvider).connectToServer(server.ecid);
    refresh();
  }

  Future<void> remove(Ed2kServer server) async {
    await ref.read(amuleRepositoryProvider).removeServer(server.ecid);
    refresh();
  }

  /// Adds a `host:port` server; it shows up at the re-read.
  Future<void> add({required String address, String? name}) async {
    await ref
        .read(amuleRepositoryProvider)
        .addServer(address: address, name: name);
    refresh();
  }

  /// Merges into the list a `server.met` downloaded from [url]. The download
  /// is asynchronous: the new servers show up at a later re-read.
  Future<void> updateFromUrl(String url) async {
    await ref.read(amuleRepositoryProvider).updateServerList(url);
    refresh();
  }
}

/// Reads and updates the P2P engine's settings (`/api/v1/preferences`).
///
/// Writes throw instead of ending up in the state: a failed save does not
/// make the settings already shown unreadable.
@riverpod
class EnginePreferencesController extends _$EnginePreferencesController {
  @override
  Future<EnginePreferences> build() {
    // Deliberate dependency, not a leftover: it is what re-reads the settings
    // when the engine is ready again after a failed read.
    ref.watch(engineReachableProvider);
    // On returning to the foreground they are re-read silently, with the
    // previous values on screen: the preferences do not come from the stream,
    // and amuleapi's web interface may have changed them meanwhile. A `listen`
    // and not a `watch`: with the engine unreachable nothing is read, and when
    // it comes back the dependency above takes care of it.
    ref.listen(engineResumesProvider, (_, _) {
      if (ref.read(engineReachableProvider)) ref.invalidateSelf();
    });
    return ref.watch(amuleRepositoryProvider).fetchPreferences();
  }

  /// Re-reads the settings: after an error, or when entering the tab.
  void retry() => ref.invalidateSelf();

  /// Updates the download and upload bandwidth limits (`0` = unlimited).
  Future<void> _updateBandwidthLimits({
    required int maxDownloadKibps,
    required int maxUploadKibps,
  }) async {
    final next = await ref
        .read(amuleRepositoryProvider)
        .updateBandwidthLimits(
          maxDownloadKibps: maxDownloadKibps,
          maxUploadKibps: maxUploadKibps,
        );
    if (!ref.mounted) return;
    state = AsyncData(next);
  }

  /// Turns the stop below the free-space threshold on or off. The switch moves
  /// at once, and goes back where it was if the engine refuses: the error
  /// reaches the caller, which says so.
  Future<void> setStopsOnLowDiskSpace(bool stops) async {
    // Inside an error too: the tab shows the previous value, really read, and
    // a switch on screen that does nothing would be worse.
    final previous = state.value;
    if (previous == null) return;
    final optimistic = previous.withStopsOnLowDiskSpace(stops);
    state = AsyncData(optimistic);
    try {
      final next = await ref
          .read(amuleRepositoryProvider)
          .setStopOnLowDiskSpace(stops);
      if (!ref.mounted) return;
      state = AsyncData(next);
    } catch (_) {
      // Only if the optimistic value is still on screen: a re-read that
      // arrived during the PATCH is fresher than `previous`, and putting it
      // back would cover it.
      if (ref.mounted && identical(state.value, optimistic)) {
        state = AsyncData(previous);
      }
      rethrow;
    }
  }

  /// Applies one of the 3 simple speed profiles.
  Future<void> selectSpeedProfile(SpeedProfilePreset preset) {
    final limits = speedLimitsOf(preset);
    return _updateBandwidthLimits(
      maxDownloadKibps: limits.downKibps,
      maxUploadKibps: limits.upKibps,
    );
  }
}
