import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mulo_shared/theme/app_tokens.dart';
import 'package:mulo_tv/theme/app_theme.dart';
import 'package:mulo_tv/theme/tv_metrics.dart';

/// The border the [button] draws now.
BorderSide _sideOf(WidgetTester tester, Finder button) {
  final material = tester.widget<Material>(
    find.descendant(of: button, matching: find.byType(Material)).first,
  );
  return (material.shape! as OutlinedBorder).side;
}

void main() {
  // With the remote the focus is the cursor: every button type the TV uses
  // (the player's play/pause is an `IconButton`) draws the ring when it has
  // it, and no ring when it does not. The cards and the player's bar have
  // their own tests.
  final buttons = <String, Widget>{
    'IconButton': IconButton(
      onPressed: () {},
      icon: const Icon(Icons.play_arrow_outlined),
    ),
    'FilledButton': FilledButton(onPressed: () {}, child: const Text('x')),
    'OutlinedButton': OutlinedButton(onPressed: () {}, child: const Text('x')),
    'TextButton': TextButton(onPressed: () {}, child: const Text('x')),
  };

  for (final MapEntry(key: name, value: button) in buttons.entries) {
    testWidgets('$name: the ring when focused, nothing otherwise', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(body: Center(child: button)),
        ),
      );
      final found = find.byWidget(button);

      expect(_sideOf(tester, found).color, isNot(AppTokens.accentBright));

      final inside = find.descendant(
        of: found,
        matching: find.byWidgetPredicate((w) => w is Icon || w is Text),
      );
      Focus.of(tester.element(inside.first)).requestFocus();
      await tester.pump();

      final focused = _sideOf(tester, found);
      expect(focused.color, AppTokens.accentBright);
      expect(focused.width, TvMetrics.focusRingWidth);
    });
  }
}
