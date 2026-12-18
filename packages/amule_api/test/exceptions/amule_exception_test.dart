import 'package:amule_api/models.dart';
import 'package:test/test.dart';

void main() {
  group('toString', () {
    // A logger given the exception as `error:` prints its toString: without
    // one it printed "Instance of 'NetworkException'" and lost the message.
    test('names the type and carries the message', () {
      expect(
        const NetworkException('connection refused').toString(),
        'NetworkException: connection refused',
      );
    });

    test('carries the code where the exception has one', () {
      expect(
        const EngineRejectedException('no', code: 'amuled_rejected').toString(),
        'EngineRejectedException(amuled_rejected): no',
      );
      expect(
        const ConflictException(
          'changed',
          code: 'selection_changed',
        ).toString(),
        'ConflictException(selection_changed): changed',
      );
    });
  });
}
