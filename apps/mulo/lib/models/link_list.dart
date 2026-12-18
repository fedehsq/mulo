/// Whether a result is an eMule collection (`.emulecollection`): a list of
/// ed2k links, not the files. It weighs a few KB and many have it, so it looks
/// like the best deal, but the app cannot open it; the card says so.
///
/// The name is looked at, because the engine calls it just «File». The last
/// word without a dot is enough too (`… emulecollection`): the names in the
/// results do not always carry the extension.
bool isLinkList(String fileName) => _linkList.hasMatch(fileName);

final _linkList = RegExp(
  r'(?:^|[\s._-])emulecollection\s*$',
  caseSensitive: false,
);
