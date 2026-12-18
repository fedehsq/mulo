import 'paired_phone.dart';

/// Why a pairing failed, on the client's side.
enum PairingFailure {
  /// No interface with a private address, or none that can be bound: there
  /// is no link to show.
  noAddress,

  /// The phone refused the `claim` (`pairing_closed`,
  /// `pairing_proof_invalid`): someone may have got there first (§6.7).
  claimRejected,

  /// A different certificate answered at the announced address.
  wrongCertificate,

  /// The phone could not be reached for the `claim`.
  unreachable,

  /// The phone answered something that is not the protocol.
  badResponse,

  /// The phone gave the token, but this computer could not read or save it
  /// (the keychain denied, an unreadable entry). The phone is left with a
  /// pairing without a client, to be removed from its list.
  notSaved,
}

/// The state of `PairingListenerService`, for the QR screen.
sealed class PairingListenerState {
  const PairingListenerState();
}

/// Nothing open.
final class PairingIdle extends PairingListenerState {
  const PairingIdle();
}

/// Listening: [link] is what the QR shows.
final class PairingWaiting extends PairingListenerState {
  const PairingWaiting(this.link);

  final String link;
}

/// The announce arrived and was validated: asking [phoneName] for the token.
final class PairingClaiming extends PairingListenerState {
  const PairingClaiming(this.phoneName);

  final String phoneName;
}

/// Paired and saved.
final class PairingSucceeded extends PairingListenerState {
  const PairingSucceeded(this.phone);

  final PairedPhone phone;
}

/// Ended badly, because of [failure].
final class PairingFailed extends PairingListenerState {
  const PairingFailed(this.failure);

  final PairingFailure failure;
}

/// The 120 s passed without a valid announce. The screen gives the firewall
/// advice (§6.4).
final class PairingExpired extends PairingListenerState {
  const PairingExpired();
}
