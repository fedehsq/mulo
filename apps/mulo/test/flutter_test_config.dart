import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'package:alchemist/alchemist.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mule/theme/app_metrics.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

/// Configuration shared by the whole suite: `flutter test` picks it up on its
/// own.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  return AlchemistConfig.runWithConfig(
    config: AlchemistConfig(
      // No `theme`: alchemist 0.14 wants one from
      // `package:flutter/material.dart`, and our widgets read `material_ui`'s.
      // The gallery puts the real theme around each scene — see `_goldenTest`.
      //
      // The **ground**, instead, is the theme's and not alchemist's.
      //
      // The library's default is a blue (#2b54a1) chosen to depend on no
      // implementation. A reasonable choice for the library and a wrong one
      // for us: the system's text colours are meant to sit on
      // [AppTokens.background], and drawn on that blue the small roles —
      // bodySmall, labelMedium, labelSmall — come out illegible. The gallery
      // would portray a design that is not ours, and the first thing anyone
      // would do looking at it would be "fixing" a contrast that was already
      // right.
      goldenTestTheme: GoldenTestTheme(
        backgroundColor: AppTokens.background,
        borderColor: AppTokens.border,
        padding: const EdgeInsets.all(AppMetrics.spaceMd),
        nameTextStyle: const TextStyle(
          fontSize: 12,
          color: AppTokens.textSecondary,
        ),
      ),

      // Two sets, as alchemist intends them.
      //
      // The "CI" goldens (`goldens/ci/`) have the text replaced by blocks, so
      // they do not depend on how the Mac rasterises glyphs. They are the
      // committed ones, checked by CI in the macOS job. Shadows, instead, are
      // drawn (`renderShadows: true`): they are a blur Skia computes, not
      // glyph hinting, and without them no committed golden would check the
      // shadow tokens.
      // With real text they failed on GitHub's macOS runner by a few pixels
      // of antialiasing, with the same Flutter and the same architecture as
      // the Mac that had generated them. Not so on Linux: there some rounded
      // corners change (CLAUDE.md, Testing, CI).
      //
      // The "platform" goldens (`goldens/macos/`) have the real fonts: they
      // are the ones to **look at**, because a type gallery made of blocks
      // does not show what it has to show. They depend on the machine, so
      // they are not committed (.gitignore): they run only on the Mac,
      // outside CI, and only after an `--update-goldens` has written them —
      // on a fresh clone they are not there, and a comparison with a missing
      // file would fail.
      platformGoldensConfig: PlatformGoldensConfig(
        platforms: {HostPlatform.macOS},
        enabled:
            !Platform.environment.containsKey('CI') &&
            (autoUpdateGoldenFiles ||
                Directory('test/theme/goldens/macos').existsSync()),
      ),
      ciGoldensConfig: const CiGoldensConfig(renderShadows: true),
    ),
    run: testMain,
  );
}
