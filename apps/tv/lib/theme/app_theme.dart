import 'package:material_ui/material_ui.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import 'tv_metrics.dart';

/// The TV's theme, built **only** from [AppTokens] and [TvMetrics].
///
/// The same colours and font as the phone app, type about half as large again
/// (read from three metres away), and a focus ring on every control: with the
/// remote the focus is the cursor, and Material's, a slightly darker tint,
/// cannot be seen from that distance.
///
/// The font: Plus Jakarta Sans, declared in `mulo_shared`'s `pubspec.yaml`
/// and named in [_sans]; a guard test checks that the two match.
class AppTheme {
  const AppTheme._();

  /// The family, in full as `TextStyle(package: …)` composes it: see
  /// `apps/mulo/lib/theme/app_theme.dart`.
  static const String _sans = 'packages/mulo_shared/PlusJakartaSans';

  static final ThemeData light = _build();

  /// The card chosen with the remote, at rest and focused.
  static const BoxDecoration cardSurface = BoxDecoration(
    color: AppTokens.surface,
    borderRadius: BorderRadius.all(Radius.circular(TvMetrics.radiusCard)),
  );

  static const BoxDecoration cardFocused = BoxDecoration(
    color: AppTokens.surfaceHigh,
    borderRadius: BorderRadius.all(Radius.circular(TvMetrics.radiusCard)),
    border: Border.fromBorderSide(
      BorderSide(
        color: AppTokens.accentBright,
        width: TvMetrics.focusRingWidth,
      ),
    ),
  );

  // A focused button's ring; at rest each button keeps its own side (the
  // outlined one its outline, the others none). Every control the remote
  // reaches draws one: the cards ([cardFocused]), the buttons (this), the
  // player's bar (its thumb, with `focusedThumb`).
  static final WidgetStateProperty<BorderSide?> _focusSide =
      WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.focused)
            ? const BorderSide(
                color: AppTokens.accentBright,
                width: TvMetrics.focusRingWidth,
              )
            : null,
      );

  static ThemeData _build() {
    const colorScheme = ColorScheme(
      brightness: Brightness.light,
      primary: AppTokens.primary,
      onPrimary: AppTokens.onPrimary,
      primaryContainer: AppTokens.primaryDeep,
      onPrimaryContainer: AppTokens.onPrimary,
      secondary: AppTokens.accent,
      onSecondary: AppTokens.onAccent,
      secondaryContainer: AppTokens.accentBright,
      onSecondaryContainer: AppTokens.onAccentBright,
      tertiary: AppTokens.success,
      onTertiary: AppTokens.onPrimary,
      tertiaryContainer: AppTokens.successSoft,
      onTertiaryContainer: AppTokens.success,
      error: AppTokens.danger,
      onError: AppTokens.onDanger,
      errorContainer: AppTokens.dangerSoft,
      onErrorContainer: AppTokens.textPrimary,
      surface: AppTokens.background,
      onSurface: AppTokens.textPrimary,
      surfaceContainerLowest: AppTokens.surface,
      surfaceContainerLow: AppTokens.surfaceLow,
      surfaceContainer: AppTokens.surfaceAlt,
      surfaceContainerHigh: AppTokens.surfaceHigh,
      surfaceContainerHighest: AppTokens.surfaceHighest,
      onSurfaceVariant: AppTokens.textSecondary,
      outline: AppTokens.textMuted,
      outlineVariant: AppTokens.primarySoftBorder,
      shadow: AppTokens.shadow,
      surfaceTint: AppTokens.transparent,
    );

    final buttonStyle = ButtonStyle(
      side: _focusSide,
      minimumSize: const WidgetStatePropertyAll(
        Size(TvMetrics.minTarget, TvMetrics.minTarget),
      ),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(
          horizontal: TvMetrics.spaceLg,
          vertical: TvMetrics.spaceSm,
        ),
      ),
      textStyle: WidgetStatePropertyAll(_textTheme.labelLarge),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppTokens.background,
      fontFamily: _sans,
      textTheme: _textTheme,
      splashFactory: InkRipple.splashFactory,
      focusColor: AppTokens.transparent,
      filledButtonTheme: FilledButtonThemeData(style: buttonStyle),
      outlinedButtonTheme: OutlinedButtonThemeData(style: buttonStyle),
      textButtonTheme: TextButtonThemeData(style: buttonStyle),
      // The player's play/pause is an `IconButton`: without this, with the
      // transparent `focusColor` above, its focus could not be seen. Only the
      // ring: the player already gives it measures and colours.
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(side: _focusSide),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: AppTokens.accent,
      ),
    );
  }

  /// All fifteen slots, defined: one left to its default inherits Material's
  /// base theme, another font and another scale. About one and a half times
  /// the phone's.
  static const TextTheme _textTheme = TextTheme(
    displayLarge: TextStyle(
      fontFamily: _sans,
      fontSize: 64,
      height: 72 / 64,
      fontWeight: FontWeight.w700,
      color: AppTokens.primary,
    ),
    displayMedium: TextStyle(
      fontFamily: _sans,
      fontSize: 56,
      height: 64 / 56,
      fontWeight: FontWeight.w700,
      color: AppTokens.primary,
    ),
    displaySmall: TextStyle(
      fontFamily: _sans,
      fontSize: 48,
      height: 56 / 48,
      fontWeight: FontWeight.w700,
      color: AppTokens.primary,
    ),
    // No screen reads it today: defined so that the first one to use it does
    // not change typeface.
    headlineLarge: TextStyle(
      fontFamily: _sans,
      fontSize: 40,
      height: 48 / 40,
      fontWeight: FontWeight.w700,
      color: AppTokens.primary,
    ),
    // A screen's title.
    headlineMedium: TextStyle(
      fontFamily: _sans,
      fontSize: 34,
      height: 42 / 34,
      fontWeight: FontWeight.w700,
      color: AppTokens.primary,
    ),
    headlineSmall: TextStyle(
      fontFamily: _sans,
      fontSize: 30,
      height: 38 / 30,
      fontWeight: FontWeight.w700,
      color: AppTokens.primary,
    ),
    titleLarge: TextStyle(
      fontFamily: _sans,
      fontSize: 28,
      height: 36 / 28,
      fontWeight: FontWeight.w700,
      color: AppTokens.textPrimary,
    ),
    // A card's title.
    titleMedium: TextStyle(
      fontFamily: _sans,
      fontSize: 24,
      height: 32 / 24,
      fontWeight: FontWeight.w600,
      color: AppTokens.textPrimary,
    ),
    titleSmall: TextStyle(
      fontFamily: _sans,
      fontSize: 21,
      height: 28 / 21,
      fontWeight: FontWeight.w700,
      color: AppTokens.textPrimary,
    ),
    bodyLarge: TextStyle(
      fontFamily: _sans,
      fontSize: 24,
      height: 34 / 24,
      fontWeight: FontWeight.w400,
      color: AppTokens.textPrimary,
    ),
    bodyMedium: TextStyle(
      fontFamily: _sans,
      fontSize: 21,
      height: 30 / 21,
      fontWeight: FontWeight.w400,
      color: AppTokens.textPrimary,
    ),
    bodySmall: TextStyle(
      fontFamily: _sans,
      fontSize: 18,
      height: 26 / 18,
      fontWeight: FontWeight.w400,
      color: AppTokens.textSecondary,
    ),
    labelLarge: TextStyle(
      fontFamily: _sans,
      fontSize: 21,
      height: 28 / 21,
      fontWeight: FontWeight.w600,
      color: AppTokens.textPrimary,
    ),
    labelMedium: TextStyle(
      fontFamily: _sans,
      fontSize: 18,
      height: 24 / 18,
      fontWeight: FontWeight.w600,
      color: AppTokens.textSecondary,
    ),
    labelSmall: TextStyle(
      fontFamily: _sans,
      fontSize: 16,
      height: 22 / 16,
      fontWeight: FontWeight.w700,
      color: AppTokens.textSecondary,
    ),
  );
}
