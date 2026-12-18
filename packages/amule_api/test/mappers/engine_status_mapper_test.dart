import 'package:amule_api/src/api/amule_dtos.dart';
import 'package:amule_api/src/mappers/engine_status_mapper.dart';
import 'package:amule_api/src/models/engine_status.dart';
import 'package:amule_api/testing.dart';
import 'package:test/test.dart';

void main() {
  group('network counters', () {
    EngineStatus mapped(Map<String, dynamic> payload) =>
        engineStatusFromDto(StatusResponseDto.fromJson(payload));

    test('are read from `ed2k.network` and `kad.network`', () {
      final status = mapped(statusPayload());

      expect(status.ed2k.users, 312000);
      expect(status.ed2k.files, 75000000);
      expect(status.kad.users, 5400000);
      expect(status.kad.files, 1400000000);
      expect(status.totalUsers, 5712000);
      expect(status.totalFiles, 1475000000);
    });

    test('with one network down only the other one\'s count', () {
      final status = mapped(statusPayload(ed2kState: 'disconnected'));

      expect(status.ed2k.users, isNull);
      expect(status.totalUsers, 5400000);
    });

    test('with every network down there is no number, not even zero', () {
      final status = mapped(
        statusPayload(ed2kState: 'disconnected', kadState: 'disabled'),
      );

      expect(status.totalUsers, isNull);
      expect(status.totalFiles, isNull);
    });
  });

  group('connection quality', () {
    test('both networks connected and open: optimal', () {
      expect(anEngineStatus().quality, ConnectionQuality.optimal);
    });

    // One network reachable from outside is enough: HighID on eD2k, or Kad
    // open.
    test('one open network is enough to call it optimal', () {
      for (final status in [
        anEngineStatus(
          kadState: KadConnectionState.disabled,
          firewalledTcp: null,
        ),
        anEngineStatus(ed2kState: Ed2kConnectionState.disconnected),
        anEngineStatus(highId: false),
        anEngineStatus(firewalledTcp: true),
        // A firewall Kad does not report is not a proven problem.
        anEngineStatus(highId: false, firewalledTcp: null),
      ]) {
        expect(status.quality, ConnectionQuality.optimal);
      }
    });

    // It used to be «optimal» here too: LowID and Kad behind a firewall
    // together mean nobody can reach us, and the quality has to say so.
    test('connected but closed on both networks: limited', () {
      for (final status in [
        anEngineStatus(highId: false, firewalledTcp: true),
        anEngineStatus(
          ed2kState: Ed2kConnectionState.disconnected,
          highId: false,
          firewalledTcp: true,
        ),
        anEngineStatus(kadState: KadConnectionState.disabled, highId: false),
        anEngineStatus(
          kadState: KadConnectionState.connecting,
          highId: false,
          firewalledTcp: null,
        ),
      ]) {
        expect(status.quality, ConnectionQuality.limited);
      }
    });

    test('with none connected: connecting, or disconnected', () {
      expect(
        anEngineStatus(
          ed2kState: Ed2kConnectionState.disconnected,
          kadState: KadConnectionState.connecting,
        ).quality,
        ConnectionQuality.connecting,
      );
      expect(
        anEngineStatus(
          ed2kState: Ed2kConnectionState.disconnected,
          kadState: KadConnectionState.disabled,
        ).quality,
        ConnectionQuality.disconnected,
      );
    });

    test('without the daemon it is disconnected, whatever the rest says', () {
      expect(
        anEngineStatus(ecConnected: false).quality,
        ConnectionQuality.disconnected,
      );
    });
  });

  group('free space', () {
    test('is read from `disk.temp_free_bytes`', () {
      final status = engineStatusFromDto(
        StatusResponseDto.fromJson(statusPayload()),
      );

      expect(status.tempFreeBytes, 48318382080);
    });

    test(
      'without a measure it stays `null`, which does not mean a full disk',
      () {
        final payload = statusPayload()..['disk'] = {'temp_free_bytes': null};
        final noDisk = statusPayload()..remove('disk');

        expect(
          engineStatusFromDto(
            StatusResponseDto.fromJson(payload),
          ).tempFreeBytes,
          isNull,
        );
        expect(
          engineStatusFromDto(StatusResponseDto.fromJson(noDisk)).tempFreeBytes,
          isNull,
        );
      },
    );
  });

  test('a field the client does not read can be missing without breaking the '
      'status', () {
    // Declared required while nobody read them: a daemon that omitted them
    // made the deserialization of the whole status fail.
    final status = statusPayload();
    (status['ed2k'] as Map<String, dynamic>)
      ..remove('user_id')
      ..remove('public_ip');
    final kad = status['kad'] as Map<String, dynamic>;
    (kad['network'] as Map<String, dynamic>).remove('node_count');
    expect(
      engineStatusFromDto(StatusResponseDto.fromJson(status)).ecConnected,
      isTrue,
    );
  });
}
