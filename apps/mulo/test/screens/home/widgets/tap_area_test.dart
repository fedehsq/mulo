import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mule/screens/home/widgets/tap_area.dart';
import 'package:mule/theme/app_metrics.dart';
import 'package:mule/theme/app_theme.dart';

import '../../../support/localization.dart';

/// The mockup's small drawing: less than [AppMetrics.minTapTarget].
const _drawing = Size.square(AppMetrics.clearButtonSize);

Future<List<String>> _pumpTapArea(WidgetTester tester) async {
  final taps = <String>[];
  await tester.pumpWidget(
    localizedApp(
      Center(
        child: TapArea(
          customBorder: const CircleBorder(),
          onTap: () => taps.add('tap'),
          child: SizedBox.fromSize(size: _drawing),
        ),
      ),
      theme: AppTheme.light,
    ),
  );
  return taps;
}

void main() {
  // The `InkWell` used to be the whole area: ink and pointer overlay
  // filled 48dp, and around a 32 button a shape larger than the button
  // lit up. Now the ink is as large as the drawing.
  testWidgets('the ink follows the drawing, the area stays 48', (tester) async {
    await _pumpTapArea(tester);

    expect(tester.getSize(find.byType(InkWell)), _drawing);
    expect(
      tester.getSize(find.byType(TapArea)),
      const Size.square(AppMetrics.minTapTarget),
    );
    expect(
      tester.getCenter(find.byType(InkWell)),
      tester.getCenter(find.byType(TapArea)),
      reason: 'the drawing sits at the centre of the area',
    );
  });

  testWidgets('a tap in the margin around the drawing counts', (tester) async {
    final taps = await _pumpTapArea(tester);
    final area = tester.getRect(find.byType(TapArea));

    await tester.tapAt(area.topLeft + const Offset(1, 1));
    await tester.pump();

    expect(taps, ['tap']);
  });

  testWidgets('a tap outside the area does not count', (tester) async {
    final taps = await _pumpTapArea(tester);
    final area = tester.getRect(find.byType(TapArea));

    await tester.tapAt(area.topLeft - const Offset(1, 1));
    await tester.pump();

    expect(taps, isEmpty);
  });
}
