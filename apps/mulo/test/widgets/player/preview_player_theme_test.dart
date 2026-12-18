import 'package:flutter_test/flutter_test.dart';
import 'package:mule/l10n/l10n.dart';
import 'package:mule/widgets/player/preview_player_theme.dart';

void main() {
  group('the player time', () {
    for (final locale in appLocales) {
      final l10n = lookupAppLocalizations(locale);
      test('in ${locale.languageCode}', () {
        expect(previewTimeText(l10n, Duration.zero), '0:00');
        expect(
          previewTimeText(l10n, const Duration(minutes: 59, seconds: 59)),
          '59:59',
        );
        expect(previewTimeText(l10n, const Duration(hours: 1)), '1:00:00');
        // The case seen: a 2h42m film showed «162:22».

        expect(
          previewTimeText(
            l10n,
            const Duration(hours: 2, minutes: 42, seconds: 22),
          ),
          '2:42:22',
        );
      });
    }
  });
}
