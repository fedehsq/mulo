import 'package:flutter_test/flutter_test.dart';

/// Advances a fixed number of frames, covering the length of a page
/// transition: Material's on Android, `FadeForwardsPageTransitionsBuilder`,
/// lasts 450 ms.
///
/// Not `pumpAndSettle`: as soon as a screen shows a spinner it would never
/// settle again, and the test would hang until the timeout.

Future<void> pumpFrames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump();
}
