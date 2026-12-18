/// Test helpers for users of the package: the fake HTTP transport, the fake
/// repository and fixtures of the engine's models.
///
/// They live here, and not in the package's `test/`, because the tests of the
/// apps that use the package need them too: duplicating them would mean two
/// sets of payloads "as the server sends them" that drift apart at the first
/// new field. No production code should import this library.
library;

export 'src/testing/fake_engine_repository.dart';
export 'src/testing/fake_transport.dart';
export 'src/testing/fixtures.dart';
// `searchPollInterval`: tests of the package's users advance the clock by one
// poll round, and read the number from here instead of copying it. It is not
// in the production barrel: no production code uses it.
export 'src/services/search_service.dart' show searchPollInterval;
