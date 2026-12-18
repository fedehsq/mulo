/// A preset speed profile, as a settings screen offers it.
enum SpeedProfilePreset {
  /// No bandwidth limit (`maxDownloadKibps = 0`, `maxUploadKibps = 0`).
  maximum,

  /// Balanced bandwidth, so the connection is not saturated while streaming or
  /// gaming.
  balanced,

  /// A low limit, always: it does not look at the time of day.
  night,
}

/// The limits, in KiB/s, that [preset] writes into the engine (`0` =
/// unlimited).
({int downKibps, int upKibps}) speedLimitsOf(SpeedProfilePreset preset) =>
    switch (preset) {
      SpeedProfilePreset.maximum => (downKibps: 0, upKibps: 0),
      SpeedProfilePreset.balanced => (downKibps: 2048, upKibps: 256),
      SpeedProfilePreset.night => (downKibps: 512, upKibps: 128),
    };

/// The profile whose limits are exactly these; `null` if there is none.
///
/// Exact equality only, upload included: the limits can also be written from
/// outside (`amuleapi`'s web interface, another app), and a 1000 KiB/s limit
/// shown as the balanced profile would make one believe that selecting it
/// changes nothing.
SpeedProfilePreset? speedProfileOf({
  required int maxDownloadKibps,
  required int maxUploadKibps,
}) {
  for (final preset in SpeedProfilePreset.values) {
    final limits = speedLimitsOf(preset);
    if (limits.downKibps == maxDownloadKibps &&
        limits.upKibps == maxUploadKibps) {
      return preset;
    }
  }
  return null;
}

/// The main settings of the P2P engine (`amuleapi` `/api/v1/preferences`).
class EnginePreferences {
  const EnginePreferences({
    required this.tcpPort,
    required this.udpPort,
    required this.maxDownloadKibps,
    required this.maxUploadKibps,
    required this.incomingPath,
    required this.tempPath,
    required this.obfuscationEnabled,
    required this.minFreeSpaceMib,
    required this.stopsOnLowDiskSpace,
  });

  final int tcpPort;
  final int udpPort;

  /// Maximum download rate in KiB/s (`0` = unlimited).
  final int maxDownloadKibps;

  /// Maximum upload rate in KiB/s (`0` = unlimited).
  final int maxUploadKibps;

  final String incomingPath;
  final String tempPath;
  final bool obfuscationEnabled;

  /// The minimum free space to keep, as the daemon reports it: in MiB.
  ///
  /// Whoever starts the engine sets it: here it is only read, so it can be
  /// named.
  final int minFreeSpaceMib;

  /// The daemon really stops at the threshold: without it, naming the
  /// threshold would be false. Turned on and off from the settings.
  final bool stopsOnLowDiskSpace;

  /// The same settings with the stop at the threshold changed: the value shown
  /// while the engine is still writing it.
  EnginePreferences withStopsOnLowDiskSpace(bool stops) => EnginePreferences(
    tcpPort: tcpPort,
    udpPort: udpPort,
    maxDownloadKibps: maxDownloadKibps,
    maxUploadKibps: maxUploadKibps,
    incomingPath: incomingPath,
    tempPath: tempPath,
    obfuscationEnabled: obfuscationEnabled,
    minFreeSpaceMib: minFreeSpaceMib,
    stopsOnLowDiskSpace: stops,
  );

  /// The speed profile matching the current limits; `null` if they are custom
  /// limits. See [speedProfileOf].
  SpeedProfilePreset? get speedProfile => speedProfileOf(
    maxDownloadKibps: maxDownloadKibps,
    maxUploadKibps: maxUploadKibps,
  );
}
