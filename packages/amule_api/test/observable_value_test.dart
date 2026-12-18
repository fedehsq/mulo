import 'dart:async';

import 'package:amule_api/src/observable_value.dart';
import 'package:test/test.dart';

// The rules are those of `ChangeNotifier`, which the app's notifiers relied on
// before the package became pure Dart: each test below is a point where a
// callback list written by eye behaves differently.
void main() {
  test('a value equal to the current one notifies nobody', () {
    final value = MutableObservableValue(1);
    var calls = 0;
    value.addListener(() => calls++);

    value.value = 1;
    expect(calls, 0);

    value.value = 2;
    expect(calls, 1);
    expect(value.value, 2);
  });

  test('a listener added during a notification waits for the next one', () {
    final value = MutableObservableValue(0);
    var lateCalls = 0;
    void late() => lateCalls++;
    var added = false;
    value.addListener(() {
      if (added) return;
      added = true;
      value.addListener(late);
    });

    value.value = 1;
    expect(lateCalls, 0);

    value.value = 2;
    expect(lateCalls, 1);
  });

  test('a listener removed during a notification is no longer called', () {
    final value = MutableObservableValue(0);
    var secondCalls = 0;
    void second() => secondCalls++;
    value.addListener(() => value.removeListener(second));
    value.addListener(second);

    value.value = 1;
    expect(secondCalls, 0);

    value.value = 2;
    expect(secondCalls, 0);
  });

  test('a listener removed and added again during a notification is not '
      'called in that round', () {
    final value = MutableObservableValue(0);
    var secondCalls = 0;
    void second() => secondCalls++;
    var readded = false;
    value.addListener(() {
      if (readded) return;
      readded = true;
      value.removeListener(second);
      value.addListener(second);
    });
    value.addListener(second);

    value.value = 1;
    expect(secondCalls, 0);

    value.value = 2;
    expect(secondCalls, 1);
  });

  test('a listener added twice and removed once during a notification '
      'stays, once', () {
    final value = MutableObservableValue(0);
    var calls = 0;
    void twice() => calls++;
    var removed = false;
    value.addListener(() {
      if (removed) return;
      removed = true;
      value.removeListener(twice);
    });
    value
      ..addListener(twice)
      ..addListener(twice);

    // In the current round the first copy is removed, the second is called.
    value.value = 1;
    expect(calls, 1);

    calls = 0;
    value.value = 2;
    expect(calls, 1);
  });

  test(
    'a throwing listener neither stops the others nor escapes the setter',
    () {
      final errors = <Object>[];
      final value = MutableObservableValue(0);
      var afterCalls = 0;
      var setterReturned = false;
      value
        ..addListener(() => throw StateError('broken'))
        ..addListener(() => afterCalls++);

      // The assertions sit outside the zone: inside it, an error escaping the
      // setter would end up in `errors` too, and the test would pass for the
      // wrong reason.
      runZonedGuarded(() {
        value.value = 1;
        setterReturned = true;
      }, (error, _) => errors.add(error));

      expect(setterReturned, isTrue);
      expect(afterCalls, 1);
      // The error is not swallowed: it reaches the zone.
      expect(errors, [isA<StateError>()]);
    },
  );

  test('after dispose nobody is notified any more, and removeListener is '
      'still allowed', () {
    final value = MutableObservableValue(0);
    var calls = 0;
    void listener() => calls++;
    value
      ..addListener(listener)
      ..dispose()
      ..removeListener(listener);

    expect(calls, 0);
    expect(() => value.value = 1, throwsA(isA<AssertionError>()));
  });
}
