import 'dart:async';
import 'dart:convert';

import 'package:amule_lan/amule_lan.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// The phones paired with this computer, in the system keychain: each one's
/// pin and token (docs/plans/home_streaming_protocol.md, §6.5).
///
/// The token is worth as much as a password to the phone's files: that is why
/// the keychain and not a file. All in one item, `{"phones":[…]}`, written
/// whole at every change.
class PairedPhoneRepository implements PairedPhoneStore {
  PairedPhoneRepository({
    required this.key,
    // macOS: the "login" keychain, like `EngineSecretRepository` and for the
    // same reason: the "data protection" one needs an entitlement that signs
    // only with a team, and the project is signed ad hoc (CLAUDE.md,
    // *Platforms*). After a rebuild macOS may ask for permission.
    this._storage = const FlutterSecureStorage(
      mOptions: MacOsOptions(usesDataProtectionKeychain: false),
    ),
  });

  /// The key in the keychain (`pairedPhonesKey`). Stable.
  final String key;
  final FlutterSecureStorage _storage;

  // Writes one after the other: a pairing saving while discovery remembers a
  // new address would read the same list, and the last to write would erase
  // the other.
  Future<void> _writes = Future.value();

  /// All of them, in the order they were saved. Throws [FormatException] if
  /// the stored item cannot be read: whoever shows the list says so, and no
  /// write overwrites it.
  Future<List<PairedPhone>> list() async {
    await _writes;
    return _read();
  }

  @override
  Future<PairedPhone?> byPin(String pin) async {
    for (final phone in await list()) {
      if (phone.pin == pin) return phone;
    }
    return null;
  }

  @override
  Future<void> save(PairedPhone phone) => _update((phones) {
    final index = phones.indexWhere((saved) => saved.pin == phone.pin);
    if (index < 0) return [...phones, phone];
    return [...phones]..[index] = phone;
  });

  /// Forgets the phone with [pin]; one that is not there is not an error.
  Future<void> remove(String pin) =>
      _update((phones) => [...phones.where((phone) => phone.pin != pin)]);

  Future<void> _update(
    List<PairedPhone> Function(List<PairedPhone> phones) change,
  ) {
    final next = _writes.then((_) async {
      final phones = change(await _read());
      await _storage.write(
        key: key,
        value: jsonEncode({
          'phones': [for (final phone in phones) phone.toJson()],
        }),
      );
    });
    // The queue goes on even if this write fails: the error is seen by whoever
    // asked for it, not by the next one.
    _writes = next.catchError((Object _) {});
    return next;
  }

  Future<List<PairedPhone>> _read() async =>
      pairedPhonesFromStorage(await _storage.read(key: key));
}

/// The pairings from the stored text. Pure: nothing stored is an empty list;
/// an unreadable text, of another shape or with a broken entry throws
/// [FormatException]. Not an empty list: the next save would rewrite the
/// whole item, and erase every pairing there was.
List<PairedPhone> pairedPhonesFromStorage(String? text) {
  if (text == null) return const [];
  final decoded = jsonDecode(text);
  if (decoded is! Map<String, Object?>) {
    throw const FormatException('the pairings are not an object');
  }
  final entries = decoded['phones'];
  if (entries is! List<Object?>) {
    throw const FormatException('the pairings have no list');
  }
  return [
    for (final entry in entries)
      if (entry is Map<String, Object?>)
        PairedPhone.fromJson(entry)
      else
        throw const FormatException('an entry is not an object'),
  ];
}
