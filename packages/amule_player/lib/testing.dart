/// Test helpers for users of the package: the fake gateway.
///
/// It lives here, not in the package's `test/`, because the host app's tests
/// use it too. No production code imports it.
library;

export 'src/testing/fake_preview_player_gateway.dart';
