// ignore_for_file: deprecated_member_use
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_it.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('it'),
  ];

  /// Under the title of the home screen.
  ///
  /// In it, this message translates to:
  /// **'Guarda qui i video e ascolta la musica che il telefono ha finito di scaricare, sulla rete di casa.'**
  String get phonesIntro;

  /// The home screen with no paired phones.
  ///
  /// In it, this message translates to:
  /// **'Non hai ancora abbinato un telefono: abbinane uno per vedere i suoi file.'**
  String get phonesEmpty;

  /// The keychain does not answer.
  ///
  /// In it, this message translates to:
  /// **'Non riesco a leggere i telefoni abbinati.'**
  String get phonesLoadFailed;

  /// The card that shows the QR, and the title of that screen.
  ///
  /// In it, this message translates to:
  /// **'Abbina un telefono'**
  String get phonesPairAction;

  /// Under the name of a paired phone: when. Names are not unique, the date tells them apart.
  ///
  /// In it, this message translates to:
  /// **'Abbinato il {date}'**
  String phonePairedOn(DateTime date);

  /// Does a failed operation again.
  ///
  /// In it, this message translates to:
  /// **'Riprova'**
  String get actionRetry;

  /// Closes a screen or a dialog without doing anything.
  ///
  /// In it, this message translates to:
  /// **'Annulla'**
  String get actionCancel;

  /// Next to the QR.
  ///
  /// In it, this message translates to:
  /// **'Sul telefono, accendi «Condividi in casa» nelle impostazioni dell\'app, poi inquadra questo codice con la fotocamera.'**
  String get pairingInstructions;

  /// Under the QR's instructions.
  ///
  /// In it, this message translates to:
  /// **'Il codice vale due minuti, come una password: non mostrarlo ad altri.'**
  String get pairingPrivacyNote;

  /// Next to the QR, the time left; time is m:ss.
  ///
  /// In it, this message translates to:
  /// **'Il codice scade fra {time}'**
  String pairingCountdown(String time);

  /// The listener is opening.
  ///
  /// In it, this message translates to:
  /// **'Preparo il codice…'**
  String get pairingPreparing;

  /// The phone announced itself; name is the name the phone gave itself.
  ///
  /// In it, this message translates to:
  /// **'«{name}» ha risposto: completo l\'abbinamento…'**
  String pairingClaiming(String name);

  /// The pairing succeeded; name is the phone's name.
  ///
  /// In it, this message translates to:
  /// **'Abbinato con «{name}».'**
  String pairingSucceeded(String name);

  /// After the pairing, opens the phone's files.
  ///
  /// In it, this message translates to:
  /// **'Vedi i file'**
  String get pairingOpenFiles;

  /// The QR expired.
  ///
  /// In it, this message translates to:
  /// **'Il codice è scaduto senza che il telefono rispondesse. Controlla che la TV e il telefono siano sulla stessa rete di casa.'**
  String get pairingExpired;

  /// Reopens the listener with a new QR.
  ///
  /// In it, this message translates to:
  /// **'Mostra un nuovo codice'**
  String get pairingNewCode;

  /// No network interface with a private address.
  ///
  /// In it, this message translates to:
  /// **'La TV non ha un indirizzo sulla rete di casa: collegala al Wi-Fi o al cavo e riprova.'**
  String get pairingNoAddress;

  /// The phone refused the claim.
  ///
  /// In it, this message translates to:
  /// **'Il telefono ha rifiutato l\'abbinamento: un altro dispositivo potrebbe aver usato il codice prima della TV. Sul telefono togli dai dispositivi abbinati quello che non riconosci, poi mostra un nuovo codice.'**
  String get pairingClaimRejected;

  /// The certificate is not the one announced.
  ///
  /// In it, this message translates to:
  /// **'All\'indirizzo del telefono ha risposto un altro dispositivo. Mostra un nuovo codice e riprova.'**
  String get pairingWrongCertificate;

  /// The claim does not reach the phone.
  ///
  /// In it, this message translates to:
  /// **'Il telefono ha risposto, ma poi non sono riuscito a raggiungerlo. Mostra un nuovo codice e riprova.'**
  String get pairingUnreachable;

  /// An answer outside the protocol.
  ///
  /// In it, this message translates to:
  /// **'Il telefono ha risposto in un modo che non capisco: aggiorna l\'app sul telefono e sulla TV.'**
  String get pairingBadResponse;

  /// The keychain did not save the pairing.
  ///
  /// In it, this message translates to:
  /// **'Il telefono ha accettato l\'abbinamento, ma la TV non è riuscita a salvarlo. Sul telefono togli dai dispositivi abbinati quello che qui non compare, poi mostra un nuovo codice.'**
  String get pairingNotSaved;

  /// Looking for the phone on the home network.
  ///
  /// In it, this message translates to:
  /// **'Cerco il telefono…'**
  String get phoneFilesSearching;

  /// The phone has no finished files.
  ///
  /// In it, this message translates to:
  /// **'Il telefono non ha file finiti da mostrare: qui compaiono i video e la musica che ha finito di scaricare.'**
  String get phoneFilesEmpty;

  /// No address showed the phone's certificate.
  ///
  /// In it, this message translates to:
  /// **'Non trovo il telefono.'**
  String get phoneFilesNotFound;

  /// Under «Telefono non trovato».
  ///
  /// In it, this message translates to:
  /// **'Controlla che sia sulla stessa rete di casa della TV e che «Condividi in casa» sia accesa. Se hai ripristinato il telefono o reinstallato l\'app, abbinalo di nuovo.'**
  String get phoneFilesNotFoundHint;

  /// The phone answers 401.
  ///
  /// In it, this message translates to:
  /// **'Il telefono ha tolto la TV dai suoi dispositivi: abbinalo di nuovo per rivedere i suoi file.'**
  String get phoneFilesRevoked;

  /// Opens the QR to pair the phone again.
  ///
  /// In it, this message translates to:
  /// **'Abbina di nuovo'**
  String get phonePairAgain;

  /// Removes the phone from the TV's pairings.
  ///
  /// In it, this message translates to:
  /// **'Dimentica'**
  String get phoneForget;

  /// Title of the dialog confirming that a phone is forgotten; name is the phone's name.
  ///
  /// In it, this message translates to:
  /// **'Dimenticare «{name}»?'**
  String phoneForgetTitle(String name);

  /// The body of the dialog confirming that a phone is forgotten.
  ///
  /// In it, this message translates to:
  /// **'La TV non vedrà più i suoi file. Per riaverli dovrai abbinarlo di nuovo.'**
  String get phoneForgetBody;

  /// «Dimentica» failed because the storage refused the removal: the phone stays in the list.
  ///
  /// In it, this message translates to:
  /// **'Non sono riuscito a dimenticare il telefono. Riprova.'**
  String get phoneForgetFailed;

  /// The type of a file on the phone.
  ///
  /// In it, this message translates to:
  /// **'Video'**
  String get phoneFileKindVideo;

  /// The type of a file on the phone.
  ///
  /// In it, this message translates to:
  /// **'Audio'**
  String get phoneFileKindAudio;

  /// Under the name of a file on the phone: type and size.
  ///
  /// In it, this message translates to:
  /// **'{kind} · {size}'**
  String phoneFileDetails(String kind, String size);

  /// Size in bytes.
  ///
  /// In it, this message translates to:
  /// **'{value} B'**
  String sizeBytes(int value);

  /// Size in kilobytes.
  ///
  /// In it, this message translates to:
  /// **'{value} KB'**
  String sizeKilobytes(int value);

  /// Size in megabytes.
  ///
  /// In it, this message translates to:
  /// **'{value} MB'**
  String sizeMegabytes(double value);

  /// Size in gigabytes.
  ///
  /// In it, this message translates to:
  /// **'{value} GB'**
  String sizeGigabytes(double value);

  /// The player is opening.
  ///
  /// In it, this message translates to:
  /// **'Apro il file dal telefono…'**
  String get phonePlayOpening;

  /// The file is no longer in the phone's list.
  ///
  /// In it, this message translates to:
  /// **'Il file non è più sul telefono.'**
  String get phonePlayFileGone;

  /// The phone does not answer when a file is opened.
  ///
  /// In it, this message translates to:
  /// **'Non trovo il telefono: controlla che sia sulla stessa rete di casa della TV e che «Condividi in casa» sia accesa.'**
  String get phonePlayNotFound;

  /// Something of ours did not start.
  ///
  /// In it, this message translates to:
  /// **'Non riesco ad aprire il file dal telefono: torna indietro e riprova.'**
  String get phonePlayFailed;

  /// The player's play button.
  ///
  /// In it, this message translates to:
  /// **'Riproduci'**
  String get playerPlay;

  /// The player's pause button.
  ///
  /// In it, this message translates to:
  /// **'Pausa'**
  String get playerPause;

  /// The player is waiting for data.
  ///
  /// In it, this message translates to:
  /// **'Sto caricando'**
  String get playerBuffering;

  /// The label of the player's bar, for whoever reads it with TalkBack.
  ///
  /// In it, this message translates to:
  /// **'Posizione nel file: le frecce saltano di dieci secondi'**
  String get playerSeekBar;

  /// The player stopped on an error.
  ///
  /// In it, this message translates to:
  /// **'Non riesco a far partire questo file. Prova un altro punto, o riprova più tardi.'**
  String get playerError;

  /// An instant of the file in the player: minutes and seconds, already written as digits.
  ///
  /// In it, this message translates to:
  /// **'{minutes}:{seconds}'**
  String playerTime(String minutes, String seconds);

  /// An instant of the file in the player, from one hour up: hours, minutes and seconds, already written as digits.
  ///
  /// In it, this message translates to:
  /// **'{hours}:{minutes}:{seconds}'**
  String playerTimeHours(String hours, String minutes, String seconds);

  /// Coming back to the app: the player had been closed in the background.
  ///
  /// In it, this message translates to:
  /// **'Ho fermato la riproduzione quando sei uscito dall\'app.'**
  String get phonePlaySuspended;

  /// Reopens the file from the start: after the background, or after the phone stopped the playback.
  ///
  /// In it, this message translates to:
  /// **'Riprendi'**
  String get phonePlayResume;

  /// «Interrompi» was pressed on the phone: the TV's player stopped.
  ///
  /// In it, this message translates to:
  /// **'Il telefono ha interrotto la riproduzione.'**
  String get phonePlayStoppedByPhone;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'it'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'it':
      return AppLocalizationsIt();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
