import 'package:flutter_test/flutter_test.dart';
import 'package:mule/models/link_list.dart';

void main() {
  test('an eMule collection is a list of links', () {
    for (final name in [
      'Il.Trono.di.Spade.S01.emulecollection',
      'Il Trono di Spade.EMULECOLLECTION',
      'Il Trono di Spade emulecollection',
      'serie_completa_emulecollection',
      'emulecollection',
    ]) {
      expect(isLinkList(name), isTrue, reason: name);
    }
  });

  test('a file that names the collection without being one stays a file', () {
    for (final name in [
      'Il.Trono.di.Spade.S01E01.mkv',
      'emulecollection.zip',
      'myemulecollection',
      'emulecollection guida.pdf',
    ]) {
      expect(isLinkList(name), isFalse, reason: name);
    }
  });
}
