import 'pairing_offer.dart';

/// Where the pairing offer that reached the phone stands.
enum PairingOfferStatus {
  /// No link received, or the offer was dropped.
  none,

  /// The link was rejected by the grammar.
  invalid,

  /// A valid offer, within its 120 s.
  active,

  /// The 120 s have passed.
  expired,
}

/// The state `PairingOfferService` exposes to the confirmation screen.
class PairingOfferState {
  const PairingOfferState(this.status, {this.offer});

  static const none = PairingOfferState(PairingOfferStatus.none);

  final PairingOfferStatus status;

  /// The offer, with [PairingOfferStatus.active] and [PairingOfferStatus.expired].
  final PairingOffer? offer;
}
