/// Why the phone is not sharing right now.
enum LanSharingReason {
  /// The person turned it off.
  off,

  /// The foreground service is not there (yet): sharing is starting, or the
  /// system did not let it start in the background.
  serviceStopped,
  noWifi,
  noIpv4,

  /// This Wi-Fi is not one where a pairing completed.
  unknownNetwork,

  /// The port is taken by another app.
  bindFailed,
}

/// The phone's home sharing: the finished files, served to the paired devices
/// on the local network. The service keeps it going even without Dart.
class LanSharing {
  const LanSharing({
    required this.available,
    required this.enabled,
    required this.listening,
    this.reason,
    this.wifiPrefix,
    this.onKnownNetwork = false,
    this.port,
    this.uploadLowered = false,
  });

  /// Where the feature does not exist: the desktop, or an app that does not configure it.
  const LanSharing.unavailable()
    : this(available: false, enabled: false, listening: false);

  /// The UI shows it only if it exists, like `SaveFolder.canChoose`: by
  /// capability, never by platform.
  final bool available;

  /// The person's choice.
  final bool enabled;

  /// The server is listening, now.
  final bool listening;

  /// Why it is not listening; null while it listens.
  final LanSharingReason? reason;

  /// The Wi-Fi's network, `"a.b.c.d/n"` with the host bits zeroed; null
  /// without a Wi-Fi with IPv4.
  final String? wifiPrefix;

  final bool onKnownNetwork;

  /// The server's port, the one the app configured.
  final int? port;

  /// amuled's upload is lowered while a device is playing: the speed profile
  /// in force is none of the usual ones.
  final bool uploadLowered;
}

/// A paired device, as the phone keeps it: the token is not there.
class LanClient {
  const LanClient({
    required this.id,
    required this.name,
    required this.pairedAtMs,
  });

  final String id;

  /// The name the device gave itself: names are not unique, the date tells
  /// them apart.
  final String name;
  final int pairedAtMs;
}

/// A paired device playing one of the phone's files. The two names are the
/// device's and the file's own: they are not translated.
class LanPlayback {
  const LanPlayback({
    required this.clientId,
    required this.clientName,
    required this.fileName,
  });

  /// What stopping the playback stops: all of this device's streams.
  final String clientId;
  final String clientName;
  final String fileName;
}

/// How a pairing requested by the phone ended.
enum PairingOutcome {
  paired,
  unavailable,
  sharingOff,
  serviceStopped,
  bindFailed,
  noWifi,
  noIpv4,
  notSameNetwork,

  /// The computer did not answer the announce, or refused it: often its
  /// firewall.
  announceFailed,
  expired,
  cancelled,
}

/// How opening the camera for the QR code went.
enum PairingCameraResult {
  opened,

  /// No camera app, or nowhere to open it from: the person opens it
  /// themselves.
  noApp,
}
