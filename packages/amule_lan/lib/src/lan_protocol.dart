/// The constants of the home sharing protocol
/// (`docs/plans/home_streaming_protocol.md`, §1).
///
/// Outside the layers, like `AmuleEndpoints` in `amule_api`: the transport,
/// the services and the app read them, and the app passes them to the engine
/// plugin. The plugin has no values of its own and does not depend on this
/// package.
abstract final class LanProtocol {
  /// The major version, which is part of the path.
  static const int version = 1;

  /// The prefix of every API path.
  static const String apiPrefix = '/api/v$version';

  /// The port the phone listens on. Not an engine port: the app passes it to
  /// the plugin as `AmuleLanShareConfig.port`.
  static const int defaultPort = 4714;

  /// The DNS-SD type the phone announces itself with.
  static const String serviceType = '_amule-lan._tcp';
}
