import 'dart:convert';
import 'dart:io';

/// The protocol fixtures' folder, relative to the package's folder: `dart
/// test` starts there.
const String protocolFixturesDir = 'test/fixtures/protocol';

/// Reads and decodes the fixture [path] (`pairing/links.json`). [root] is the
/// fixtures' folder, for tests run from another folder.
Object? readProtocolFixture(String path, {String root = protocolFixturesDir}) =>
    jsonDecode(File('$root/$path').readAsStringSync());

/// Like [readProtocolFixture], for a fixture that is an object.
Map<String, Object?> readProtocolFixtureObject(
  String path, {
  String root = protocolFixturesDir,
}) => readProtocolFixture(path, root: root)! as Map<String, Object?>;
