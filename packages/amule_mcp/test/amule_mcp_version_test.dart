import 'dart:io';

import 'package:amule_mcp/src/amule_mcp.dart';
import 'package:test/test.dart';

void main() {
  test('the server declares the pubspec version', () {
    // A compiled executable does not read the pubspec: the version is copied
    // into a constant, and this keeps the two equal.
    final declared = RegExp(
      r'^version:\s*(\S+)\s*$',
      multiLine: true,
    ).firstMatch(File('pubspec.yaml').readAsStringSync())!.group(1);

    expect(amuleMcpVersion, declared);
  });
}
