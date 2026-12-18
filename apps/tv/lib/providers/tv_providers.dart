import 'dart:async';

import 'package:amule_player/amule_player.dart';
import 'package:mulo_shared/models/paired_phones.dart';
import 'package:mulo_shared/services/phone_pairing_session.dart';
import 'package:mulo_shared/services/phone_playback_controller.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../models/tv_playback.dart';
import 'paired_phones_service.dart';
import 'phone_pairing_session_factory.dart';
import 'phone_playbacks.dart';

part 'tv_providers.g.dart';

/// The phones paired with this TV: `PairedPhonesService` owns them, here they
/// are mirrored.
@Riverpod(keepAlive: true)
class PairedPhonesNotifier extends _$PairedPhonesNotifier {
  @override
  PairedPhones build() {
    final source = ref.watch(pairedPhonesServiceProvider).phones;
    void sync() => state = source.value;
    source.addListener(sync);
    ref.onDispose(() => source.removeListener(sync));
    return source.value;
  }

  /// Reads the keychain again, with «Riprova».
  Future<void> reload() => ref.read(pairedPhonesServiceProvider).reload();

  /// «Dimentica»: the phone forgets it best effort, here it goes anyway.
  Future<void> forget(String pin) =>
      ref.read(pairedPhonesServiceProvider).forget(pin);
}

/// A paired phone's finished files, while its screen looks at them. Entering
/// reads them again: the phone may have finished other files, or changed
/// address.
@riverpod
class PhoneFilesController extends _$PhoneFilesController {
  @override
  Future<PhoneFilesResult> build(String pin) =>
      ref.watch(pairedPhonesServiceProvider).files(pin);

  /// «Riprova»: looks for the phone again.
  void retry() => ref.invalidateSelf();
}

/// A phone's pairing, while the QR screen looks at it.
///
/// It opens the listener in `build()`, like the phone app (CLAUDE.md,
/// *Riverpod*, the exceptions): the LAN listener must exist *only* while the
/// QR is on screen, and `autoDispose` closes it when the screen goes away.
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
/// exception, for the same reason — the loopback proxy and the player exist
/// only while someone is watching. If the app goes to the background
/// `PhonePlaybacks` closes them first, and here the state says so.
@riverpod
class PhonePlayback extends _$PhonePlayback {
  @override
  TvPlayback build(String pin, String fileId) {
    final playbacks = ref.watch(phonePlaybacksProvider);
    final controller = playbacks.open(pin, fileId);
    _controller = controller;
    TvPlayback current() => TvPlayback(
      controller.state.value,
      suspended: identical(playbacks.suspended.value, controller),
    );
    void sync() => state = current();
    controller.state.addListener(sync);
    playbacks.suspended.addListener(sync);
    ref.onDispose(() {
      controller.state.removeListener(sync);
      playbacks.suspended.removeListener(sync);
      unawaited(playbacks.release(controller));
    });
    return current();
  }

  late PhonePlaybackController _controller;

  /// This playback's player: the screen draws it.
  PreviewPlayerGateway get player => _controller.player;

  /// «Riprendi», after the background or a phone's «Interrompi»: a new
  /// playback, from the start.
  void reopen() => ref.invalidateSelf();
}
