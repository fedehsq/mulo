import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mule/config/third_party_licenses.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every licence file the page lists is in the bundle', () async {
    // The keys are `mulo_shared`'s (`packages/mulo_shared/…`): a path written
    // without that prefix is a file that exists in the repository and not in
    // the app, and the licence page would fail only when someone opens it.
    expect(thirdPartyLicenses, isNotEmpty);
    for (final licence in thirdPartyLicenses) {
      for (final file in licence.files) {
        final text = await rootBundle.loadString('$licensesAssetDir/$file');
        expect(text.trim(), isNotEmpty, reason: file);
      }
    }
  });

  test('the folder\'s README, for developers, is not in the bundle', () async {
    // Declaring `assets/licenses/` whole shipped it in both APKs.
    await expectLater(
      rootBundle.loadString('$licensesAssetDir/README.md'),
      throwsA(anything),
    );
  });

  test('aMule\'s Android files are labelled as the Android build', () {
    // The page is the same on every platform: unlabelled, a desktop would
    // list the Android build's libraries as those of the engine it runs.
    final android = [
      for (final licence in thirdPartyLicenses)
        if (licence.files.any((file) => file.startsWith('amule/android/')))
          licence.packages,
    ];
    expect(android, [
      ['aMule (Android build)'],
    ]);
  });
}
