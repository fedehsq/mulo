import 'package:amule_api/src/mappers/engine_event_mapper.dart';
import 'package:amule_api/src/models/engine_event.dart';
import 'package:test/test.dart';

void main() {
  group('events', () {
    test('`search_closed` closes, it does not update', () {
      expect(
        parseSseEngineEvent('search_closed', '{"search_id":42}'),
        isA<EngineSearchClosedEvent>().having(
          (event) => event.searchId,
          'searchId',
          42,
        ),
      );
    });

    test('without an id a `search_closed` closes nothing', () {
      expect(parseSseEngineEvent('search_closed', '{}'), isNull);
    });
  });
}
