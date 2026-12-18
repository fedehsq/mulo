/// Test helpers: the fake bridge, and the bridge's types it speaks.
///
/// For tests only: `Media3PreviewGateway(testBridge:)` takes it. No
/// production code imports it.
library;

export 'src/gateway/media3_bridge.dart';
export 'src/gateway/media3_decisions.dart' show Media3State, Media3Tracks;
export 'src/testing/fake_media3_bridge.dart';
