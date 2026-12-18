import 'package:material_ui/material_ui.dart';
import 'package:mule/l10n/l10n.dart';

/// The language in which the suite reads the screens.
///
/// Fixed, not left to the host's: the tests look for text with
/// `find.text('...')`, and without this the result would depend on the
/// language of the computer running them. Italian because it is the language
/// the texts are written in — see `l10n.yaml`. The second language is tested
/// where it really matters, that is on formats and on label widths.
const Locale testLocale = Locale('it');

/// A `MaterialApp` that speaks the suite's language, with the real router on
/// top.
MaterialApp localizedRouterApp(
  RouterConfig<Object> routerConfig, {
  ThemeData? theme,
  TransitionBuilder? builder,
}) => MaterialApp.router(
  theme: theme,
  locale: testLocale,
  localizationsDelegates: appLocalizationsDelegates,
  supportedLocales: appLocales,
  routerConfig: routerConfig,
  builder: builder,
);

/// The same, for a screen mounted without a router.
MaterialApp localizedApp(Widget home, {ThemeData? theme}) => MaterialApp(
  theme: theme,
  locale: testLocale,
  localizationsDelegates: appLocalizationsDelegates,
  supportedLocales: appLocales,
  home: home,
);

/// The localizations alone, with no `MaterialApp` around them.
///
/// It is what the goldens need: alchemist mounts the scenes inside a wrapper
/// of its own, which provides Material's translations in English and does
/// not know ours. A `MaterialApp` here would change the drawing — it takes
/// all the available space, while the scenes are measured on the mockup's
/// frame.

Widget localized({required Widget child, Locale locale = testLocale}) =>
    Localizations(
      locale: locale,
      delegates: appLocalizationsDelegates,
      child: child,
    );
