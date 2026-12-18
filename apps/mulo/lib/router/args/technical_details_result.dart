/// What the technical details ask of whoever opened them, as they close.
///
/// A `pop` result and not a route: the «solo Wi-Fi» switch is in a tab of the
/// home, and tabs are not routes. Whoever opens the details awaits this value
/// and changes tab.
enum TechnicalDetailsResult {
  /// Take the person using the app to the «Scarica solo con Wi-Fi» switch.
  openWifiSwitch,
}
