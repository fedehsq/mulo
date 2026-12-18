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

  /// The action on an error state, under the message.
  ///
  /// In it, this message translates to:
  /// **'Riprova'**
  String get actionRetry;

  /// Action that reads the state or the results again.
  ///
  /// In it, this message translates to:
  /// **'Aggiorna'**
  String get actionRefresh;

  /// Accessible label of the round button that clears the search bar.
  ///
  /// In it, this message translates to:
  /// **'Cancella testo di ricerca'**
  String get actionClear;

  /// Action that starts downloading a search result.
  ///
  /// In it, this message translates to:
  /// **'Scarica'**
  String get actionDownload;

  /// State of the Download button when the file is already among the transfers.
  ///
  /// In it, this message translates to:
  /// **'In coda'**
  String get actionDownloadQueued;

  /// Action that pauses a download.
  ///
  /// In it, this message translates to:
  /// **'Pausa'**
  String get actionPause;

  /// Action that resumes a paused download.
  ///
  /// In it, this message translates to:
  /// **'Riprendi'**
  String get actionResume;

  /// State of a finished file where nobody copies it to the public folder (the desktop). Where there is a copy, the export* texts apply.
  ///
  /// In it, this message translates to:
  /// **'Finito'**
  String get downloadStatusCompleted;

  /// State of a paused download.
  ///
  /// In it, this message translates to:
  /// **'In pausa'**
  String get downloadStatusPaused;

  /// The message for an error the UI cannot say more about. An error we can name deserves its own message.
  ///
  /// In it, this message translates to:
  /// **'Qualcosa è andato storto. Riprova tra poco.'**
  String get errorGeneric;

  /// The daemon answered 503: it is alive but does not have its internal link yet.
  ///
  /// In it, this message translates to:
  /// **'Il motore si sta ancora avviando: aspetta un attimo.'**
  String get errorDaemonStarting;

  /// Green traffic-light state: at least one network connected. In the header pill a limited connection too (LowID and Kad firewalled); in the technical details that one has its own label.
  ///
  /// In it, this message translates to:
  /// **'Connesso'**
  String get connectionOptimal;

  /// Yellow label of the technical details: connected, but on no network reachable from outside (eD2k on LowID or down, Kad firewalled or down).
  ///
  /// In it, this message translates to:
  /// **'Connessione limitata'**
  String get connectionLimited;

  /// Traffic-light state while connecting to the servers or to Kad.
  ///
  /// In it, this message translates to:
  /// **'Mi sto collegando'**
  String get connectionConnecting;

  /// Traffic-light state when no network is connected.
  ///
  /// In it, this message translates to:
  /// **'Non collegato'**
  String get connectionDisconnected;

  /// Title of the panel with the network's technical details, for expert users.
  ///
  /// In it, this message translates to:
  /// **'Dettagli tecnici'**
  String get advancedOptionsTitle;

  /// Note on the anti-fake filter in the advanced panel.
  ///
  /// In it, this message translates to:
  /// **'{count, plural, =0{Filtro anti-fake e ordinamento fonti attivi} =1{Filtro anti-fake attivo (1 risultato sospetto nascosto)} other{Filtro anti-fake attivo ({count} risultati sospetti nascosti)}}'**
  String advancedAntiFakeHint(int count);

  /// Shown while the results are arriving from the eD2k servers and from Kad.
  ///
  /// In it, this message translates to:
  /// **'Cerco «{query}»…'**
  String searchInProgress(String query);

  /// Status line for the eD2k network connected.
  ///
  /// In it, this message translates to:
  /// **'eD2k: connesso a {server} ({idType})'**
  String networkEd2kConnected(String server, String idType);

  /// Status line for the eD2k network disconnected.
  ///
  /// In it, this message translates to:
  /// **'eD2k: non connesso'**
  String get networkEd2kDisconnected;

  /// Status line for the Kad network connected.
  ///
  /// In it, this message translates to:
  /// **'Kad: connesso ({mode})'**
  String networkKadConnected(String mode);

  /// Status line for the Kad network connected when the engine does not say whether it is behind a firewall: nothing is written about the firewall.
  ///
  /// In it, this message translates to:
  /// **'Kad: connesso'**
  String get networkKadConnectedUnknownMode;

  /// Status line for the Kad network disconnected.
  ///
  /// In it, this message translates to:
  /// **'Kad: non connesso'**
  String get networkKadDisconnected;

  /// Open eD2k ID.
  ///
  /// In it, this message translates to:
  /// **'HighID'**
  String get idHigh;

  /// eD2k ID behind NAT.
  ///
  /// In it, this message translates to:
  /// **'LowID'**
  String get idLow;

  /// Kad state, not firewalled.
  ///
  /// In it, this message translates to:
  /// **'aperto'**
  String get kadOpen;

  /// Kad state, firewalled.
  ///
  /// In it, this message translates to:
  /// **'dietro firewall'**
  String get kadFirewalled;

  /// Placeholder of the search field.
  ///
  /// In it, this message translates to:
  /// **'Cerca un file…'**
  String get searchHint;

  /// Text shown before the first search.
  ///
  /// In it, this message translates to:
  /// **'Scrivi cosa cerchi: un titolo, un artista, un nome.'**
  String get searchEmptyPrompt;

  /// Text shown when a search has not returned any results yet.
  ///
  /// In it, this message translates to:
  /// **'Non ho trovato niente per «{query}». Prova con altre parole.'**
  String searchNoResults(String query);

  /// The product name, in the app's header. Not translated: a proper name rewritten in another language is an invented name. It stays the same in every .arb.
  ///
  /// In it, this message translates to:
  /// **'Mulo.'**
  String get brandName;

  /// The brand's motto (docs/design/brand/naming_reference.png), under the name at the bottom of the settings.
  ///
  /// In it, this message translates to:
  /// **'Condivisione semplice, zero configurazione'**
  String get brandTagline;

  /// The button at the bottom of the settings, under the motto, that opens the licence page of the software the app includes.
  ///
  /// In it, this message translates to:
  /// **'Licenze open source'**
  String get openSourceLicenses;

  /// Green status pill: at least one network connected, in any way.
  ///
  /// In it, this message translates to:
  /// **'Connesso'**
  String get statusPillOptimal;

  /// Compact label while connecting.
  ///
  /// In it, this message translates to:
  /// **'Mi sto collegando'**
  String get statusPillConnecting;

  /// Compact label when the engine is not connected.
  ///
  /// In it, this message translates to:
  /// **'Non collegato'**
  String get statusPillDisconnected;

  /// Label of the Search tab in the bottom bar.
  ///
  /// In it, this message translates to:
  /// **'Cerca'**
  String get tabSearch;

  /// Label of the Downloads tab in the bottom bar.
  ///
  /// In it, this message translates to:
  /// **'Download'**
  String get tabDownloads;

  /// Label of the Settings tab in the bottom bar.
  ///
  /// In it, this message translates to:
  /// **'Impostazioni'**
  String get tabSettings;

  /// Category filter: all files.
  ///
  /// In it, this message translates to:
  /// **'Tutti'**
  String get categoryAll;

  /// Category filter: documents and books.
  ///
  /// In it, this message translates to:
  /// **'Documenti e libri'**
  String get categoryDocuments;

  /// Category filter: video.
  ///
  /// In it, this message translates to:
  /// **'Video'**
  String get categoryVideo;

  /// Category filter: audio and music.
  ///
  /// In it, this message translates to:
  /// **'Musica e audio'**
  String get categoryAudio;

  /// Category filter: programs.
  ///
  /// In it, this message translates to:
  /// **'Programmi'**
  String get categorySoftware;

  /// Header of the search results list.
  ///
  /// In it, this message translates to:
  /// **'Ecco cosa ho trovato'**
  String get searchResultsFoundTitle;

  /// Divider above the results missing a word of the search.
  ///
  /// In it, this message translates to:
  /// **'Altri risultati'**
  String get searchOtherResults;

  /// Badge with the number of results ready.
  ///
  /// In it, this message translates to:
  /// **'{count, plural, =0{0 file pronti} =1{1 file pronto} other{{count} file pronti}}'**
  String searchResultsReadyBadge(int count);

  /// Availability of a result: a fair number of people have the file.
  ///
  /// In it, this message translates to:
  /// **'Lo hanno in diversi'**
  String get availabilityGood;

  /// The filter: it is a heuristic, and this text must never call it a verification.
  ///
  /// In it, this message translates to:
  /// **'{count, plural, =0{Nascondo i file che dal nome sembrano pericolosi. È solo un controllo sul nome: non posso garantire che gli altri siano sicuri.} =1{Ho nascosto 1 file che dal nome sembrava pericoloso. È solo un controllo sul nome: non posso garantire che gli altri siano sicuri.} other{Ho nascosto {count} file che dal nome sembravano pericolosi. È solo un controllo sul nome: non posso garantire che gli altri siano sicuri.}}'**
  String searchAntiFakeBanner(int count);

  /// Bold opening of the privacy note at the bottom of the Search screen.
  ///
  /// In it, this message translates to:
  /// **'Da sapere:'**
  String get privacyFooterLead;

  /// Rest of the privacy note, after privacyFooterLead.
  ///
  /// In it, this message translates to:
  /// **'come ogni app di questo tipo, condivide con gli altri i file che scarichi, e chi li scambia con te può vedere il tuo indirizzo Internet. Scarica solo ciò che hai il diritto di condividere.'**
  String get privacyFooterBody;

  /// Title of the summary card in the Downloads tab.
  ///
  /// In it, this message translates to:
  /// **'Scaricamenti e invii'**
  String get transfersActivityTitle;

  /// Label of the total download speed.
  ///
  /// In it, this message translates to:
  /// **'In arrivo'**
  String get totalDownloadSpeedLabel;

  /// Label of the total upload speed.
  ///
  /// In it, this message translates to:
  /// **'In uscita'**
  String get totalUploadSpeedLabel;

  /// Selector of the active transfers.
  ///
  /// In it, this message translates to:
  /// **'In corso'**
  String get downloadsTabActive;

  /// Selector of the completed transfers.
  ///
  /// In it, this message translates to:
  /// **'Finiti'**
  String get downloadsTabCompleted;

  /// Message when there are no active downloads.
  ///
  /// In it, this message translates to:
  /// **'Non sto scaricando niente. Cerca un file e comincio.'**
  String get downloadsEmptyActive;

  /// Message when there are no completed downloads. Not «recently»: the list survives restarts.
  ///
  /// In it, this message translates to:
  /// **'Qui trovi i file finiti. Per ora non ce n\'è nessuno.'**
  String get downloadsEmptyCompleted;

  /// Title of the outgoing sharing card.
  ///
  /// In it, this message translates to:
  /// **'File che invii agli altri'**
  String get uploadsCardTitle;

  /// Title of the P2P thank-you box.
  ///
  /// In it, this message translates to:
  /// **'Grazie per mantenere attiva la rete!'**
  String get uploadsThankYouTitle;

  /// Text of the P2P thank-you box.
  ///
  /// In it, this message translates to:
  /// **'I file che hai scaricato restano disponibili anche per gli altri, come quelli degli altri lo sono per te.'**
  String get uploadsThankYouBody;

  /// Title of the global statistics in the Downloads tab.
  ///
  /// In it, this message translates to:
  /// **'La rete nel mondo'**
  String get worldNetworkTitle;

  /// Label of the counter of files on the network.
  ///
  /// In it, this message translates to:
  /// **'File disponibili'**
  String get worldIndexedFilesLabel;

  /// Label of the counter of users on the network.
  ///
  /// In it, this message translates to:
  /// **'Persone collegate alla rete'**
  String get worldConnectedUsersLabel;

  /// Title of the connection refresh card.
  ///
  /// In it, this message translates to:
  /// **'Problemi di collegamento?'**
  String get verifyAndUpdateTitle;

  /// Description of the connection refresh card.
  ///
  /// In it, this message translates to:
  /// **'Se qualcosa non è collegato, riprovo subito.'**
  String get verifyAndUpdateSubtitle;

  /// Label of the reconnect button.
  ///
  /// In it, this message translates to:
  /// **'Riprova a collegarti'**
  String get actionReconnectNetwork;

  /// Last entry of Settings: opens the technical details screen.
  ///
  /// In it, this message translates to:
  /// **'Dettagli tecnici'**
  String get advancedTechnicalLink;

  /// Title of the storage section in Settings.
  ///
  /// In it, this message translates to:
  /// **'Download e spazio'**
  String get settingsStorageSectionTitle;

  /// Subtitle of the storage section in Settings.
  ///
  /// In it, this message translates to:
  /// **'Su questo dispositivo'**
  String get settingsStorageSectionHint;

  /// Label of the save folder.
  ///
  /// In it, this message translates to:
  /// **'Cartella di salvataggio'**
  String get settingsSaveFolderTitle;

  /// Friendly path of the save folder.
  ///
  /// In it, this message translates to:
  /// **'Memoria interna > Download > Mulo'**
  String get settingsSaveFolderPath;

  /// Path of the save folder on iOS: the app's own folder, as the Files app shows it (the last step is the app's name, which Files shows with its dot).
  ///
  /// In it, this message translates to:
  /// **'File > Su iPhone > Mulo.'**
  String get settingsSaveFolderAppDocuments;

  /// The same path on an iPad, where Files names the place after the iPad.
  ///
  /// In it, this message translates to:
  /// **'File > Su iPad > Mulo.'**
  String get settingsSaveFolderAppDocumentsIpad;

  /// Badge for a setting managed automatically.
  ///
  /// In it, this message translates to:
  /// **'Automatico'**
  String get badgeAutomatic;

  /// Opens the system picker to choose the folder for the copies.
  ///
  /// In it, this message translates to:
  /// **'Cambia'**
  String get actionChangeFolder;

  /// Goes back to the automatic folder Download > Mulo.
  ///
  /// In it, this message translates to:
  /// **'Ripristina'**
  String get actionResetFolder;

  /// Permission lost or folder gone: the copies go to the automatic folder.
  ///
  /// In it, this message translates to:
  /// **'Non trovo più la cartella che hai scelto: per ora salvo in Download > Mulo, e se ricompare torno a usarla.'**
  String get saveFolderUnavailable;

  /// Desktop: access denied to the folder under Downloads, so the finished files go to the engine's data folder, shown above.
  ///
  /// In it, this message translates to:
  /// **'Non posso scrivere nella cartella Download, quindi salvo qui. Se mi dai l\'accesso, al prossimo avvio torno a usarla.'**
  String get saveFolderDownloadsUnavailable;

  /// Desktop: the record of the copies made cannot be read, and the copies are halted so as not to duplicate every file.
  ///
  /// In it, this message translates to:
  /// **'Non riesco a leggere l\'elenco delle copie già fatte: per non rifarle tutte, per ora non ne faccio. I file finiti restano nella cartella del motore.'**
  String get saveFolderCopiesHalted;

  /// SnackBar: the chosen folder cannot be used (Android did not grant the permission; on the desktop it is not writable or is inside the engine's data folder).
  ///
  /// In it, this message translates to:
  /// **'Non posso usare questa cartella: scegline un\'altra.'**
  String get saveFolderChooseFailed;

  /// Title of the free-space row until the engine's settings are read: without a switch, the stop's title would promise a state nobody knows.
  ///
  /// In it, this message translates to:
  /// **'Spazio per i download'**
  String get settingsDiskSpaceTitle;

  /// Switch of the stop of downloads below the free-space threshold.
  ///
  /// In it, this message translates to:
  /// **'Mi fermo se lo spazio finisce'**
  String get settingsDiskStopTitle;

  /// Subtitle of the low-space stop switch, when it is on: the free space and the fixed threshold read from the engine.
  ///
  /// In it, this message translates to:
  /// **'Spazio libero: {free}. Mi fermo se ne restano meno di {threshold}.'**
  String settingsDiskStopSubtitle(String free, String threshold);

  /// Dialog before turning off the low-space stop.
  ///
  /// In it, this message translates to:
  /// **'Togliere il limite di spazio?'**
  String get diskStopOffTitle;

  /// Body of the dialog before turning off the low-space stop.
  ///
  /// In it, this message translates to:
  /// **'Senza limite posso riempire tutto lo spazio libero: le altre app smetterebbero di funzionare bene, e i file che sto scaricando potrebbero rovinarsi.'**
  String get diskStopOffBody;

  /// Confirm: turns off the low-space stop.
  ///
  /// In it, this message translates to:
  /// **'Togli il limite'**
  String get diskStopOffConfirm;

  /// Cancel: the low-space stop stays on.
  ///
  /// In it, this message translates to:
  /// **'Lascia acceso'**
  String get diskStopOffKeep;

  /// Title of the speed profiles section.
  ///
  /// In it, this message translates to:
  /// **'Velocità'**
  String get settingsSpeedSectionTitle;

  /// Hint of the speed profiles section.
  ///
  /// In it, this message translates to:
  /// **'Tocca per cambiare'**
  String get settingsSpeedTapHint;

  /// Title of the maximum speed profile.
  ///
  /// In it, this message translates to:
  /// **'Massima velocità'**
  String get speedProfileMaxTitle;

  /// Badge of the default profile.
  ///
  /// In it, this message translates to:
  /// **'Predefinito'**
  String get speedProfileMaxBadge;

  /// Description of the maximum speed profile.
  ///
  /// In it, this message translates to:
  /// **'Scarico più in fretta che posso, senza limiti.'**
  String get speedProfileMaxBody;

  /// Title of the balanced speed profile.
  ///
  /// In it, this message translates to:
  /// **'Bilanciata'**
  String get speedProfileBalancedTitle;

  /// Description of the balanced speed profile.
  ///
  /// In it, this message translates to:
  /// **'Vado più piano, per lasciare spazio alle altre cose che fai su Internet.'**
  String get speedProfileBalancedBody;

  /// Title of the night speed profile.
  ///
  /// In it, this message translates to:
  /// **'Leggera'**
  String get speedProfileNightTitle;

  /// Description of the night speed profile.
  ///
  /// In it, this message translates to:
  /// **'Scarico piano, per non disturbare chi usa la tua stessa connessione.'**
  String get speedProfileNightBody;

  /// Title of the section about the mobile network.
  ///
  /// In it, this message translates to:
  /// **'Dati mobili'**
  String get settingsMobileDataSectionTitle;

  /// Title of the Wi-Fi only switch.
  ///
  /// In it, this message translates to:
  /// **'Scarica solo con Wi-Fi'**
  String get settingsWifiOnlyTitle;

  /// Subtitle of the Wi-Fi only switch.
  ///
  /// In it, this message translates to:
  /// **'Così non consumo i giga del tuo abbonamento'**
  String get settingsWifiOnlySubtitle;

  /// Title of the background keep-alive switch (iOS: a silent audio session while downloading).
  ///
  /// In it, this message translates to:
  /// **'Continua a scaricare a schermo spento'**
  String get settingsKeepAliveTitle;

  /// Subtitle of the background keep-alive switch: honest about its cost and its limits (docs/plans/ios.md, section 3).
  ///
  /// In it, this message translates to:
  /// **'Tengo il motore acceso con un audio silenzioso. Consuma molta più batteria, e iOS può fermarlo lo stesso, per esempio durante una chiamata.'**
  String get settingsKeepAliveSubtitle;

  /// The Download button when the server says the file has already been downloaded.
  ///
  /// In it, this message translates to:
  /// **'Già scaricato'**
  String get actionDownloadAlreadyHave;

  /// Error SnackBar of the Download button.
  ///
  /// In it, this message translates to:
  /// **'Non sono riuscito ad avviare il download. Riprova tra poco.'**
  String get downloadStartFailed;

  /// Positive outcome of a link pasted into the search.
  ///
  /// In it, this message translates to:
  /// **'Fatto: trovi il file nella scheda Download.'**
  String get linkAccepted;

  /// The daemon rejected the link (207 with ok:false).
  ///
  /// In it, this message translates to:
  /// **'Non riesco a usare questo link: controlla che sia completo. Forse il file è già tra i tuoi download.'**
  String get linkRejected;

  /// Status pill when the local daemon does not answer.
  ///
  /// In it, this message translates to:
  /// **'Non risponde'**
  String get statusPillUnavailable;

  /// Status pill before the first read from the daemon.
  ///
  /// In it, this message translates to:
  /// **'In avvio'**
  String get statusPillStarting;

  /// The transport does not reach the local daemon.
  ///
  /// In it, this message translates to:
  /// **'Il motore non risponde: continuo a riprovare, non devi fare nulla.'**
  String get errorEngineNotResponding;

  /// Title: at least one network connected, in any way.
  ///
  /// In it, this message translates to:
  /// **'Connesso'**
  String get networkOptimalTitle;

  /// Body: at least one network connected, in any way.
  ///
  /// In it, this message translates to:
  /// **'Sei collegato: puoi cercare e scaricare.'**
  String get networkOptimalBody;

  /// Title: connecting.
  ///
  /// In it, this message translates to:
  /// **'Mi sto collegando'**
  String get networkConnectingTitle;

  /// Body: connecting.
  ///
  /// In it, this message translates to:
  /// **'Sto cercando altre persone a cui collegarmi: non devi fare niente, ci vuole un attimo.'**
  String get networkConnectingBody;

  /// Title: no network connected.
  ///
  /// In it, this message translates to:
  /// **'Non sei collegato'**
  String get networkDisconnectedTitle;

  /// Body: no network connected, with what to do.
  ///
  /// In it, this message translates to:
  /// **'Ora non puoi cercare né scaricare. Controlla la connessione a Internet, poi tocca «Riprova a collegarti» qui sotto.'**
  String get networkDisconnectedBody;

  /// Title: the local daemon does not answer.
  ///
  /// In it, this message translates to:
  /// **'Il motore non risponde'**
  String get networkUnavailableTitle;

  /// Body: the local daemon does not answer, with what to do.
  ///
  /// In it, this message translates to:
  /// **'Continuo a riprovare. Se non si sblocca, chiudi l\'app e riaprila.'**
  String get networkUnavailableBody;

  /// Title: no read has succeeded yet.
  ///
  /// In it, this message translates to:
  /// **'Sto avviando il motore'**
  String get networkStartingTitle;

  /// Body: no read has succeeded yet.
  ///
  /// In it, this message translates to:
  /// **'Non devi fare niente: ci vuole un attimo.'**
  String get networkStartingBody;

  /// A number the daemon did not report: a dash is better than an invented number.
  ///
  /// In it, this message translates to:
  /// **'—'**
  String get valueUnknown;

  /// Global counter, abbreviated according to the language.
  ///
  /// In it, this message translates to:
  /// **'{value}'**
  String worldCounter(int value);

  /// Speed in kilobytes per second.
  ///
  /// In it, this message translates to:
  /// **'{value} KB/s'**
  String speedKilobytes(int value);

  /// Speed in megabytes per second.
  ///
  /// In it, this message translates to:
  /// **'{value} MB/s'**
  String speedMegabytes(double value);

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

  /// Free-space threshold below a gigabyte.
  ///
  /// In it, this message translates to:
  /// **'{value} MB'**
  String storageMegabytes(int value);

  /// Free-space threshold in gigabytes, with the decimals if there are any.
  ///
  /// In it, this message translates to:
  /// **'{value} GB'**
  String storageGigabytes(double value);

  /// A count on its own (badge, selector, groups)
  ///
  /// In it, this message translates to:
  /// **'{count}'**
  String itemCount(int count);

  /// Outcome of the reconnect button: the engine accepted, nothing more is promised.
  ///
  /// In it, this message translates to:
  /// **'Ci riprovo: lo stato qui sopra si aggiorna da solo.'**
  String get reconnectRequested;

  /// Outcome of the button when there is nothing to reconnect.
  ///
  /// In it, this message translates to:
  /// **'Sei già collegato: non serve fare altro.'**
  String get reconnectNotNeeded;

  /// The reconnect button failed.
  ///
  /// In it, this message translates to:
  /// **'Non ci sono riuscito: riprova tra poco.'**
  String get reconnectFailed;

  /// State hashing.
  ///
  /// In it, this message translates to:
  /// **'Sto controllando il file'**
  String get downloadStatusHashing;

  /// State allocating.
  ///
  /// In it, this message translates to:
  /// **'Sto preparando lo spazio per il file'**
  String get downloadStatusAllocating;

  /// State completing.
  ///
  /// In it, this message translates to:
  /// **'Quasi finito: sto salvando il file'**
  String get downloadStatusCompleting;

  /// State erroneous.
  ///
  /// In it, this message translates to:
  /// **'Questo file si è bloccato per un errore. Annullalo e cercalo di nuovo.'**
  String get downloadStatusErroneous;

  /// State insufficient_disk.
  ///
  /// In it, this message translates to:
  /// **'Spazio quasi finito: libera spazio, poi tocca Riprendi. Puoi anche togliere dalla lista i file finiti con la X.'**
  String get downloadStatusInsufficientDisk;

  /// State unknown.
  ///
  /// In it, this message translates to:
  /// **'Non riesco a capire a che punto è questo file. Prova ad aggiornare.'**
  String get downloadStatusUnknown;

  /// Error state of the downloads list, above the Retry button.
  ///
  /// In it, this message translates to:
  /// **'Non riesco a leggere l\'elenco dei download.'**
  String get downloadsLoadFailed;

  /// Error SnackBar of pause, resume and cancel.
  ///
  /// In it, this message translates to:
  /// **'Non ci sono riuscito. Riprova tra poco.'**
  String get downloadActionFailed;

  /// The X on a completed download: removes only that one.
  ///
  /// In it, this message translates to:
  /// **'Togli dall\'elenco'**
  String get actionRemoveFromList;

  /// The X on an unfinished download.
  ///
  /// In it, this message translates to:
  /// **'Annulla il download'**
  String get actionCancelDownload;

  /// Title of the cancel confirmation.
  ///
  /// In it, this message translates to:
  /// **'Annullare questo download?'**
  String get cancelDownloadTitle;

  /// Body of the cancel confirmation.
  ///
  /// In it, this message translates to:
  /// **'Smetto di scaricare «{name}» e cancello la parte già arrivata.'**
  String cancelDownloadBody(String name);

  /// Confirms the cancellation.
  ///
  /// In it, this message translates to:
  /// **'Sì, annulla'**
  String get cancelDownloadConfirm;

  /// Gives up the cancellation.
  ///
  /// In it, this message translates to:
  /// **'No, continua'**
  String get cancelDownloadKeep;

  /// Loading the preferences failed.
  ///
  /// In it, this message translates to:
  /// **'Non riesco a leggere le impostazioni.'**
  String get preferencesLoadFailed;

  /// The PATCH of the preferences failed.
  ///
  /// In it, this message translates to:
  /// **'Non sono riuscito a salvare la modifica. Riprova tra poco.'**
  String get settingsSaveFailed;

  /// Sort indicator: true because the order follows how many people have the file.
  ///
  /// In it, this message translates to:
  /// **'Prima i più facili da scaricare'**
  String get searchSortMostAvailableFirst;

  /// Availability of a result: many people have the file.
  ///
  /// In it, this message translates to:
  /// **'Lo hanno in tanti'**
  String get availabilityHigh;

  /// Availability of a result: few people have the file.
  ///
  /// In it, this message translates to:
  /// **'Lo hanno in pochi'**
  String get availabilityLow;

  /// Availability of a result with no sources.
  ///
  /// In it, this message translates to:
  /// **'Per ora non lo ha nessuno'**
  String get availabilityNone;

  /// File type of a result.
  ///
  /// In it, this message translates to:
  /// **'Video'**
  String get fileTypeVideo;

  /// File type of a result.
  ///
  /// In it, this message translates to:
  /// **'Musica o audio'**
  String get fileTypeAudio;

  /// File type of a result.
  ///
  /// In it, this message translates to:
  /// **'Immagine'**
  String get fileTypePicture;

  /// File type of a result: `.txt`, `.pdf`, `.epub`.
  ///
  /// In it, this message translates to:
  /// **'Testo o libro'**
  String get fileTypeText;

  /// File type of a result.
  ///
  /// In it, this message translates to:
  /// **'Programma'**
  String get fileTypeProgram;

  /// File type of a result.
  ///
  /// In it, this message translates to:
  /// **'Archivio compresso'**
  String get fileTypeArchive;

  /// File type of a result: `.iso` and the like.
  ///
  /// In it, this message translates to:
  /// **'Immagine di un disco'**
  String get fileTypeDiscImage;

  /// File type the engine does not recognise.
  ///
  /// In it, this message translates to:
  /// **'File'**
  String get fileTypeUnknown;

  /// Type of a result that is an eMule collection (`.emulecollection`): a list of ed2k links, not the files.
  ///
  /// In it, this message translates to:
  /// **'Elenco di link'**
  String get fileTypeLinkList;

  /// Line on the card of an eMule collection: explains why it weighs a few KB and that the app does not open it.
  ///
  /// In it, this message translates to:
  /// **'Contiene solo i link ai file, non i file.'**
  String get linkListExplanation;

  /// Title of the group of completed files of this type, in the Downloads tab.
  ///
  /// In it, this message translates to:
  /// **'Video'**
  String get completedGroupVideo;

  /// Title of the group of completed files of this type, in the Downloads tab.
  ///
  /// In it, this message translates to:
  /// **'Musica e audio'**
  String get completedGroupAudio;

  /// Title of the group of completed files of this type, in the Downloads tab.
  ///
  /// In it, this message translates to:
  /// **'Immagini'**
  String get completedGroupPicture;

  /// Title of the group of completed files of this type, in the Downloads tab.
  ///
  /// In it, this message translates to:
  /// **'Testi e libri'**
  String get completedGroupText;

  /// Title of the group of completed files of this type, in the Downloads tab.
  ///
  /// In it, this message translates to:
  /// **'Programmi'**
  String get completedGroupProgram;

  /// Title of the group of completed files of this type, in the Downloads tab.
  ///
  /// In it, this message translates to:
  /// **'Archivi compressi'**
  String get completedGroupArchive;

  /// Title of the group of completed files of this type, in the Downloads tab.
  ///
  /// In it, this message translates to:
  /// **'Immagini di dischi'**
  String get completedGroupDiscImage;

  /// Title of the group of completed files of this type, in the Downloads tab.
  ///
  /// In it, this message translates to:
  /// **'Altri file'**
  String get completedGroupOther;

  /// Above the results, while the search goes on.
  ///
  /// In it, this message translates to:
  /// **'Sto ancora cercando…'**
  String get searchStillRunning;

  /// The engine closed the search: the results are shown but can no longer be downloaded.
  ///
  /// In it, this message translates to:
  /// **'Questa ricerca è scaduta: rifalla per scaricare da qui.'**
  String get searchClosedNote;

  /// Runs a closed search again.
  ///
  /// In it, this message translates to:
  /// **'Cerca di nuovo'**
  String get actionSearchAgain;

  /// Before starting a download, if there is not enough space. The number accounts for the copy in the Download folder.
  ///
  /// In it, this message translates to:
  /// **'Questo file non ci sta: servono circa {size} liberi. Libera spazio e riprova: puoi anche togliere dalla lista i file finiti con la X.'**
  String fileDoesNotFit(String size);

  /// Subtitle of the sending card: the measured speed.
  ///
  /// In it, this message translates to:
  /// **'Ora stai inviando a {speed}'**
  String uploadsSending(String speed);

  /// Subtitle of the sending card at zero speed.
  ///
  /// In it, this message translates to:
  /// **'Ora non stai inviando niente'**
  String get uploadsIdle;

  /// Line in the Downloads tab; in the settings, subtitle of the low-space stop when it is off or not read yet.
  ///
  /// In it, this message translates to:
  /// **'Spazio libero: {size}'**
  String storageFreeLabel(String size);

  /// Time left, from the moving average.
  ///
  /// In it, this message translates to:
  /// **'Manca meno di un minuto'**
  String get downloadEtaUnderMinute;

  /// Time left rounded to 5 minutes.
  ///
  /// In it, this message translates to:
  /// **'Mancano circa {count} minuti'**
  String downloadEtaMinutes(int count);

  /// Time left in hours.
  ///
  /// In it, this message translates to:
  /// **'{count, plural, =1{Manca circa 1 ora} other{Mancano circa {count} ore}}'**
  String downloadEtaHours(int count);

  /// Time left in days.
  ///
  /// In it, this message translates to:
  /// **'{count, plural, =1{Manca circa 1 giorno} other{Mancano circa {count} giorni}}'**
  String downloadEtaDays(int count);

  /// Beyond a month no number is given.
  ///
  /// In it, this message translates to:
  /// **'Ci vorrà molto tempo: più di un mese'**
  String get downloadEtaVeryLong;

  /// Outcome of the button when a network is already connecting.
  ///
  /// In it, this message translates to:
  /// **'Sto già provando a collegarmi: aspetta un attimo.'**
  String get reconnectAlreadyConnecting;

  /// Pill: amuleapi answers but is not attached to amuled (`ec_connected:false`).
  ///
  /// In it, this message translates to:
  /// **'Non pronto'**
  String get statusPillNotReady;

  /// Title: `ec_connected:false`, it is not a matter of the Internet.
  ///
  /// In it, this message translates to:
  /// **'Il motore non è pronto'**
  String get networkNotReadyTitle;

  /// Body: `ec_connected:false`.
  ///
  /// In it, this message translates to:
  /// **'Aspetta un attimo. Se non si sblocca, chiudi l\'app e riaprila.'**
  String get networkNotReadyBody;

  /// No description provided for @exportPreparing.
  ///
  /// In it, this message translates to:
  /// **'Sto preparando il file'**
  String get exportPreparing;

  /// No description provided for @exportReady.
  ///
  /// In it, this message translates to:
  /// **'Pronto: è nella cartella di salvataggio'**
  String get exportReady;

  /// No description provided for @exportNoSpace.
  ///
  /// In it, this message translates to:
  /// **'Non c\'è spazio per copiarlo. Libera qualcosa sul telefono: poi riprovo da solo.'**
  String get exportNoSpace;

  /// No description provided for @exportFailed.
  ///
  /// In it, this message translates to:
  /// **'Non sono riuscito a copiarlo. Riprovo da solo.'**
  String get exportFailed;

  /// No description provided for @actionOpenFile.
  ///
  /// In it, this message translates to:
  /// **'Apri'**
  String get actionOpenFile;

  /// Desktop: shows the finished file in its folder, in the system's file manager (the Finder on macOS).
  ///
  /// In it, this message translates to:
  /// **'Mostra nella cartella'**
  String get actionShowInFolder;

  /// No description provided for @openNoApp.
  ///
  /// In it, this message translates to:
  /// **'Non trovo un\'app che apra questo file'**
  String get openNoApp;

  /// No description provided for @openMissing.
  ///
  /// In it, this message translates to:
  /// **'Il file non è più nella cartella di salvataggio'**
  String get openMissing;

  /// No description provided for @openNotAllowed.
  ///
  /// In it, this message translates to:
  /// **'Per sicurezza questo tipo di file non lo apro da qui: lo trovi nella cartella.'**
  String get openNotAllowed;

  /// No description provided for @removeCompletedTitle.
  ///
  /// In it, this message translates to:
  /// **'Togliere dalla lista?'**
  String get removeCompletedTitle;

  /// No description provided for @removeCompletedBody.
  ///
  /// In it, this message translates to:
  /// **'Il file resta nella cartella di salvataggio. Smetto di condividerlo con gli altri.'**
  String get removeCompletedBody;

  /// No description provided for @removeCompletedConfirm.
  ///
  /// In it, this message translates to:
  /// **'Sì, togli'**
  String get removeCompletedConfirm;

  /// No description provided for @removeCompletedKeep.
  ///
  /// In it, this message translates to:
  /// **'No, lascia'**
  String get removeCompletedKeep;

  /// No description provided for @removeNotConfirmed.
  ///
  /// In it, this message translates to:
  /// **'Non riesco a controllare la copia nella cartella di salvataggio: non tolgo niente. Riprova tra poco.'**
  String get removeNotConfirmed;

  /// No description provided for @removeOnlyCopyTitle.
  ///
  /// In it, this message translates to:
  /// **'Cancellare il file?'**
  String get removeOnlyCopyTitle;

  /// No description provided for @removeOnlyCopyBody.
  ///
  /// In it, this message translates to:
  /// **'Nella cartella di salvataggio non trovo una copia di questo file: togliendolo dalla lista lo cancello anche dal disco, e smetto di condividerlo.'**
  String get removeOnlyCopyBody;

  /// No description provided for @removeOnlyCopyConfirm.
  ///
  /// In it, this message translates to:
  /// **'Sì, cancella'**
  String get removeOnlyCopyConfirm;

  /// No description provided for @removeCopyGone.
  ///
  /// In it, this message translates to:
  /// **'La copia nella cartella di salvataggio non c\'è più: non tolgo niente. Tocca di nuovo la X se vuoi cancellare il file.'**
  String get removeCopyGone;

  /// No description provided for @statusPillWaitingWifi.
  ///
  /// In it, this message translates to:
  /// **'Aspetto il Wi-Fi'**
  String get statusPillWaitingWifi;

  /// No description provided for @waitingWifiTitle.
  ///
  /// In it, this message translates to:
  /// **'Aspetto il Wi-Fi: poi riparto da solo'**
  String get waitingWifiTitle;

  /// No description provided for @waitingWifiBody.
  ///
  /// In it, this message translates to:
  /// **'Il telefono è sui dati mobili: non devi fare niente. Anche l\'hotspot di un altro telefono conta come dati mobili.'**
  String get waitingWifiBody;

  /// No description provided for @downloadWaitingWifi.
  ///
  /// In it, this message translates to:
  /// **'Aspetto il Wi-Fi'**
  String get downloadWaitingWifi;

  /// No description provided for @statusPillStopped.
  ///
  /// In it, this message translates to:
  /// **'Fermo'**
  String get statusPillStopped;

  /// No description provided for @engineStoppedTitle.
  ///
  /// In it, this message translates to:
  /// **'Il motore è fermo'**
  String get engineStoppedTitle;

  /// No description provided for @engineStoppedBody.
  ///
  /// In it, this message translates to:
  /// **'L\'hai fermato tu: non scarica e non invia file. Resta fermo finché non tocchi «Riavvia».'**
  String get engineStoppedBody;

  /// No description provided for @downloadEngineStopped.
  ///
  /// In it, this message translates to:
  /// **'Fermo'**
  String get downloadEngineStopped;

  /// No description provided for @statusPillFailed.
  ///
  /// In it, this message translates to:
  /// **'Non parte'**
  String get statusPillFailed;

  /// No description provided for @engineFailedTitle.
  ///
  /// In it, this message translates to:
  /// **'Il motore non riesce a partire'**
  String get engineFailedTitle;

  /// No description provided for @engineFailedMissingBinaries.
  ///
  /// In it, this message translates to:
  /// **'Manca una parte dell\'app. Prova a reinstallarla.'**
  String get engineFailedMissingBinaries;

  /// No description provided for @engineFailedGaveUp.
  ///
  /// In it, this message translates to:
  /// **'Ci ho provato più volte, ma non riesco.'**
  String get engineFailedGaveUp;

  /// No description provided for @engineFailedStorage.
  ///
  /// In it, this message translates to:
  /// **'Non riesco a raggiungere la memoria in cui tengo i file. Controlla la scheda di memoria.'**
  String get engineFailedStorage;

  /// No description provided for @engineFailedRefused.
  ///
  /// In it, this message translates to:
  /// **'Qualcosa sul dispositivo non ha lasciato partire il motore.'**
  String get engineFailedRefused;

  /// No description provided for @engineFailedPortInUse.
  ///
  /// In it, this message translates to:
  /// **'Un altro programma occupa la porta che serve al motore. Chiudi quel programma, poi chiudi l\'app e riaprila.'**
  String get engineFailedPortInUse;

  /// No description provided for @engineFailedStaleLock.
  ///
  /// In it, this message translates to:
  /// **'Nella cartella dei dati del motore c\'è un file muleLock lasciato da un altro avvio, e non riesco a provare che sia mio. Se il motore non è acceso altrove, cancella quel file, poi chiudi l\'app e riaprila.'**
  String get engineFailedStaleLock;

  /// No description provided for @engineFailedAdviceRestart.
  ///
  /// In it, this message translates to:
  /// **'Tocca «Riavvia».'**
  String get engineFailedAdviceRestart;

  /// No description provided for @engineFailedAdviceReopen.
  ///
  /// In it, this message translates to:
  /// **'Chiudi l\'app e riaprila.'**
  String get engineFailedAdviceReopen;

  /// Why the engine does not start (engineFailedGaveUp, engineFailedRefused, engineFailedStorage) and what to do: engineFailedAdviceRestart where there is the «Riavvia» button, engineFailedAdviceReopen where there is not (the desktop).
  ///
  /// In it, this message translates to:
  /// **'{reason} {advice}'**
  String engineFailedBody(String reason, String advice);

  /// No description provided for @actionRestartEngine.
  ///
  /// In it, this message translates to:
  /// **'Riavvia'**
  String get actionRestartEngine;

  /// No description provided for @wifiOnlyOffWarning.
  ///
  /// In it, this message translates to:
  /// **'Attenzione: ora posso consumare i dati mobili.'**
  String get wifiOnlyOffWarning;

  /// No description provided for @searchStillConnecting.
  ///
  /// In it, this message translates to:
  /// **'Mi sto ancora collegando: riprova tra poco.'**
  String get searchStillConnecting;

  /// No description provided for @errorEngineTryAgain.
  ///
  /// In it, this message translates to:
  /// **'Il motore non risponde. Riprova tra poco.'**
  String get errorEngineTryAgain;

  /// No description provided for @removeCopyMissing.
  ///
  /// In it, this message translates to:
  /// **'La copia nella cartella di salvataggio non c\'è più: la sto rifacendo. Il file resta qui.'**
  String get removeCopyMissing;

  /// No description provided for @removeDifferentFile.
  ///
  /// In it, this message translates to:
  /// **'Questo file non è quello che ho copiato: non lo tolgo.'**
  String get removeDifferentFile;

  /// No description provided for @openRecopying.
  ///
  /// In it, this message translates to:
  /// **'La copia nella cartella di salvataggio non c\'è più: la sto rifacendo.'**
  String get openRecopying;

  /// No description provided for @exportWaitingEngine.
  ///
  /// In it, this message translates to:
  /// **'Lo copio nella cartella quando riavvii il motore'**
  String get exportWaitingEngine;

  /// No description provided for @meteredWifiTitle.
  ///
  /// In it, this message translates to:
  /// **'Questo Wi-Fi conta i dati'**
  String get meteredWifiTitle;

  /// No description provided for @meteredWifiBody.
  ///
  /// In it, this message translates to:
  /// **'È come l\'hotspot di un telefono, quindi i download aspettano. Se per te va bene, spegni «Scarica solo con Wi-Fi».'**
  String get meteredWifiBody;

  /// No description provided for @actionOpenWifiSwitch.
  ///
  /// In it, this message translates to:
  /// **'Vai all\'interruttore'**
  String get actionOpenWifiSwitch;

  /// No description provided for @settingsEngineSectionTitle.
  ///
  /// In it, this message translates to:
  /// **'Motore'**
  String get settingsEngineSectionTitle;

  /// No description provided for @settingsSharingNote.
  ///
  /// In it, this message translates to:
  /// **'Mentre è attivo, il motore invia agli altri i pezzi dei file che hai scaricato: questa rete funziona così.'**
  String get settingsSharingNote;

  /// No description provided for @actionStopEngine.
  ///
  /// In it, this message translates to:
  /// **'Ferma il motore'**
  String get actionStopEngine;

  /// No description provided for @notificationsOffNote.
  ///
  /// In it, this message translates to:
  /// **'Gli avvisi sono spenti: non ti dico quando un file è pronto. Lo vedi comunque nella scheda Download.'**
  String get notificationsOffNote;

  /// No description provided for @actionOpenSystemSettings.
  ///
  /// In it, this message translates to:
  /// **'Apri le impostazioni'**
  String get actionOpenSystemSettings;

  /// No description provided for @fileReadyOfferTitle.
  ///
  /// In it, this message translates to:
  /// **'Vuoi un avviso quando un file è pronto?'**
  String get fileReadyOfferTitle;

  /// No description provided for @fileReadyOfferBody.
  ///
  /// In it, this message translates to:
  /// **'Il telefono ti chiederà il permesso. Serve solo per questo, e funziono anche senza.'**
  String get fileReadyOfferBody;

  /// No description provided for @fileReadyOfferAccept.
  ///
  /// In it, this message translates to:
  /// **'Sì, avvisami'**
  String get fileReadyOfferAccept;

  /// No description provided for @fileReadyOfferDecline.
  ///
  /// In it, this message translates to:
  /// **'No, grazie'**
  String get fileReadyOfferDecline;

  /// No description provided for @downloadStatusStoppedBelow.
  ///
  /// In it, this message translates to:
  /// **'Spazio quasi finito: mi fermo se restano meno di {size}. Libera spazio, poi tocca Riprendi. Puoi anche togliere dalla lista i file finiti con la X.'**
  String downloadStatusStoppedBelow(String size);

  /// SnackBar: the native side did not accept the change of a switch («solo Wi-Fi», the background keep-alive).
  ///
  /// In it, this message translates to:
  /// **'Non sono riuscito a cambiare l\'impostazione: resta com\'era. Riprova tra poco.'**
  String get wifiOnlyRefused;

  /// Title of the card when the bandwidth limits match no profile.
  ///
  /// In it, this message translates to:
  /// **'Limiti personalizzati'**
  String get speedProfileCustomTitle;

  /// Description of the custom limits, with the real values read from the engine.
  ///
  /// In it, this message translates to:
  /// **'Impostati altrove: in arrivo {down}, in uscita {up}. Tocca un profilo per cambiarli.'**
  String speedProfileCustomBody(String down, String up);

  /// A bandwidth limit of zero: unlimited. Goes inside speedProfileCustomBody.
  ///
  /// In it, this message translates to:
  /// **'nessun limite'**
  String get speedLimitNone;

  /// The engine refuses an action (409 download_completed) because the download is already complete.
  ///
  /// In it, this message translates to:
  /// **'Questo file è già finito: lo trovi tra i Finiti.'**
  String get conflictDownloadCompleted;

  /// The engine refuses an action (409 download_hashing) because it is verifying the file.
  ///
  /// In it, this message translates to:
  /// **'Sto ancora controllando questo file. Riprova tra poco.'**
  String get conflictDownloadHashing;

  /// The engine refuses an action (409 selection_changed): the file changed between the read and the confirmation.
  ///
  /// In it, this message translates to:
  /// **'Nel frattempo il file è cambiato. Riprova.'**
  String get conflictSelectionChanged;

  /// The whole privacy note: privacyFooterLead, which the UI highlights, and privacyFooterBody.
  ///
  /// In it, this message translates to:
  /// **'{lead} {body}'**
  String privacyFooter(String lead, String body);

  /// How much of a download has arrived, under the file name.
  ///
  /// In it, this message translates to:
  /// **'{done} di {total} • {percent}'**
  String downloadProgressLine(String done, String total, double percent);

  /// Line in the Downloads tab when the engine stops at a threshold.
  ///
  /// In it, this message translates to:
  /// **'Spazio libero: {size}. I download si fermano se ne restano meno di {threshold}.'**
  String storageFreeStopsBelow(String size, String threshold);

  /// An incoming speed, with the arrow.
  ///
  /// In it, this message translates to:
  /// **'↓ {speed}'**
  String speedDown(String speed);

  /// An outgoing speed, with the arrow.
  ///
  /// In it, this message translates to:
  /// **'↑ {speed}'**
  String speedUp(String speed);

  /// Title of the section with the server list, in the technical details.
  ///
  /// In it, this message translates to:
  /// **'Server eD2k'**
  String get serversTitle;

  /// Note under the servers' title: the priority is not changed by hand.
  ///
  /// In it, this message translates to:
  /// **'La priorità di ogni server la scelgo da solo, in base a quanti utenti ha e a quanto risponde in fretta.'**
  String get serversAutoPriorityNote;

  /// Label of a server at high priority.
  ///
  /// In it, this message translates to:
  /// **'Priorità alta'**
  String get serverPriorityHigh;

  /// Label of a server at normal priority.
  ///
  /// In it, this message translates to:
  /// **'Priorità normale'**
  String get serverPriorityNormal;

  /// Label of a server at low priority.
  ///
  /// In it, this message translates to:
  /// **'Priorità bassa'**
  String get serverPriorityLow;

  /// Mark on the server the engine is connected to.
  ///
  /// In it, this message translates to:
  /// **'Collegato'**
  String get serverConnectedBadge;

  /// A server's numbers; an unknown value is a dash.
  ///
  /// In it, this message translates to:
  /// **'Utenti {users} · File {files} · Ping {ping}'**
  String serverStatsLine(String users, String files, String ping);

  /// A server's ping in milliseconds.
  ///
  /// In it, this message translates to:
  /// **'{ms} ms'**
  String serverPingValue(int ms);

  /// Button: connect to this server.
  ///
  /// In it, this message translates to:
  /// **'Collegati'**
  String get actionConnectToServer;

  /// Button: remove this server from the list.
  ///
  /// In it, this message translates to:
  /// **'Togli'**
  String get actionRemoveServer;

  /// Title of the confirmation before removing a server.
  ///
  /// In it, this message translates to:
  /// **'Togliere questo server?'**
  String get removeServerTitle;

  /// Text of the confirmation before removing a server.
  ///
  /// In it, this message translates to:
  /// **'«{name}» non sarà più nella lista. Puoi sempre aggiungerlo di nuovo.'**
  String removeServerBody(String name);

  /// Button that cancels the removal of a server.
  ///
  /// In it, this message translates to:
  /// **'No, tienilo'**
  String get removeServerKeep;

  /// Button that confirms the removal of a server.
  ///
  /// In it, this message translates to:
  /// **'Sì, togli'**
  String get removeServerConfirm;

  /// The server list is empty.
  ///
  /// In it, this message translates to:
  /// **'Nessun server nella lista.'**
  String get serverListEmpty;

  /// Button and title of the dialog that adds a server.
  ///
  /// In it, this message translates to:
  /// **'Aggiungi un server'**
  String get actionAddServer;

  /// Field of the address of a server or a node.
  ///
  /// In it, this message translates to:
  /// **'Indirizzo (IP:porta)'**
  String get serverAddressLabel;

  /// Example in the address field.
  ///
  /// In it, this message translates to:
  /// **'203.0.113.5:4661'**
  String get serverAddressHint;

  /// Error under an address that is not IP:port.
  ///
  /// In it, this message translates to:
  /// **'Scrivi un IP e una porta, per esempio 203.0.113.5:4661.'**
  String get serverAddressInvalid;

  /// Field of the name of a server to add.
  ///
  /// In it, this message translates to:
  /// **'Nome (facoltativo)'**
  String get serverNameLabel;

  /// Button that confirms the addition.
  ///
  /// In it, this message translates to:
  /// **'Aggiungi'**
  String get actionAdd;

  /// Button that closes a dialog without doing anything.
  ///
  /// In it, this message translates to:
  /// **'Annulla'**
  String get actionCancel;

  /// Button that downloads a server.met.
  ///
  /// In it, this message translates to:
  /// **'Aggiorna la lista da un URL'**
  String get actionUpdateServerList;

  /// Field of the URL a list is downloaded from.
  ///
  /// In it, this message translates to:
  /// **'Indirizzo web (URL)'**
  String get urlLabel;

  /// Error under an invalid URL.
  ///
  /// In it, this message translates to:
  /// **'Scrivi un indirizzo che comincia con http:// o https://.'**
  String get urlInvalid;

  /// Button that confirms an update from a URL.
  ///
  /// In it, this message translates to:
  /// **'Aggiorna'**
  String get actionUpdate;

  /// After asking to connect to a server.
  ///
  /// In it, this message translates to:
  /// **'Provo a collegarmi a {name}.'**
  String serverConnectRequested(String name);

  /// After removing a server.
  ///
  /// In it, this message translates to:
  /// **'Server tolto dalla lista.'**
  String get serverRemoved;

  /// After adding a server.
  ///
  /// In it, this message translates to:
  /// **'Server aggiunto: comparirà nella lista fra poco.'**
  String get serverAdded;

  /// After asking to update the server list.
  ///
  /// In it, this message translates to:
  /// **'Download avviato: i server nuovi compariranno fra poco.'**
  String get serverListUpdateRequested;

  /// A refusal from the engine, with the reason written by the engine itself (not translated).
  ///
  /// In it, this message translates to:
  /// **'Il motore ha rifiutato: {reason}'**
  String engineRejectedReason(String reason);

  /// Title of the Kad section, in the technical details.
  ///
  /// In it, this message translates to:
  /// **'Rete Kad'**
  String get kadTitle;

  /// Button that downloads a nodes.dat.
  ///
  /// In it, this message translates to:
  /// **'Aggiorna i nodi da un URL'**
  String get actionUpdateKadNodes;

  /// Warning in the Kad nodes dialog.
  ///
  /// In it, this message translates to:
  /// **'Kad si ferma un momento e riparte con i nodi nuovi.'**
  String get updateKadNodesNote;

  /// After asking to update the Kad nodes.
  ///
  /// In it, this message translates to:
  /// **'Download avviato: Kad ripartirà con i nodi nuovi.'**
  String get kadNodesUpdateRequested;

  /// Button and title of the dialog that bootstraps Kad from a known node.
  ///
  /// In it, this message translates to:
  /// **'Avvia da un nodo'**
  String get actionBootstrapKad;

  /// After asking to bootstrap Kad from a node.
  ///
  /// In it, this message translates to:
  /// **'Richiesta inviata al nodo.'**
  String get kadBootstrapRequested;

  /// On the card of an audio/video download that can already be watched: opens the preview.
  ///
  /// In it, this message translates to:
  /// **'Anteprima'**
  String get actionPreview;

  /// Title of the preview screen.
  ///
  /// In it, this message translates to:
  /// **'Anteprima'**
  String get previewTitle;

  /// Under the player: explains that it is not watching the whole file.
  ///
  /// In it, this message translates to:
  /// **'È solo un\'anteprima, per capire se il file è quello giusto: si vede soltanto la parte già arrivata.'**
  String get previewNote;

  /// While the preview session opens.
  ///
  /// In it, this message translates to:
  /// **'Preparo l\'anteprima…'**
  String get previewOpening;

  /// Parts are missing without which no player starts: the beginning, or the index some formats keep at the end.
  ///
  /// In it, this message translates to:
  /// **'Aspetto i pezzi del file che servono per cominciare: parto appena arrivano.'**
  String get previewWaitingParts;

  /// The player is reading a missing part and waits for it to arrive.
  ///
  /// In it, this message translates to:
  /// **'Questo pezzo del file non è ancora arrivato: riparto da solo appena c\'è.'**
  String get previewHeld;

  /// The app went to the background while the preview was open: server and player stopped until it is resumed.
  ///
  /// In it, this message translates to:
  /// **'Ho fermato l\'anteprima quando sei uscito dall\'app.'**
  String get previewSuspended;

  /// Button that reopens the suspended preview.
  ///
  /// In it, this message translates to:
  /// **'Riprendi'**
  String get previewResume;

  /// A format the preview does not read.
  ///
  /// In it, this message translates to:
  /// **'Non so fare l\'anteprima di questo tipo di file.'**
  String get previewFailedUnsupported;

  /// The download was cancelled or removed while it was being watched.
  ///
  /// In it, this message translates to:
  /// **'Il download non c\'è più.'**
  String get previewFailedNotFound;

  /// The engine does not answer or the file does not open.
  ///
  /// In it, this message translates to:
  /// **'Non riesco a leggere il file adesso. Riprova tra poco.'**
  String get previewFailedUnavailable;

  /// Player button.
  ///
  /// In it, this message translates to:
  /// **'Riproduci'**
  String get previewPlay;

  /// Player button.
  ///
  /// In it, this message translates to:
  /// **'Pausa'**
  String get previewPause;

  /// Screen-reader label of the player's waiting indicator.
  ///
  /// In it, this message translates to:
  /// **'Sto caricando'**
  String get previewBuffering;

  /// Screen-reader label of the player's bar.
  ///
  /// In it, this message translates to:
  /// **'Posizione nel file: puoi saltare solo nei pezzi già arrivati'**
  String get previewSeekBar;

  /// Over the video: the player stopped with an error (a file that does not decode, or the player's security options not applied).
  ///
  /// In it, this message translates to:
  /// **'Non riesco a far partire questo file. Prova un altro punto, o riprova più tardi.'**
  String get previewPlayerError;

  /// An instant of the file in the player: minutes and seconds, already written as digits (the minutes without a thousands separator, the seconds on two digits).
  ///
  /// In it, this message translates to:
  /// **'{minutes}:{seconds}'**
  String previewTime(String minutes, String seconds);

  /// An instant of the file in the player, from one hour up: hours, minutes and seconds, already written as digits (the hours without a thousands separator, minutes and seconds on two digits).
  ///
  /// In it, this message translates to:
  /// **'{hours}:{minutes}:{seconds}'**
  String previewTimeHours(String hours, String minutes, String seconds);

  /// Button that closes a screen after an outcome or an error.
  ///
  /// In it, this message translates to:
  /// **'Chiudi'**
  String get actionClose;

  /// Title of the settings section on sharing the finished files with the paired devices, on the home network.
  ///
  /// In it, this message translates to:
  /// **'Condividi in casa'**
  String get lanSectionTitle;

  /// Title of the row with the home sharing switch.
  ///
  /// In it, this message translates to:
  /// **'Condividi i file finiti'**
  String get lanToggleTitle;

  /// Under the switch, when the phone is sharing.
  ///
  /// In it, this message translates to:
  /// **'Attiva: i dispositivi abbinati vedono i file finiti, sulla rete di casa.'**
  String get lanStateListening;

  /// Under the switch, when sharing is off.
  ///
  /// In it, this message translates to:
  /// **'Spenta: nessun dispositivo vede i tuoi file.'**
  String get lanStateOff;

  /// Under the switch, on but the service has not started yet.
  ///
  /// In it, this message translates to:
  /// **'Si sta avviando…'**
  String get lanStateStarting;

  /// Under the switch, on but without Wi-Fi.
  ///
  /// In it, this message translates to:
  /// **'In pausa: non sei collegato a un Wi-Fi.'**
  String get lanStateNoWifi;

  /// Under the switch, on but the Wi-Fi has no IPv4 address.
  ///
  /// In it, this message translates to:
  /// **'In pausa: questo Wi-Fi non mi dà un indirizzo che posso usare.'**
  String get lanStateNoIpv4;

  /// Under the switch: sharing stops on the networks where no pairing has succeeded.
  ///
  /// In it, this message translates to:
  /// **'In pausa: su questa rete non hai ancora abbinato un dispositivo.'**
  String get lanStateUnknownNetwork;

  /// Under the switch: another app holds the sharing port.
  ///
  /// In it, this message translates to:
  /// **'In pausa: la porta è occupata da un\'altra app.'**
  String get lanStateBindFailed;

  /// Note under the switch: sharing was turned on again with the engine stopped («Ferma» turns it off).
  ///
  /// In it, this message translates to:
  /// **'Il motore è fermo: condivido solo i file in casa.'**
  String get lanEngineStoppedNote;

  /// Note under the switch, while a paired device is playing a file.
  ///
  /// In it, this message translates to:
  /// **'Mentre guardi un file su un altro dispositivo, invio meno agli altri, così il video non si blocca.'**
  String get lanUploadLoweredNote;

  /// How a device is paired: from the computer, which shows a QR.
  ///
  /// In it, this message translates to:
  /// **'Per abbinare un computer o una TV, inquadra con la fotocamera il codice QR che mostrano.'**
  String get lanPairHint;

  /// Title of the list of paired devices.
  ///
  /// In it, this message translates to:
  /// **'Dispositivi abbinati'**
  String get lanClientsTitle;

  /// The list of paired devices is empty.
  ///
  /// In it, this message translates to:
  /// **'Non hai ancora abbinato nessun dispositivo.'**
  String get lanClientsEmpty;

  /// Under the name of a paired device: when. Names are not unique, the date tells them apart.
  ///
  /// In it, this message translates to:
  /// **'Abbinato il {date}'**
  String lanClientPairedOn(DateTime date);

  /// Accessible label of the button that removes a paired device.
  ///
  /// In it, this message translates to:
  /// **'Togli il dispositivo'**
  String get lanRevokeTooltip;

  /// Title of the dialog confirming the removal of a paired device; name is the name the device gave itself.
  ///
  /// In it, this message translates to:
  /// **'Togliere «{name}»?'**
  String lanRevokeTitle(String name);

  /// Body of the dialog confirming the removal of a paired device.
  ///
  /// In it, this message translates to:
  /// **'Non vedrà più i tuoi file. Per riaverlo dovrai abbinarlo di nuovo.'**
  String get lanRevokeBody;

  /// Button that confirms the removal of a paired device.
  ///
  /// In it, this message translates to:
  /// **'Togli'**
  String get lanRevokeConfirm;

  /// Title of the screen the computer's QR opens on the phone.
  ///
  /// In it, this message translates to:
  /// **'Abbina un dispositivo'**
  String get pairTitle;

  /// Under the name of the device asking to pair.
  ///
  /// In it, this message translates to:
  /// **'Vuoi che questo dispositivo veda i file finiti del telefono, sulla rete di casa?'**
  String get pairReadyQuestion;

  /// The address the phone will contact to pair; host is an IPv4.
  ///
  /// In it, this message translates to:
  /// **'Indirizzo: {host}'**
  String pairAddress(String host);

  /// Prominent warning when the pairing would happen on a network where no pairing has succeeded yet.
  ///
  /// In it, this message translates to:
  /// **'Questa rete è nuova: abbina solo se il codice è sul tuo schermo, adesso.'**
  String get pairUnknownNetworkWarning;

  /// Button that confirms the pairing.
  ///
  /// In it, this message translates to:
  /// **'Abbina'**
  String get pairAction;

  /// While the phone announces itself to the computer and waits for it to confirm.
  ///
  /// In it, this message translates to:
  /// **'Sto abbinando…'**
  String get pairInProgress;

  /// The pairing screen opened without a code to confirm.
  ///
  /// In it, this message translates to:
  /// **'Non c\'è nessun abbinamento da confermare.'**
  String get pairNoOffer;

  /// The QR's link was rejected.
  ///
  /// In it, this message translates to:
  /// **'Questo codice non funziona: inquadralo di nuovo.'**
  String get pairInvalid;

  /// The code's two minutes have passed.
  ///
  /// In it, this message translates to:
  /// **'Il codice è scaduto: fanne mostrare uno nuovo sull\'altro schermo.'**
  String get pairExpired;

  /// The feature does not exist on this device.
  ///
  /// In it, this message translates to:
  /// **'Su questo dispositivo la condivisione in casa non è disponibile.'**
  String get pairUnavailable;

  /// Sharing is off; below is the button that turns it on.
  ///
  /// In it, this message translates to:
  /// **'Per abbinare un dispositivo, accendi la condivisione in casa.'**
  String get pairSharingOff;

  /// Button that turns sharing on from the pairing screen.
  ///
  /// In it, this message translates to:
  /// **'Accendi la condivisione'**
  String get pairTurnOnSharing;

  /// The sharing service has not started yet.
  ///
  /// In it, this message translates to:
  /// **'La condivisione si sta avviando, riprova tra poco.'**
  String get pairServiceStopped;

  /// Another app holds the sharing port.
  ///
  /// In it, this message translates to:
  /// **'La porta è occupata da un\'altra app: non posso abbinare.'**
  String get pairBindFailed;

  /// The phone is not on a Wi-Fi.
  ///
  /// In it, this message translates to:
  /// **'Collegati al Wi-Fi di casa.'**
  String get pairNoWifi;

  /// The phone's Wi-Fi has no IPv4 address.
  ///
  /// In it, this message translates to:
  /// **'Questo Wi-Fi non mi dà un indirizzo che posso usare: non posso abbinare.'**
  String get pairNoIpv4;

  /// None of the computer's addresses is in the phone's Wi-Fi network.
  ///
  /// In it, this message translates to:
  /// **'Questo dispositivo non è sulla tua rete di casa.'**
  String get pairNotSameNetwork;

  /// The announce to the other device (a computer or a TV) failed; on a computer often because of its firewall.
  ///
  /// In it, this message translates to:
  /// **'L\'altro dispositivo non ha risposto. Se è un computer, controlla che il suo firewall consenta l\'app e che la sua rete non sia impostata come «pubblica».'**
  String get pairAnnounceFailed;

  /// The pairing was cancelled.
  ///
  /// In it, this message translates to:
  /// **'Abbinamento annullato.'**
  String get pairCancelled;

  /// The pairing succeeded; name is the other device's (a computer or a TV). If it does not confirm, someone else may have taken its place.
  ///
  /// In it, this message translates to:
  /// **'Abbinato! Controlla che anche l\'altro dispositivo dica che è andata a buon fine: se non lo dice, togli «{name}» dai dispositivi abbinati.'**
  String pairPaired(String name);

  /// Label of the tab, on the computer, with the finished files of the paired phones.
  ///
  /// In it, this message translates to:
  /// **'Sul telefono'**
  String get tabPhones;

  /// Title of the list of phones paired with this computer.
  ///
  /// In it, this message translates to:
  /// **'Telefoni abbinati'**
  String get phonesTitle;

  /// Under the tab's title: what it is for.
  ///
  /// In it, this message translates to:
  /// **'Guarda qui i video e ascolta la musica che il telefono ha finito di scaricare, sulla rete di casa.'**
  String get phonesIntro;

  /// The list of paired phones is empty.
  ///
  /// In it, this message translates to:
  /// **'Non hai ancora abbinato un telefono.'**
  String get phonesEmpty;

  /// The system keychain did not give the pairings (for instance, access was denied).
  ///
  /// In it, this message translates to:
  /// **'Non riesco a leggere i telefoni abbinati dal portachiavi.'**
  String get phonesLoadFailed;

  /// Button and title of the screen that shows the QR to scan with the phone.
  ///
  /// In it, this message translates to:
  /// **'Abbina un telefono'**
  String get phonesPairAction;

  /// Above the QR: how the phone is paired.
  ///
  /// In it, this message translates to:
  /// **'Sul telefono, accendi «Condividi in casa» nelle impostazioni dell\'app, poi inquadra questo codice con la fotocamera.'**
  String get phonePairingInstructions;

  /// Under the QR: whoever sees it during the two minutes can pair in the computer's place.
  ///
  /// In it, this message translates to:
  /// **'Il codice vale due minuti, come una password: non mostrarlo ad altri.'**
  String get phonePairingPrivacyNote;

  /// Under the QR, the time left; time is m:ss.
  ///
  /// In it, this message translates to:
  /// **'Il codice scade fra {time}'**
  String phonePairingCountdown(String time);

  /// Before the QR is ready.
  ///
  /// In it, this message translates to:
  /// **'Preparo il codice…'**
  String get phonePairingPreparing;

  /// The phone announced itself; name is the name the phone gave itself.
  ///
  /// In it, this message translates to:
  /// **'«{name}» ha risposto: completo l\'abbinamento…'**
  String phonePairingClaiming(String name);

  /// The pairing succeeded; name is the phone's name.
  ///
  /// In it, this message translates to:
  /// **'Abbinato con «{name}».'**
  String phonePairingSucceeded(String name);

  /// Button that, after the pairing, opens the phone's files.
  ///
  /// In it, this message translates to:
  /// **'Vedi i file'**
  String get phonePairingOpenFiles;

  /// The QR's two minutes have passed without a valid announce.
  ///
  /// In it, this message translates to:
  /// **'Il codice è scaduto senza che il telefono rispondesse.'**
  String get phonePairingExpired;

  /// Under the expired code: macOS's firewall and Windows' «Public» networks block the phone's announce.
  ///
  /// In it, this message translates to:
  /// **'Se il telefono dice che il computer non ha risposto, controlla il firewall di questo computer: deve consentire le connessioni in entrata all\'app e, su Windows, la rete non deve essere impostata come «pubblica».'**
  String get phonePairingFirewallHint;

  /// Button that opens a new pairing, with a new QR.
  ///
  /// In it, this message translates to:
  /// **'Mostra un nuovo codice'**
  String get phonePairingNewCode;

  /// No interface with a private address: there is no QR to show.
  ///
  /// In it, this message translates to:
  /// **'Questo computer non ha un indirizzo sulla rete di casa: collegalo al Wi-Fi o al cavo e riprova.'**
  String get phonePairingNoAddress;

  /// The phone refused the token request (someone may have used the QR first).
  ///
  /// In it, this message translates to:
  /// **'Il telefono ha rifiutato l\'abbinamento: un altro dispositivo potrebbe aver usato il codice prima di questo computer. Sul telefono togli dai dispositivi abbinati quello che non riconosci, poi mostra un nuovo codice.'**
  String get phonePairingClaimRejected;

  /// The certificate at the announced address is not the one announced.
  ///
  /// In it, this message translates to:
  /// **'All\'indirizzo del telefono ha risposto un altro dispositivo. Mostra un nuovo codice e riprova.'**
  String get phonePairingWrongCertificate;

  /// After the announce the phone no longer answers.
  ///
  /// In it, this message translates to:
  /// **'Il telefono ha risposto, ma poi non sono riuscito a raggiungerlo. Se il computer ha chiesto l\'accesso alla rete locale, consentilo; poi mostra un nuovo codice e riprova.'**
  String get phonePairingUnreachable;

  /// The phone's answer does not follow the protocol.
  ///
  /// In it, this message translates to:
  /// **'Il telefono ha risposto in un modo che non capisco: aggiorna l\'app sul telefono e su questo computer.'**
  String get phonePairingBadResponse;

  /// While the computer looks for the phone on the home network.
  ///
  /// In it, this message translates to:
  /// **'Cerco il telefono…'**
  String get phoneFilesSearching;

  /// The phone answers but its list is empty.
  ///
  /// In it, this message translates to:
  /// **'Il telefono non ha file finiti da mostrare: qui compaiono i video e la musica che ha finito di scaricare.'**
  String get phoneFilesEmpty;

  /// No address answered with the paired phone's certificate.
  ///
  /// In it, this message translates to:
  /// **'Non trovo il telefono.'**
  String get phoneFilesNotFound;

  /// Under «Telefono non trovato»: what to check, and when a new QR is needed.
  ///
  /// In it, this message translates to:
  /// **'Controlla che sia sulla stessa rete Wi-Fi di questo computer e che «Condividi in casa» sia accesa. Se hai ripristinato il telefono o reinstallato l\'app, abbinalo di nuovo.'**
  String get phoneFilesNotFoundHint;

  /// The phone answers 401: the pairing was revoked.
  ///
  /// In it, this message translates to:
  /// **'Il telefono ha tolto questo computer dai suoi dispositivi: abbinalo di nuovo per rivedere i suoi file.'**
  String get phoneFilesRevoked;

  /// Button that opens a new pairing, after a revocation or a phone not found.
  ///
  /// In it, this message translates to:
  /// **'Abbina di nuovo'**
  String get phonePairAgain;

  /// Button that removes a paired phone from this computer.
  ///
  /// In it, this message translates to:
  /// **'Dimentica'**
  String get phoneForget;

  /// Title of the dialog confirming that a phone is forgotten; name is the phone's name.
  ///
  /// In it, this message translates to:
  /// **'Dimenticare «{name}»?'**
  String phoneForgetTitle(String name);

  /// Body of the dialog confirming that a phone is forgotten.
  ///
  /// In it, this message translates to:
  /// **'Questo computer non vedrà più i suoi file. Per riaverli dovrai abbinarlo di nuovo.'**
  String get phoneForgetBody;

  /// «Dimentica» failed because the removal could not be saved: the phone stays in the list.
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

  /// While the computer reaches the phone and opens the file in the player.
  ///
  /// In it, this message translates to:
  /// **'Apro il file dal telefono…'**
  String get phonePlayOpening;

  /// The chosen file is no longer in the phone's list.
  ///
  /// In it, this message translates to:
  /// **'Il file non è più sul telefono.'**
  String get phonePlayFileGone;

  /// In the player, when the phone does not answer with its certificate.
  ///
  /// In it, this message translates to:
  /// **'Non trovo il telefono: controlla che sia sulla stessa rete Wi-Fi di questo computer e che «Condividi in casa» sia accesa.'**
  String get phonePlayNotFound;

  /// In the player, when something of ours did not start (the proxy, the keychain).
  ///
  /// In it, this message translates to:
  /// **'Non riesco ad aprire il file dal telefono: chiudi e riprova.'**
  String get phonePlayFailed;

  /// The phone gave the token but this computer's keychain did not save it (access denied or an unreadable item): an orphan pairing stays on the phone.
  ///
  /// In it, this message translates to:
  /// **'Il telefono ha accettato l\'abbinamento, ma questo computer non è riuscito a salvarlo. Sul telefono togli dai dispositivi abbinati quello che qui non compare, poi mostra un nuovo codice.'**
  String get phonePairingNotSaved;

  /// How many episodes of a series are among the results: only those found, never those missing.
  ///
  /// In it, this message translates to:
  /// **'{count, plural, =1{1 episodio} other{{count} episodi}}'**
  String seriesEpisodeCount(int count);

  /// How many seasons of a series are among the results.
  ///
  /// In it, this message translates to:
  /// **'{count, plural, =1{1 stagione} other{{count} stagioni}}'**
  String seriesSeasonCount(int count);

  /// Line under the title of a series: the number of episodes and of seasons, already written.
  ///
  /// In it, this message translates to:
  /// **'{episodes} · {seasons}'**
  String seriesSummary(String episodes, String seasons);

  /// Header of a season inside an open series.
  ///
  /// In it, this message translates to:
  /// **'Stagione {number}'**
  String seasonTitle(int number);

  /// Header of season 0, the special episodes.
  ///
  /// In it, this message translates to:
  /// **'Speciali'**
  String get seasonSpecials;

  /// Header of the episodes whose name does not say the season.
  ///
  /// In it, this message translates to:
  /// **'Episodi'**
  String get episodesWithoutSeason;

  /// Line of episode 0 of a season: a recap or special content, not an episode.
  ///
  /// In it, this message translates to:
  /// **'Extra'**
  String get episodeExtra;

  /// Line of an episode inside an open series.
  ///
  /// In it, this message translates to:
  /// **'Episodio {number}'**
  String episodeTitle(int number);

  /// Line of a file that holds several consecutive episodes.
  ///
  /// In it, this message translates to:
  /// **'Episodi {first}–{last}'**
  String episodeRangeTitle(int first, int last);

  /// Shows the other files of the same episode.
  ///
  /// In it, this message translates to:
  /// **'{count, plural, =1{Un\'altra versione} other{Altre {count} versioni}}'**
  String episodeVariantsShow(int count);

  /// Hides the other files of the same episode.
  ///
  /// In it, this message translates to:
  /// **'Nascondi le altre versioni'**
  String get episodeVariantsHide;

  /// Under the file that stands for an episode, when another version of the same episode is already queued, requested or downloaded.
  ///
  /// In it, this message translates to:
  /// **'Hai già un\'altra versione'**
  String get episodeOtherVersionTaken;

  /// How many files a series with only extras (episode 0) has, in place of the number of episodes, under the title.
  ///
  /// In it, this message translates to:
  /// **'{count, plural, =1{1 file} other{{count} file}}'**
  String seriesFileCount(int count);

  /// Under the title of a series while the search is still running: how many episodes have arrived, without the seasons, because the number grows and is not a total.
  ///
  /// In it, this message translates to:
  /// **'{count, plural, =1{1 episodio trovato finora} other{{count} episodi trovati finora}}'**
  String seriesEpisodeCountSoFar(int count);

  /// Tooltip and semantics of the arrow that opens a series.
  ///
  /// In it, this message translates to:
  /// **'Mostra gli episodi'**
  String get seriesExpand;

  /// Tooltip and semantics of the arrow that closes a series.
  ///
  /// In it, this message translates to:
  /// **'Nascondi gli episodi'**
  String get seriesCollapse;

  /// Action on the header of a season of an open series (or of the specials, or of the episodes without a season): downloads one file for each episode not yet had, and says how many, because those found may be only part of the season.
  ///
  /// In it, this message translates to:
  /// **'{count, plural, =1{Scarica l\'episodio} other{Scarica {count} episodi}}'**
  String seasonDownloadCount(int count);

  /// Confirmation before downloading a season's episodes: how many and how much they weigh in all.
  ///
  /// In it, this message translates to:
  /// **'{count, plural, =1{Scarico 1 episodio, {size}} other{Scarico {count} episodi, {size}}}'**
  String seasonDownloadConfirmTitle(int count, String size);

  /// Body of the confirmation: what is not downloaded again.
  ///
  /// In it, this message translates to:
  /// **'Gli episodi che hai già o che stai scaricando restano come sono.'**
  String get seasonDownloadConfirmBody;

  /// Confirms downloading the season.
  ///
  /// In it, this message translates to:
  /// **'Scarica'**
  String get seasonDownloadConfirm;

  /// Gives up downloading the season.
  ///
  /// In it, this message translates to:
  /// **'No, lascia stare'**
  String get seasonDownloadKeep;

  /// SnackBar: all the season's episodes have started.
  ///
  /// In it, this message translates to:
  /// **'{count, plural, =1{1 episodio in coda} other{{count} episodi in coda}}'**
  String seasonQueued(int count);

  /// SnackBar: the engine refused some episodes; those keep their Download button.
  ///
  /// In it, this message translates to:
  /// **'{started} di {total} episodi in coda'**
  String seasonPartlyQueued(int started, int total);

  /// Before downloading a season, if there is not enough space for all the episodes: none of them starts. The number accounts for the copy in the Download folder.
  ///
  /// In it, this message translates to:
  /// **'Questi episodi non ci stanno: servono circa {size} liberi. Libera spazio e riprova: puoi anche togliere dalla lista i file finiti con la X.'**
  String seasonDoesNotFit(String size);

  /// Button under the pairing hint: opens the system camera to scan the computer's QR.
  ///
  /// In it, this message translates to:
  /// **'Apri la fotocamera'**
  String get lanOpenCamera;

  /// Under «Apri la fotocamera», when the app cannot open it: no camera app, or a system that lets no app open it (iOS).
  ///
  /// In it, this message translates to:
  /// **'Da qui non riesco ad aprire la fotocamera: aprila tu e inquadra il codice.'**
  String get lanCameraMissing;

  /// «Interrompi» was pressed on the phone: this computer's player stopped.
  ///
  /// In it, this message translates to:
  /// **'Il telefono ha interrotto la riproduzione.'**
  String get phonePlayStoppedByPhone;

  /// Reopens the phone's file from the start, after the phone stopped the playback.
  ///
  /// In it, this message translates to:
  /// **'Riprendi'**
  String get phonePlayResume;

  /// Under «Ferma il motore», with home sharing on: «Ferma» turns it off too.
  ///
  /// In it, this message translates to:
  /// **'Ferma anche la condivisione in casa.'**
  String get settingsStopAlsoStopsSharing;

  /// Banner at the top of the app on the phone: a paired device is playing a shared file. The two names are not translated.
  ///
  /// In it, this message translates to:
  /// **'In riproduzione su {device}: «{file}»'**
  String lanPlaybackPlaying(String device, String file);

  /// In the banner of whoever is playing: closes that device's streams; it stays paired and can reopen the file.
  ///
  /// In it, this message translates to:
  /// **'Interrompi'**
  String get lanPlaybackStop;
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
