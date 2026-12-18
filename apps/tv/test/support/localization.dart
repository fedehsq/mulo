import 'package:material_ui/material_ui.dart';
import 'package:mulo_tv/l10n/l10n.dart';
import 'package:mulo_tv/theme/app_theme.dart';

/// The language the suite reads the screens in: fixed, because the tests look
/// for text with `find.text('...')`. Italian, the language the texts are
/// written in.
const Locale testLocale = Locale('it');

/// A `MaterialApp` with the TV's theme and the suite's language, with the
/// real router on top.
MaterialApp localizedRouterApp(RouterConfig<Object> routerConfig) =>
    MaterialApp.router(
      theme: AppTheme.light,
      locale: testLocale,
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: appLocales,
      routerConfig: routerConfig,
    );
