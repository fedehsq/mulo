/// The outcome of a request to reconnect the networks.
enum ReconnectOutcome {
  /// At least one network was down: the request went out.
  requested,

  /// Everything connected: there was nothing to ask.
  alreadyConnected,

  /// A network is already connecting: saying "you are connected" would be
  /// false.
  alreadyConnecting,
}
