import 'package:amule_lan/models.dart';
import 'package:test/test.dart';

void main() {
  const phone = PairedPhone(
    pin: 'ae216c2ef5247a3782c135efa279a3e4cdc61094270f5d2be58c6204b7a612c9',
    token: '4444444444444444444444444444444444444444444444444444444444444444',
    name: 'Phone',
    lastHost: '192.168.1.30',
    lastPort: 4714,
    pairedAtMs: 1763251200000,
  );

  test('toJson uses stable keys, and fromJson reads it back unchanged', () {
    final json = phone.toJson();
    expect(json, {
      'pin': phone.pin,
      'token': phone.token,
      'name': 'Phone',
      'lastHost': '192.168.1.30',
      'lastPort': 4714,
      'pairedAtMs': 1763251200000,
    }, reason: 'the keys are the storage of the pairings already made');
    final back = PairedPhone.fromJson(json);
    expect(back.toJson(), json);
  });

  test('fromJson rejects a missing field or one of the wrong type', () {
    final missing = phone.toJson()..remove('token');
    expect(() => PairedPhone.fromJson(missing), throwsFormatException);
    final wrongType = phone.toJson()..['lastPort'] = '4714';
    expect(() => PairedPhone.fromJson(wrongType), throwsFormatException);
  });
}
