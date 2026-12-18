import 'package:amule_api/src/models/engine_preferences.dart';
import 'package:test/test.dart';

void main() {
  test('each profile is recognised by the limits it writes', () {
    for (final preset in SpeedProfilePreset.values) {
      final limits = speedLimitsOf(preset);

      expect(
        speedProfileOf(
          maxDownloadKibps: limits.downKibps,
          maxUploadKibps: limits.upKibps,
        ),
        preset,
      );
    }
  });

  test('limits written from outside do not become a profile', () {
    // A download limit of 1000 KiB/s used to read as the balanced profile, and
    // one of 100 as the light one: whoever saw them believed they had chosen
    // them.
    for (final (down, up) in [(1000, 256), (100, 128), (0, 50), (2048, 0)]) {
      expect(
        speedProfileOf(maxDownloadKibps: down, maxUploadKibps: up),
        isNull,
        reason: '$down/$up',
      );
    }
  });
}
