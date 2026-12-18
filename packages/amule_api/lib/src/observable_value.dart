import 'dart:async';

/// A current value that notifies its listeners when it changes.
///
/// It exists because the package is pure Dart: Flutter's `ValueListenable`
/// lives in `package:flutter/foundation.dart`, and depending on the Flutter SDK
/// for a value and a list of callbacks would have made the engine a Flutter
/// package. The surface is the same — `value`, `addListener`,
/// `removeListener` — so code that mirrors a `ValueListenable` mirrors this
/// one without changing a line.
///
/// It has a current value, rather than being a `Stream`, because whoever
/// arrives after an event must find the state, not wait for the next one.
abstract interface class ObservableValue<T> {
  T get value;

  void addListener(void Function() listener);

  void removeListener(void Function() listener);
}

/// The [ObservableValue] a service owns and writes.
///
/// It behaves like the `ValueNotifier` it replaces, and its listener list is
/// kept as in `ChangeNotifier` (Flutter, `foundation/change_notifier.dart`),
/// because code written against those relies on it without knowing:
/// - it notifies only when the new value is different (`==`);
/// - a round of notifications calls the listeners present when it started: a
///   listener added during the round waits for the next one, a removed one is
///   no longer called — and one removed and added again in the same round is
///   a new listener, so it waits too;
/// - the same listener added twice is called twice, and [removeListener]
///   removes only one of them (the first);
/// - a listener that throws neither stops the others nor escapes the setter.
class MutableObservableValue<T> implements ObservableValue<T> {
  MutableObservableValue(this._value);

  T _value;

  // As in `ChangeNotifier`: during a round a removed listener becomes `null`
  // in its slot, instead of shifting the list under the loop; the list is
  // compacted once every round (nested ones too, when a listener writes the
  // value again) has finished.
  final List<void Function()?> _listeners = [];
  int _notificationDepth = 0;
  bool _removedDuringNotification = false;
  bool _disposed = false;

  @override
  T get value => _value;

  set value(T next) {
    assert(!_disposed, 'MutableObservableValue written after dispose()');
    if (next == _value) return;
    _value = next;
    _notifyListeners();
  }

  void _notifyListeners() {
    if (_listeners.isEmpty) return;
    _notificationDepth++;
    // Where the list ended when the round started: listeners appended during
    // the round stay out of it.
    final end = _listeners.length;
    for (var i = 0; i < end; i++) {
      try {
        _listeners[i]?.call();
      } catch (error, stack) {
        // A broken listener must neither deprive the others of the
        // notification nor fail whoever wrote the value (a service halfway
        // through a transition). `ChangeNotifier` hands it to
        // `FlutterError.reportError`; here, in pure Dart, it goes to the
        // current zone's uncaught-error handler: in a Flutter app it reaches
        // the same place as every uncaught error (`PlatformDispatcher.onError`),
        // in a test it fails the test, and a caller that wants to collect it
        // does so with a zone of its own. It is not swallowed: a listener that
        // throws is a defect to be seen.
        Zone.current.handleUncaughtError(error, stack);
      }
    }
    _notificationDepth--;
    if (_notificationDepth == 0 && _removedDuringNotification) {
      _listeners.removeWhere((listener) => listener == null);
      _removedDuringNotification = false;
    }
  }

  @override
  void addListener(void Function() listener) {
    assert(!_disposed, 'MutableObservableValue listened to after dispose()');
    _listeners.add(listener);
  }

  @override
  void removeListener(void Function() listener) {
    final index = _listeners.indexOf(listener);
    if (index < 0) return;
    if (_notificationDepth > 0) {
      _listeners[index] = null;
      _removedDuringNotification = true;
    } else {
      _listeners.removeAt(index);
    }
  }

  /// Removes every listener. A listener torn down after the service may still
  /// call [removeListener]: that is not an error.
  void dispose() {
    assert(
      _notificationDepth == 0,
      'MutableObservableValue disposed during a notification',
    );
    _disposed = true;
    _listeners.clear();
  }
}
