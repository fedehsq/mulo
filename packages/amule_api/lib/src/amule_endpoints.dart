/// Where the engine listens: the ports and the loopback address, in one place.
///
/// A port written as a number in several places and changed in only one
/// leaves the client calling a port nobody answers on. These are the starting
/// values: the engine plugin's `AmuleEngineConfig` takes them as its defaults,
/// and its Kotlin side keeps no copies, reading the ports from that config.
abstract final class AmuleEndpoints {
  /// The loopback: the engine never listens on a network interface.
  static const String loopbackHost = '127.0.0.1';

  /// The HTTP port of `amuleapi` (REST + SSE).
  static const int apiPort = 4713;

  /// The External Connections port of `amuled`, the one `amuleapi` talks to
  /// it on.
  static const int ecPort = 4712;

  /// The eD2k ports `amuled` opens to the network: TCP and UDP.
  static const int ed2kTcpPort = 4662;
  static const int ed2kUdpPort = 4672;
}
