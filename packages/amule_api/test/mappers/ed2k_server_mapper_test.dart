import 'package:amule_api/src/api/amule_dtos.dart';
import 'package:amule_api/src/mappers/ed2k_server_mapper.dart';
import 'package:amule_api/src/models/ed2k_server.dart';
import 'package:amule_api/testing.dart';
import 'package:test/test.dart';

void main() {
  test('reads a server as the contract sends it', () {
    final servers = ed2kServersFromDto(
      ServersResponseDto.fromJson(
        serversPayload([
          serverPayload(ecid: 9, priority: 'high', permanent: true),
        ]),
      ),
    );

    final server = servers.single;
    expect(server.ecid, 9);
    expect(server.name, 'eMule Server');
    expect(server.address, '203.0.113.5:4242');
    expect(server.userCount, 312000);
    expect(server.fileCount, 75000000);
    expect(server.pingMs, 42);
    expect(server.priority, ServerPriority.high);
    expect(server.isStatic, isTrue);
  });

  test('0 users and files means «not reported yet», not zero', () {
    final server = ed2kServerFromDto(
      ServerDto.fromJson(serverPayload(userCount: 0, fileCount: 0)),
    );

    expect(server.userCount, isNull);
    expect(server.fileCount, isNull);
  });

  test('the three priorities round-trip under the same name', () {
    for (final priority in ServerPriority.values) {
      expect(serverPriorityFromWire(serverPriorityToWire(priority)), priority);
    }
    expect(serverPriorityToWire(ServerPriority.low), 'low');
    expect(serverPriorityToWire(ServerPriority.normal), 'normal');
    expect(serverPriorityToWire(ServerPriority.high), 'high');
  });

  test('an unknown priority counts as normal', () {
    expect(serverPriorityFromWire('auto'), ServerPriority.normal);
  });
}
