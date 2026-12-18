import 'package:material_ui/material_ui.dart';

import 'generated/app_localizations.dart';

export 'generated/app_localizations.dart';

/// The application's languages, **in fallback order**.
///
/// Italian comes first, and that is not a detail: when the phone's language is
/// not among these, `MaterialApp` falls back to the first of the list. Someone
/// with a phone in German must find the app in the language of the people who
/// actually use it, not in whichever comes first alphabetically.
///
/// Written by hand instead of using `AppLocalizations.supportedLocales`, which
/// the generator sorts alphabetically and would put `en` first. That the two
/// lists hold the same languages is watched by `architecture_test.dart`.
const List<Locale> appLocales = [Locale('it'), Locale('en')];

/// The translated texts, from where the drawing is happening.
///
/// An extension rather than `AppLocalizations.of(context)` written out: a
/// screen names it once per `build`, and the long form in the middle of a
/// widget tree reads worse than the text it replaces.
extension AppLocalizationsX on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);
}

/// The app's delegates: our texts, and the translations of Material, Cupertino
/// and the widgets.
///
/// Not `AppLocalizations.localizationsDelegates`: Flutter 3.50's gen-l10n still
/// generates it with `flutter_localizations`' delegates, and `material_ui`'s
/// widgets look for their own — on a phone in Italian they would not find
/// Material's translations.
const List<LocalizationsDelegate<dynamic>> appLocalizationsDelegates = [
  AppLocalizations.delegate,
  ...GlobalMaterialLocalizations.delegates,
];
