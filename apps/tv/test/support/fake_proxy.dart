import 'package:amule_lan/amule_lan.dart';

/// A proxy that opens nothing and counts the stops: it tells whether its user
/// stopped it. [stopByPhone] acts like the phone where «Interrompi» was
/// pressed.
class FakeStreamProxy implements LanStreamProxy {
  int stops = 0;
  final _Signal _stoppedByPhone = _Signal();

  @override
  ObservableValue<bool> get stoppedByPhone => _stoppedByPhone;

  void stopByPhone() => _stoppedByPhone.set();

  @override
  Future<Uri> start(
    PhoneApiClient api,
    String fileId, {
    required String extension,
  }) async => Uri.parse('http://127.0.0.1:1/test.$extension');

  @override
  Future<void> stop() async => stops++;
}

class _Signal implements ObservableValue<bool> {
  final List<void Function()> _listeners = [];

  @override
  bool value = false;

  void set() {
    value = true;
    for (final listener in List.of(_listeners)) {
      listener();
    }
  }

  @override
  void addListener(void Function() listener) => _listeners.add(listener);

  @override
  void removeListener(void Function() listener) => _listeners.remove(listener);
}
