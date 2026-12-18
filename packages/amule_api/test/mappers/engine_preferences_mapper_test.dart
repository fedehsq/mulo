import 'package:amule_api/src/api/amule_dtos.dart';
import 'package:amule_api/src/mappers/engine_preferences_mapper.dart';
import 'package:amule_api/testing.dart';
import 'package:test/test.dart';

void main() {
  group('preferences', () {
    test('the threshold is read from `files`, in MiB', () {
      final prefs = enginePreferencesFromDto(
        PreferencesResponseDto.fromJson(
          preferencesPayload(minFreeSpaceMebibytes: 5120),
        ),
      );

      expect(prefs.minFreeSpaceMib, 5120);
      expect(prefs.stopsOnLowDiskSpace, isTrue);
    });

    test(
      'the daemon\'s initial value stays 1 MiB, it does not become 5 GB',
      () {
        final prefs = enginePreferencesFromDto(
          PreferencesResponseDto.fromJson(preferencesPayload()),
        );

        expect(prefs.minFreeSpaceMib, 1);
      },
    );
  });
}
