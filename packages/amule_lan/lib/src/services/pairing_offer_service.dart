import 'dart:async';

import '../models/pairing_offer.dart';
import '../models/pairing_offer_state.dart';
import '../observable_value.dart';

/// How long an offer that reached the phone stays valid (protocol, §6.2).
const Duration pairingOfferLifetime = Duration(seconds: 120);

/// Holds the pairing offer that reached the phone, and its clock.
///
/// Phone side. The link can arrive at any time, so the service lives from
/// `bootstrap()`; the `/pair` redirect hands it the offer and moves to the
/// confirmation screen, so the secret stays out of the router's location and
/// the history.
class PairingOfferService {
  PairingOfferService({
    required this._cancelPairing,
    Timer Function(Duration duration, void Function() callback)? timer,
  }) : _createTimer = timer ?? Timer.new;

  final Future<void> Function() _cancelPairing;
  final Timer Function(Duration, void Function()) _createTimer;
  final MutableObservableValue<PairingOfferState> _state =
      MutableObservableValue(PairingOfferState.none);
  Timer? _expiry;

  ObservableValue<PairingOfferState> get state => _state;

  /// A link delivered by the platform; [offer] is `null` if the grammar
  /// rejected it.
  ///
  /// Idempotent per secret: the same `S` again (the camera firing twice) does
  /// not restart the clock nor cancel a pairing in progress. A different `S`
  /// replaces the offer and cancels the previous one, with its
  /// `beginPairing`. A rejected link is ignored while an offer is active
  /// (§6.3): otherwise any page, firing any link, would cancel the person's
  /// pairing.
  void receive(PairingOffer? offer) {
    final current = _state.value.offer;
    if (offer != null && current != null && offer.secret == current.secret) {
      return;
    }
    if (offer == null && _state.value.status == PairingOfferStatus.active) {
      return;
    }
    _leave();
    if (offer == null) {
      _state.value = const PairingOfferState(PairingOfferStatus.invalid);
      return;
    }
    _state.value = PairingOfferState(PairingOfferStatus.active, offer: offer);
    _expiry = _createTimer(pairingOfferLifetime, () {
      _expiry = null;
      _cancel();
      _state.value = PairingOfferState(
        PairingOfferStatus.expired,
        offer: offer,
      );
    });
  }

  /// Cancelled, or the screen left: the offer goes and the pairing in progress
  /// is cancelled.
  void dismiss() {
    _leave();
    _state.value = PairingOfferState.none;
  }

  void dispose() {
    _expiry?.cancel();
    _expiry = null;
    _state.dispose();
  }

  void _leave() {
    _expiry?.cancel();
    _expiry = null;
    if (_state.value.status == PairingOfferStatus.active) _cancel();
  }

  void _cancel() => unawaited(_cancelPairing());
}
