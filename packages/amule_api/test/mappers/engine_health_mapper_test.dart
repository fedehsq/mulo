import 'package:amule_api/src/api/amule_dtos.dart';
import 'package:amule_api/src/mappers/engine_health_mapper.dart';
import 'package:amule_api/testing.dart';
import 'package:test/test.dart';

void main() {
  group('engine probe', () {
    test('ready only with the EC channel and the first snapshot', () {
      final ready = engineHealthFromDto(
        HealthResponseDto.fromJson(healthPayload()),
      );
      final warming = engineHealthFromDto(
        HealthResponseDto.fromJson(healthPayload(snapshotReady: false)),
      );

      expect(ready.isReady, isTrue);
      expect(warming.isReady, isFalse);
    });

    test('without `snapshot_ready` the EC channel decides', () {
      final health = engineHealthFromDto(
        HealthResponseDto.fromJson(const {
          'status': 'ok',
          'ec_connected': false,
        }),
      );

      expect(health.snapshotReady, isFalse);
      expect(health.isReady, isFalse);
    });
  });
}
