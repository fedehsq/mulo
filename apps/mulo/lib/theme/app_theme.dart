import 'package:material_ui/material_ui.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import 'app_metrics.dart';

/// The application's theme, built **only** from [AppTokens] and [AppMetrics].
///
/// It is the project's only `ThemeData`, and a guard test checks it: a second
/// theme is the quickest way to have two apps inside one, with the colours
/// diverging without anything going red.
///
/// **One variant only, light.** Until the design draws a dark theme, inventing
/// one means choosing dozens of colours with no source of truth. The missing
/// `AppTheme.dark` is not an oversight: whoever passes by here for
/// «completeness» should add the design first.
///
/// The fonts: Plus Jakarta Sans (400/600/700, OFL licence in
/// `apps/shared/assets/fonts/OFL.txt`), the family of every type role of the
/// Stitch mockups. It is named in [_sans] and declared in `mulo_shared`'s
/// `pubspec.yaml`, and a guard test checks that the two lists match, because a
/// `fontFamily` that does not exist raises nothing: Flutter draws with the
/// fallback font and you find out by looking at the screen.
class AppTheme {
  const AppTheme._();

  /// The mockups' family, declared by `mulo_shared`. See the class note.
  /// Written in full, `packages/<package>/<family>`, which is what
  /// `TextStyle(package: 'mulo_shared')` would compose: so a single constant
  /// is enough for `ThemeData` and every slot, and the guard test reads the
  /// name Flutter actually looks for.
  static const String _sans = 'packages/mulo_shared/PlusJakartaSans';

  static final ThemeData light = _build();

  /// The barely hinted shadow of raised surfaces: card, header, search bar.
  /// Mockup: `shadow-sm` and `0 1px 8px rgba(30,42,120,.04)`.
  static const List<BoxShadow> softShadow = [
    BoxShadow(
      color: AppTokens.shadow,
      blurRadius: AppMetrics.shadowBlur,
      offset: Offset(0, AppMetrics.shadowOffset),
    ),
  ];

  /// The same shadow facing upwards, for the navigation bar.
  /// Mockup: `0 -2px 12px rgba(30,42,120,.06)`.
  static const List<BoxShadow> softShadowUp = [
    BoxShadow(
      color: AppTokens.shadow,
      blurRadius: AppMetrics.shadowBlur,
      offset: Offset(0, -AppMetrics.shadowOffset),
    ),
  ];

  /// The card's surface: white background, no border, light shadow, card
  /// radius. Mockup: `bg-surface-container-lowest rounded-xl shadow-sm`.
  ///
  /// It is the most repeated decoration of any project, and the copies
  /// diverge: it takes one screen switching to a different border and from
  /// then on it is no longer true that the cards look alike.
  ///
  /// A constant and not an `AppCard` widget: what changes from one use to the
  /// next is the padding, the margin and what is inside, and a widget taking
  /// them all as optional would say less than a `Container`.
  ///
  /// It lives here and not in [AppTokens] or [AppMetrics], which hold the
  /// colours and the measures respectively and not the compositions: it is
  /// built from those two alone, which is this file's rule.
  static const BoxDecoration cardSurface = BoxDecoration(
    color: AppTokens.surface,
    borderRadius: BorderRadius.all(Radius.circular(AppMetrics.radiusCard)),
    boxShadow: softShadow,
  );

  /// The inner box of a card: availability box, banners, health rows, number
  /// tiles. Mockup: `bg-surface-container-low rounded-lg`.
  static const BoxDecoration insetSurface = BoxDecoration(
    color: AppTokens.surfaceLow,
    borderRadius: BorderRadius.all(Radius.circular(AppMetrics.radiusChip)),
  );

  /// The gradient of the downloads' progress bars.
  /// Mockup: `bg-gradient-to-r from-primary-container to-secondary-container`.
  static const LinearGradient progressGradient = LinearGradient(
    colors: [AppTokens.primaryDeep, AppTokens.accentBright],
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

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppTokens.background,
      fontFamily: _sans,
      textTheme: _textTheme,

      // One ink on every platform. Material 3 picks on its own: `InkSparkle`,
      // the grainy wave, on Android; `InkRipple`, the solid wave, on the Mac
      // and elsewhere. The same tap would be two different effects, and the
      // grain is not in the mockups' flat design.
      splashFactory: InkRipple.splashFactory,

      appBarTheme: const AppBarTheme(
        backgroundColor: AppTokens.background,
        foregroundColor: AppTokens.primary,
        elevation: AppMetrics.elevationFlat,
        centerTitle: false,
        toolbarHeight: AppMetrics.barHeight,
      ),

      dividerTheme: const DividerThemeData(
        color: AppTokens.border,
        thickness: AppMetrics.borderWidth,
        space: AppMetrics.borderWidth,
      ),

      cardTheme: const CardThemeData(
        color: AppTokens.surface,
        elevation: AppMetrics.elevationFlat,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(
            Radius.circular(AppMetrics.radiusCard),
          ),
        ),
      ),

      // `minimumSize` and not `padding`: the 48dp threshold is a minimum
      // height, and a padding guarantees it only until the text inside shrinks.
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, AppMetrics.minTapTarget),
          backgroundColor: AppTokens.primary,
          foregroundColor: AppTokens.onPrimary,
          textStyle: _textTheme.labelLarge,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(
              Radius.circular(AppMetrics.radiusCard),
            ),
          ),
        ),
      ),

      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, AppMetrics.minTapTarget),
          foregroundColor: AppTokens.primary,
          textStyle: _textTheme.labelLarge,
          side: const BorderSide(
            color: AppTokens.primarySoftBorder,
            width: AppMetrics.borderWidth,
          ),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(
              Radius.circular(AppMetrics.radiusChip),
            ),
          ),
        ),
      ),

      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(0, AppMetrics.minTapTarget),
          foregroundColor: AppTokens.primary,
          textStyle: _textTheme.labelMedium,
        ),
      ),

      // The mockup's search bar: solid `surface-container` background, no
      // border, radius 12, and on focus `surface-container-high`.
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.focused)
              ? AppTokens.surfaceHigh
              : AppTokens.surfaceAlt,
        ),
        hoverColor: AppTokens.surfaceHigh,
        hintStyle: _textTheme.bodyMedium?.copyWith(color: AppTokens.textMuted),
        prefixIconColor: AppTokens.primary,
        border: const OutlineInputBorder(
          borderRadius: BorderRadius.all(
            Radius.circular(AppMetrics.radiusCard),
          ),
          borderSide: BorderSide.none,
        ),
      ),

      textSelectionTheme: const TextSelectionThemeData(
        cursorColor: AppTokens.primary,
      ),

      // The mockup's bottom bar: no pill under the active icon, which stands
      // out only by colour and weight.
      navigationBarTheme: NavigationBarThemeData(
        height: AppMetrics.navBarHeight,
        backgroundColor: AppTokens.background,
        surfaceTintColor: AppTokens.transparent,
        shadowColor: AppTokens.transparent,
        elevation: AppMetrics.elevationFlat,
        indicatorColor: AppTokens.transparent,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: AppMetrics.iconLg,
            color: states.contains(WidgetState.selected)
                ? AppTokens.primary
                : AppTokens.textSecondary,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => _textTheme.labelSmall?.copyWith(
            color: states.contains(WidgetState.selected)
                ? AppTokens.primary
                : AppTokens.textSecondary,
          ),
        ),
      ),

      badgeTheme: BadgeThemeData(
        backgroundColor: AppTokens.accent,
        textColor: AppTokens.onAccent,
        textStyle: _textTheme.labelSmall,
      ),

      switchTheme: SwitchThemeData(
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? AppTokens.primary
              : AppTokens.surfaceHighest,
        ),
        thumbColor: const WidgetStatePropertyAll(AppTokens.surface),
        trackOutlineColor: const WidgetStatePropertyAll(AppTokens.transparent),
      ),

      sliderTheme: const SliderThemeData(
        activeTrackColor: AppTokens.primary,
        inactiveTrackColor: AppTokens.surfaceHigh,
        thumbColor: AppTokens.primary,
        overlayColor: AppTokens.primarySoft,
      ),

      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: AppTokens.primary,
        linearTrackColor: AppTokens.surfaceHighest,
      ),

      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppTokens.surface,
        surfaceTintColor: AppTokens.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppMetrics.radiusSheet),
          ),
        ),
      ),

      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppTokens.textPrimary,
        contentTextStyle: _textTheme.bodyMedium?.copyWith(
          color: AppTokens.onPrimary,
        ),
      ),

      iconTheme: const IconThemeData(
        color: AppTokens.textPrimary,
        size: AppMetrics.iconLg,
      ),
    );
  }

  /// All fifteen slots, defined, translated from the mockup's scale
  /// (`tailwind.config.theme.extend.fontSize`). The mockup's letter-spacing is
  /// in `em`: here it is already multiplied by the size.
  ///
  /// A slot left to its default inherits Material's base theme — another font
  /// and another scale — and the first screen that uses it changes typeface
  /// without any test noticing. A guard test counts them.
  static const TextTheme _textTheme = TextTheme(
    // Outside the mockup: two steps above `headline-xl` to complete the scale.
    displayLarge: TextStyle(
      fontFamily: _sans,
      fontSize: 48,
      height: 56 / 48,
      letterSpacing: -0.96,
      fontWeight: FontWeight.w700,
      color: AppTokens.primary,
    ),
    displayMedium: TextStyle(
      fontFamily: _sans,
      fontSize: 40,
      height: 48 / 40,
      letterSpacing: -0.8,
      fontWeight: FontWeight.w700,
      color: AppTokens.primary,
    ),
    // `headline-xl`: 36/44, -0.02em, 700.
    displaySmall: TextStyle(
      fontFamily: _sans,
      fontSize: 36,
      height: 44 / 36,
      letterSpacing: -0.72,
      fontWeight: FontWeight.w700,
      color: AppTokens.primary,
    ),
    // `headline-xl-mobile`: 28/36, -0.01em, 700.
    headlineLarge: TextStyle(
      fontFamily: _sans,
      fontSize: 28,
      height: 36 / 28,
      letterSpacing: -0.28,
      fontWeight: FontWeight.w700,
      color: AppTokens.primary,
    ),
    // `headline-lg`: 24/32, -0.01em, 600.
    headlineMedium: TextStyle(
      fontFamily: _sans,
      fontSize: 24,
      height: 32 / 24,
      letterSpacing: -0.24,
      fontWeight: FontWeight.w600,
      color: AppTokens.textPrimary,
    ),
    // `headline-md`: 20/28, 600.
    headlineSmall: TextStyle(
      fontFamily: _sans,
      fontSize: 20,
      height: 28 / 20,
      fontWeight: FontWeight.w600,
      color: AppTokens.textPrimary,
    ),
    // `headline-md font-bold tracking-tight`: the brand in the header.
    titleLarge: TextStyle(
      fontFamily: _sans,
      fontSize: 20,
      height: 28 / 20,
      letterSpacing: -0.5,
      fontWeight: FontWeight.w700,
      color: AppTokens.primary,
    ),
    // `body-lg` at weight 600: section and card titles.
    titleMedium: TextStyle(
      fontFamily: _sans,
      fontSize: 16,
      height: 24 / 16,
      fontWeight: FontWeight.w600,
      color: AppTokens.textPrimary,
    ),
    // `label-lg font-bold`: the title of a result or of a download.
    titleSmall: TextStyle(
      fontFamily: _sans,
      fontSize: 14,
      height: 20 / 14,
      fontWeight: FontWeight.w700,
      color: AppTokens.textPrimary,
    ),
    // `body-lg`: 16/24, 400.
    bodyLarge: TextStyle(
      fontFamily: _sans,
      fontSize: 16,
      height: 24 / 16,
      fontWeight: FontWeight.w400,
      color: AppTokens.textPrimary,
    ),
    // `body-md`: 14/20, 400.
    bodyMedium: TextStyle(
      fontFamily: _sans,
      fontSize: 14,
      height: 20 / 14,
      fontWeight: FontWeight.w400,
      color: AppTokens.textPrimary,
    ),
    // `body-sm`: 12/16, 400.
    bodySmall: TextStyle(
      fontFamily: _sans,
      fontSize: 12,
      height: 16 / 12,
      fontWeight: FontWeight.w400,
      color: AppTokens.textSecondary,
    ),
    // `label-lg`: 14/20, 600.
    labelLarge: TextStyle(
      fontFamily: _sans,
      fontSize: 14,
      height: 20 / 14,
      fontWeight: FontWeight.w600,
      color: AppTokens.textPrimary,
    ),
    // `label-md`: 12/16, +0.02em, 600.
    labelMedium: TextStyle(
      fontFamily: _sans,
      fontSize: 12,
      height: 16 / 12,
      letterSpacing: 0.24,
      fontWeight: FontWeight.w600,
      color: AppTokens.textSecondary,
    ),
    // `label-sm`: 10/14, +0.04em, 700.
    labelSmall: TextStyle(
      fontFamily: _sans,
      fontSize: 10,
      height: 14 / 10,
      letterSpacing: 0.4,
      fontWeight: FontWeight.w700,
      color: AppTokens.textSecondary,
    ),
  );
}
