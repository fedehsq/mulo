/// Test helpers for whoever uses the plugin: the fake gateway and the fake
/// preview session.
///
/// They live here, not in the plugin's `test/`, because the app's tests use
/// them too. No production code imports them — a guard test holds that.
library;

export 'src/testing/fake_engine_gateway.dart';
export 'src/testing/fake_preview_session.dart';
