import 'package:amule_api/amule_api.dart';
import 'package:amule_api/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mule/providers/retry_policy.dart';
import 'package:mule/screens/home/home_screen.dart';
import 'package:mule/screens/home/widgets/tap_area.dart';
import 'package:mule/theme/app_metrics.dart';
import 'package:mule/theme/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../support/localization.dart';
import '../../support/pump.dart';
import '../../support/harness.dart';

/// The area that answers the tap around [finder]: the nearest [TapArea].
/// Not the `InkWell`, which is as large as the drawing: the [TapArea] around
/// it brings it to 48.
Finder _hitAreaOf(Finder finder) =>
    find.ancestor(of: finder, matching: find.byType(TapArea)).first;

Rect _rectOf(Element element) {
  final box = element.renderObject! as RenderBox;
  return box.localToGlobal(Offset.zero) & box.size;
}

bool _isOpaque(DecoratedBox box) => switch (box.decoration) {
  BoxDecoration(:final color?) => color.a > 0,
  _ => false,
};

/// Every `InkWell`'s ink is visible: no solid background between it and the
/// Material it paints on, nor inside it above its centre (a tag in a corner
/// of the card lets the rest show). A `DecoratedBox` there sits above the
/// ink and covers it.
void _expectVisibleInk(String where) {
  final inkWells = find.byType(InkWell);
  expect(inkWells, findsWidgets, reason: where);
  for (final element in inkWells.evaluate()) {
    final center = _rectOf(element).center;
    final covering = <String>[];
    element.visitAncestorElements((ancestor) {
      final widget = ancestor.widget;
      if (widget is Material) return false;
      if (widget is DecoratedBox && _isOpaque(widget)) {
        covering.add('sotto ${widget.decoration}');
      }
      return true;
    });
    void visit(Element child) {
      final widget = child.widget;
      if (widget is DecoratedBox &&
          _isOpaque(widget) &&
          _rectOf(child).contains(center)) {
        covering.add('sopra ${widget.decoration}');
      }
      child.visitChildren(visit);
    }

    element.visitChildren(visit);
    expect(covering, isEmpty, reason: '$where: ${element.widget}');
  }
}

void _expectTappable(WidgetTester tester, Finder finder, String what) {
  expect(finder, findsWidgets, reason: what);
  final size = tester.getSize(_hitAreaOf(finder.first));
  expect(
    size.height,
    greaterThanOrEqualTo(AppMetrics.minTapTarget),
    reason: '$what: ${size.height} high',
  );
  expect(
    size.width,
    greaterThanOrEqualTo(AppMetrics.minTapTarget),
    reason: '$what: ${size.width} wide',
  );
}

Future<void> _pumpHome(WidgetTester tester) async {
  final repository = FakeEngineRepository()
    ..downloadsAnswer = [aDownload(speedBytesPerSecond: 2048)]
    ..searchResults = [aSearchResult()];
  final sync = EngineSyncService(repository: repository);
  addTearDown(sync.dispose);
  final search = SearchService(repository: repository);
  addTearDown(search.dispose);
  await sync.refreshStatus();
  await sync.refreshDownloads();

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...engineOverrides(
          sync: sync,
          search: search,
          repository: AmuleRepository(
            apiClient: AmuleApiClient(
              dioWith(FakeTransport.json(preferencesPayload())),
            ),
            dio: dioWith(FakeTransport.json(preferencesPayload())),
          ),
        ),
      ],
      retry: noAutomaticRetry,
      child: localizedApp(const HomeScreen(), theme: AppTheme.light),
    ),
  );
  await pumpFrames(tester);
}

void main() {
  // The mockup draws pills and chips of 22-36dp: fine for the eye, not for the
  // finger, and the one who mistaps is precisely the one with the less steady
  // hand. The drawing stays; the area that answers reaches at least 48.
  testWidgets('every small control is tappable over at least 48dp', (
    tester,
  ) async {
    await _pumpHome(tester);

    _expectTappable(tester, find.text('Connesso'), 'header pill');
    _expectTappable(tester, find.text('Tutti'), 'category filter');

    await tester.enterText(find.byType(TextField), 'ubuntu');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await pumpFrames(tester);
    _expectTappable(
      tester,
      find.descendant(
        of: find.byType(TextField),
        matching: find.byIcon(Icons.close),
      ),
      'clear text',
    );
    await tester.ensureVisible(find.text('Scarica'));
    await tester.pump();
    _expectTappable(tester, find.text('Scarica'), '«Scarica» button');

    await tester.tap(find.byIcon(Icons.download_outlined).last);
    await pumpFrames(tester);
    _expectTappable(tester, find.text('In corso'), '«In corso» selector');
    await tester.ensureVisible(find.byIcon(Icons.pause));
    await tester.pump();
    _expectTappable(tester, find.byIcon(Icons.pause), 'pause');
    _expectTappable(
      tester,
      find.descendant(
        of: find.byTooltip('Annulla il download'),
        matching: find.byIcon(Icons.close),
      ),
      'cancel',
    );

    // The drawing stays the mockup's: it is the area around it that grows.
    expect(
      tester.getSize(
        find
            .ancestor(of: find.byIcon(Icons.pause), matching: find.byType(Ink))
            .first,
      ),
      const Size.square(AppMetrics.roundButtonSize),
    );
  });

  // An `InkWell` paints on the ancestor Material: under a solid background the
  // tap left no trace, on pills, chips, the selector, «Scarica», the profile
  // cards and the header of the card of what is being sent.
  testWidgets('the tap is visible on every control', (tester) async {
    await _pumpHome(tester);
    await tester.enterText(find.byType(TextField), 'ubuntu');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await pumpFrames(tester);
    _expectVisibleInk('Cerca');

    await tester.tap(find.byIcon(Icons.download_outlined).last);
    await pumpFrames(tester);
    _expectVisibleInk('Download');

    await tester.tap(find.byIcon(Icons.tune));
    await pumpFrames(tester);
    _expectVisibleInk('Impostazioni');
  });
}
