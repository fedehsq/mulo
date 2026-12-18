/// A current value that notifies its listeners when it changes.
///
/// The same surface as `amule_api`'s `ObservableValue` and Flutter's
/// `ValueListenable` — `value`, `addListener`, `removeListener` — so an app's
/// notifier mirrors a service of this package like any other (CLAUDE.md,
/// *Exposing that state*). Rewritten here
/// rather than taken from `amule_api` because this package depends only on
/// `crypto` and `multicast_dns` (protocol, §13): talking to the phone has
/// nothing to do with the engine's client.
abstract interface class ObservableValue<T> {
  T get value;

  void addListener(void Function() listener);

  void removeListener(void Function() listener);
}

/// The [ObservableValue] a service owns and writes.
///
/// It notifies only when the value changes (`==`). A round of notifications
/// calls the listeners present when it starts: one removed during the round is
/// still called, once. That is enough here: no listener of these services
/// writes the value back from a notification.
class MutableObservableValue<T> implements ObservableValue<T> {
  MutableObservableValue(this._value);

  T _value;
  final List<void Function()> _listeners = [];

  @override
  T get value => _value;

  set value(T next) {
    if (next == _value) return;
    _value = next;
    for (final listener in List.of(_listeners)) {
      listener();
    }
  }

  @override
  void addListener(void Function() listener) => _listeners.add(listener);

  @override
  void removeListener(void Function() listener) => _listeners.remove(listener);

  /// Removes every listener.
  void dispose() => _listeners.clear();
}
