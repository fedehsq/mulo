// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Italian (`it`).
class AppLocalizationsIt extends AppLocalizations {
  AppLocalizationsIt([String locale = 'it']) : super(locale);

  @override
  String get actionRetry => 'Riprova';

  @override
  String get actionRefresh => 'Aggiorna';

  @override
  String get actionClear => 'Cancella testo di ricerca';

  @override
  String get actionDownload => 'Scarica';

  @override
  String get actionDownloadQueued => 'In coda';

  @override
  String get actionPause => 'Pausa';

  @override
  String get actionResume => 'Riprendi';

  @override
  String get downloadStatusCompleted => 'Finito';

  @override
  String get downloadStatusPaused => 'In pausa';

  @override
  String get errorGeneric => 'Qualcosa è andato storto. Riprova tra poco.';

  @override
  String get errorDaemonStarting =>
      'Il motore si sta ancora avviando: aspetta un attimo.';

  @override
  String get connectionOptimal => 'Connesso';

  @override
  String get connectionLimited => 'Connessione limitata';

  @override
  String get connectionConnecting => 'Mi sto collegando';

  @override
  String get connectionDisconnected => 'Non collegato';

  @override
  String get advancedOptionsTitle => 'Dettagli tecnici';

  @override
  String advancedAntiFakeHint(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Filtro anti-fake attivo ($count risultati sospetti nascosti)',
      one: 'Filtro anti-fake attivo (1 risultato sospetto nascosto)',
      zero: 'Filtro anti-fake e ordinamento fonti attivi',
    );
    return '$_temp0';
  }

  @override
  String searchInProgress(String query) {
    return 'Cerco «$query»…';
  }

  @override
  String networkEd2kConnected(String server, String idType) {
    return 'eD2k: connesso a $server ($idType)';
  }

  @override
  String get networkEd2kDisconnected => 'eD2k: non connesso';

  @override
  String networkKadConnected(String mode) {
    return 'Kad: connesso ($mode)';
  }

  @override
  String get networkKadConnectedUnknownMode => 'Kad: connesso';

  @override
  String get networkKadDisconnected => 'Kad: non connesso';

  @override
  String get idHigh => 'HighID';

  @override
  String get idLow => 'LowID';

  @override
  String get kadOpen => 'aperto';

  @override
  String get kadFirewalled => 'dietro firewall';

  @override
  String get searchHint => 'Cerca un file…';

  @override
  String get searchEmptyPrompt =>
      'Scrivi cosa cerchi: un titolo, un artista, un nome.';

  @override
  String searchNoResults(String query) {
    return 'Non ho trovato niente per «$query». Prova con altre parole.';
  }

  @override
  String get brandName => 'Mulo.';

  @override
  String get brandTagline => 'Condivisione semplice, zero configurazione';

  @override
  String get openSourceLicenses => 'Licenze open source';

  @override
  String get statusPillOptimal => 'Connesso';

  @override
  String get statusPillConnecting => 'Mi sto collegando';

  @override
  String get statusPillDisconnected => 'Non collegato';

  @override
  String get tabSearch => 'Cerca';

  @override
  String get tabDownloads => 'Download';

  @override
  String get tabSettings => 'Impostazioni';

  @override
  String get categoryAll => 'Tutti';

  @override
  String get categoryDocuments => 'Documenti e libri';

  @override
  String get categoryVideo => 'Video';

  @override
  String get categoryAudio => 'Musica e audio';

  @override
  String get categorySoftware => 'Programmi';

  @override
  String get searchResultsFoundTitle => 'Ecco cosa ho trovato';

  @override
  String get searchOtherResults => 'Altri risultati';

  @override
  String searchResultsReadyBadge(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count file pronti',
      one: '1 file pronto',
      zero: '0 file pronti',
    );
    return '$_temp0';
  }

  @override
  String get availabilityGood => 'Lo hanno in diversi';

  @override
  String searchAntiFakeBanner(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Ho nascosto $count file che dal nome sembravano pericolosi. È solo un controllo sul nome: non posso garantire che gli altri siano sicuri.',
      one:
          'Ho nascosto 1 file che dal nome sembrava pericoloso. È solo un controllo sul nome: non posso garantire che gli altri siano sicuri.',
      zero:
          'Nascondo i file che dal nome sembrano pericolosi. È solo un controllo sul nome: non posso garantire che gli altri siano sicuri.',
    );
    return '$_temp0';
  }

  @override
  String get privacyFooterLead => 'Da sapere:';

  @override
  String get privacyFooterBody =>
      'come ogni app di questo tipo, condivide con gli altri i file che scarichi, e chi li scambia con te può vedere il tuo indirizzo Internet. Scarica solo ciò che hai il diritto di condividere.';

  @override
  String get transfersActivityTitle => 'Scaricamenti e invii';

  @override
  String get totalDownloadSpeedLabel => 'In arrivo';

  @override
  String get totalUploadSpeedLabel => 'In uscita';

  @override
  String get downloadsTabActive => 'In corso';

  @override
  String get downloadsTabCompleted => 'Finiti';

  @override
  String get downloadsEmptyActive =>
      'Non sto scaricando niente. Cerca un file e comincio.';

  @override
  String get downloadsEmptyCompleted =>
      'Qui trovi i file finiti. Per ora non ce n\'è nessuno.';

  @override
  String get uploadsCardTitle => 'File che invii agli altri';

  @override
  String get uploadsThankYouTitle => 'Grazie per mantenere attiva la rete!';

  @override
  String get uploadsThankYouBody =>
      'I file che hai scaricato restano disponibili anche per gli altri, come quelli degli altri lo sono per te.';

  @override
  String get worldNetworkTitle => 'La rete nel mondo';

  @override
  String get worldIndexedFilesLabel => 'File disponibili';

  @override
  String get worldConnectedUsersLabel => 'Persone collegate alla rete';

  @override
  String get verifyAndUpdateTitle => 'Problemi di collegamento?';

  @override
  String get verifyAndUpdateSubtitle =>
      'Se qualcosa non è collegato, riprovo subito.';

  @override
  String get actionReconnectNetwork => 'Riprova a collegarti';

  @override
  String get advancedTechnicalLink => 'Dettagli tecnici';

  @override
  String get settingsStorageSectionTitle => 'Download e spazio';

  @override
  String get settingsStorageSectionHint => 'Su questo dispositivo';

  @override
  String get settingsSaveFolderTitle => 'Cartella di salvataggio';

  @override
  String get settingsSaveFolderPath => 'Memoria interna > Download > Mulo';

  @override
  String get settingsSaveFolderAppDocuments => 'File > Su iPhone > Mulo.';

  @override
  String get settingsSaveFolderAppDocumentsIpad => 'File > Su iPad > Mulo.';

  @override
  String get badgeAutomatic => 'Automatico';

  @override
  String get actionChangeFolder => 'Cambia';

  @override
  String get actionResetFolder => 'Ripristina';

  @override
  String get saveFolderUnavailable =>
      'Non trovo più la cartella che hai scelto: per ora salvo in Download > Mulo, e se ricompare torno a usarla.';

  @override
  String get saveFolderDownloadsUnavailable =>
      'Non posso scrivere nella cartella Download, quindi salvo qui. Se mi dai l\'accesso, al prossimo avvio torno a usarla.';

  @override
  String get saveFolderCopiesHalted =>
      'Non riesco a leggere l\'elenco delle copie già fatte: per non rifarle tutte, per ora non ne faccio. I file finiti restano nella cartella del motore.';

  @override
  String get saveFolderChooseFailed =>
      'Non posso usare questa cartella: scegline un\'altra.';

  @override
  String get settingsDiskSpaceTitle => 'Spazio per i download';

  @override
  String get settingsDiskStopTitle => 'Mi fermo se lo spazio finisce';

  @override
  String settingsDiskStopSubtitle(String free, String threshold) {
    return 'Spazio libero: $free. Mi fermo se ne restano meno di $threshold.';
  }

  @override
  String get diskStopOffTitle => 'Togliere il limite di spazio?';

  @override
  String get diskStopOffBody =>
      'Senza limite posso riempire tutto lo spazio libero: le altre app smetterebbero di funzionare bene, e i file che sto scaricando potrebbero rovinarsi.';

  @override
  String get diskStopOffConfirm => 'Togli il limite';

  @override
  String get diskStopOffKeep => 'Lascia acceso';

  @override
  String get settingsSpeedSectionTitle => 'Velocità';

  @override
  String get settingsSpeedTapHint => 'Tocca per cambiare';

  @override
  String get speedProfileMaxTitle => 'Massima velocità';

  @override
  String get speedProfileMaxBadge => 'Predefinito';

  @override
  String get speedProfileMaxBody =>
      'Scarico più in fretta che posso, senza limiti.';

  @override
  String get speedProfileBalancedTitle => 'Bilanciata';

  @override
  String get speedProfileBalancedBody =>
      'Vado più piano, per lasciare spazio alle altre cose che fai su Internet.';

  @override
  String get speedProfileNightTitle => 'Leggera';

  @override
  String get speedProfileNightBody =>
      'Scarico piano, per non disturbare chi usa la tua stessa connessione.';

  @override
  String get settingsMobileDataSectionTitle => 'Dati mobili';

  @override
  String get settingsWifiOnlyTitle => 'Scarica solo con Wi-Fi';

  @override
  String get settingsWifiOnlySubtitle =>
      'Così non consumo i giga del tuo abbonamento';

  @override
  String get settingsKeepAliveTitle => 'Continua a scaricare a schermo spento';

  @override
  String get settingsKeepAliveSubtitle =>
      'Tengo il motore acceso con un audio silenzioso. Consuma molta più batteria, e iOS può fermarlo lo stesso, per esempio durante una chiamata.';

  @override
  String get actionDownloadAlreadyHave => 'Già scaricato';

  @override
  String get downloadStartFailed =>
      'Non sono riuscito ad avviare il download. Riprova tra poco.';

  @override
  String get linkAccepted => 'Fatto: trovi il file nella scheda Download.';

  @override
  String get linkRejected =>
      'Non riesco a usare questo link: controlla che sia completo. Forse il file è già tra i tuoi download.';

  @override
  String get statusPillUnavailable => 'Non risponde';

  @override
  String get statusPillStarting => 'In avvio';

  @override
  String get errorEngineNotResponding =>
      'Il motore non risponde: continuo a riprovare, non devi fare nulla.';

  @override
  String get networkOptimalTitle => 'Connesso';

  @override
  String get networkOptimalBody => 'Sei collegato: puoi cercare e scaricare.';

  @override
  String get networkConnectingTitle => 'Mi sto collegando';

  @override
  String get networkConnectingBody =>
      'Sto cercando altre persone a cui collegarmi: non devi fare niente, ci vuole un attimo.';

  @override
  String get networkDisconnectedTitle => 'Non sei collegato';

  @override
  String get networkDisconnectedBody =>
      'Ora non puoi cercare né scaricare. Controlla la connessione a Internet, poi tocca «Riprova a collegarti» qui sotto.';

  @override
  String get networkUnavailableTitle => 'Il motore non risponde';

  @override
  String get networkUnavailableBody =>
      'Continuo a riprovare. Se non si sblocca, chiudi l\'app e riaprila.';

  @override
  String get networkStartingTitle => 'Sto avviando il motore';

  @override
  String get networkStartingBody => 'Non devi fare niente: ci vuole un attimo.';

  @override
  String get valueUnknown => '—';

  @override
  String worldCounter(int value) {
    final intl.NumberFormat valueNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String valueString = valueNumberFormat.format(value);

    return '$valueString';
  }

  @override
  String speedKilobytes(int value) {
    final intl.NumberFormat valueNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String valueString = valueNumberFormat.format(value);

    return '$valueString KB/s';
  }

  @override
  String speedMegabytes(double value) {
    final intl.NumberFormat valueNumberFormat =
        intl.NumberFormat.decimalPatternDigits(
          locale: localeName,
          decimalDigits: 1,
        );
    final String valueString = valueNumberFormat.format(value);

    return '$valueString MB/s';
  }

  @override
  String sizeBytes(int value) {
    final intl.NumberFormat valueNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String valueString = valueNumberFormat.format(value);

    return '$valueString B';
  }

  @override
  String sizeKilobytes(int value) {
    final intl.NumberFormat valueNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String valueString = valueNumberFormat.format(value);

    return '$valueString KB';
  }

  @override
  String sizeMegabytes(double value) {
    final intl.NumberFormat valueNumberFormat =
        intl.NumberFormat.decimalPatternDigits(
          locale: localeName,
          decimalDigits: 1,
        );
    final String valueString = valueNumberFormat.format(value);

    return '$valueString MB';
  }

  @override
  String sizeGigabytes(double value) {
    final intl.NumberFormat valueNumberFormat =
        intl.NumberFormat.decimalPatternDigits(
          locale: localeName,
          decimalDigits: 2,
        );
    final String valueString = valueNumberFormat.format(value);

    return '$valueString GB';
  }

  @override
  String storageMegabytes(int value) {
    final intl.NumberFormat valueNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String valueString = valueNumberFormat.format(value);

    return '$valueString MB';
  }

  @override
  String storageGigabytes(double value) {
    final intl.NumberFormat valueNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String valueString = valueNumberFormat.format(value);

    return '$valueString GB';
  }

  @override
  String itemCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString';
  }

  @override
  String get reconnectRequested =>
      'Ci riprovo: lo stato qui sopra si aggiorna da solo.';

  @override
  String get reconnectNotNeeded => 'Sei già collegato: non serve fare altro.';

  @override
  String get reconnectFailed => 'Non ci sono riuscito: riprova tra poco.';

  @override
  String get downloadStatusHashing => 'Sto controllando il file';

  @override
  String get downloadStatusAllocating => 'Sto preparando lo spazio per il file';

  @override
  String get downloadStatusCompleting => 'Quasi finito: sto salvando il file';

  @override
  String get downloadStatusErroneous =>
      'Questo file si è bloccato per un errore. Annullalo e cercalo di nuovo.';

  @override
  String get downloadStatusInsufficientDisk =>
      'Spazio quasi finito: libera spazio, poi tocca Riprendi. Puoi anche togliere dalla lista i file finiti con la X.';

  @override
  String get downloadStatusUnknown =>
      'Non riesco a capire a che punto è questo file. Prova ad aggiornare.';

  @override
  String get downloadsLoadFailed =>
      'Non riesco a leggere l\'elenco dei download.';

  @override
  String get downloadActionFailed => 'Non ci sono riuscito. Riprova tra poco.';

  @override
  String get actionRemoveFromList => 'Togli dall\'elenco';

  @override
  String get actionCancelDownload => 'Annulla il download';

  @override
  String get cancelDownloadTitle => 'Annullare questo download?';

  @override
  String cancelDownloadBody(String name) {
    return 'Smetto di scaricare «$name» e cancello la parte già arrivata.';
  }

  @override
  String get cancelDownloadConfirm => 'Sì, annulla';

  @override
  String get cancelDownloadKeep => 'No, continua';

  @override
  String get preferencesLoadFailed => 'Non riesco a leggere le impostazioni.';

  @override
  String get settingsSaveFailed =>
      'Non sono riuscito a salvare la modifica. Riprova tra poco.';

  @override
  String get searchSortMostAvailableFirst => 'Prima i più facili da scaricare';

  @override
  String get availabilityHigh => 'Lo hanno in tanti';

  @override
  String get availabilityLow => 'Lo hanno in pochi';

  @override
  String get availabilityNone => 'Per ora non lo ha nessuno';

  @override
  String get fileTypeVideo => 'Video';

  @override
  String get fileTypeAudio => 'Musica o audio';

  @override
  String get fileTypePicture => 'Immagine';

  @override
  String get fileTypeText => 'Testo o libro';

  @override
  String get fileTypeProgram => 'Programma';

  @override
  String get fileTypeArchive => 'Archivio compresso';

  @override
  String get fileTypeDiscImage => 'Immagine di un disco';

  @override
  String get fileTypeUnknown => 'File';

  @override
  String get fileTypeLinkList => 'Elenco di link';

  @override
  String get linkListExplanation => 'Contiene solo i link ai file, non i file.';

  @override
  String get completedGroupVideo => 'Video';

  @override
  String get completedGroupAudio => 'Musica e audio';

  @override
  String get completedGroupPicture => 'Immagini';

  @override
  String get completedGroupText => 'Testi e libri';

  @override
  String get completedGroupProgram => 'Programmi';

  @override
  String get completedGroupArchive => 'Archivi compressi';

  @override
  String get completedGroupDiscImage => 'Immagini di dischi';

  @override
  String get completedGroupOther => 'Altri file';

  @override
  String get searchStillRunning => 'Sto ancora cercando…';

  @override
  String get searchClosedNote =>
      'Questa ricerca è scaduta: rifalla per scaricare da qui.';

  @override
  String get actionSearchAgain => 'Cerca di nuovo';

  @override
  String fileDoesNotFit(String size) {
    return 'Questo file non ci sta: servono circa $size liberi. Libera spazio e riprova: puoi anche togliere dalla lista i file finiti con la X.';
  }

  @override
  String uploadsSending(String speed) {
    return 'Ora stai inviando a $speed';
  }

  @override
  String get uploadsIdle => 'Ora non stai inviando niente';

  @override
  String storageFreeLabel(String size) {
    return 'Spazio libero: $size';
  }

  @override
  String get downloadEtaUnderMinute => 'Manca meno di un minuto';

  @override
  String downloadEtaMinutes(int count) {
    return 'Mancano circa $count minuti';
  }

  @override
  String downloadEtaHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Mancano circa $count ore',
      one: 'Manca circa 1 ora',
    );
    return '$_temp0';
  }

  @override
  String downloadEtaDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Mancano circa $count giorni',
      one: 'Manca circa 1 giorno',
    );
    return '$_temp0';
  }

  @override
  String get downloadEtaVeryLong => 'Ci vorrà molto tempo: più di un mese';

  @override
  String get reconnectAlreadyConnecting =>
      'Sto già provando a collegarmi: aspetta un attimo.';

  @override
  String get statusPillNotReady => 'Non pronto';

  @override
  String get networkNotReadyTitle => 'Il motore non è pronto';

  @override
  String get networkNotReadyBody =>
      'Aspetta un attimo. Se non si sblocca, chiudi l\'app e riaprila.';

  @override
  String get exportPreparing => 'Sto preparando il file';

  @override
  String get exportReady => 'Pronto: è nella cartella di salvataggio';

  @override
  String get exportNoSpace =>
      'Non c\'è spazio per copiarlo. Libera qualcosa sul telefono: poi riprovo da solo.';

  @override
  String get exportFailed => 'Non sono riuscito a copiarlo. Riprovo da solo.';

  @override
  String get actionOpenFile => 'Apri';

  @override
  String get actionShowInFolder => 'Mostra nella cartella';

  @override
  String get openNoApp => 'Non trovo un\'app che apra questo file';

  @override
  String get openMissing => 'Il file non è più nella cartella di salvataggio';

  @override
  String get openNotAllowed =>
      'Per sicurezza questo tipo di file non lo apro da qui: lo trovi nella cartella.';

  @override
  String get removeCompletedTitle => 'Togliere dalla lista?';

  @override
  String get removeCompletedBody =>
      'Il file resta nella cartella di salvataggio. Smetto di condividerlo con gli altri.';

  @override
  String get removeCompletedConfirm => 'Sì, togli';

  @override
  String get removeCompletedKeep => 'No, lascia';

  @override
  String get removeNotConfirmed =>
      'Non riesco a controllare la copia nella cartella di salvataggio: non tolgo niente. Riprova tra poco.';

  @override
  String get removeOnlyCopyTitle => 'Cancellare il file?';

  @override
  String get removeOnlyCopyBody =>
      'Nella cartella di salvataggio non trovo una copia di questo file: togliendolo dalla lista lo cancello anche dal disco, e smetto di condividerlo.';

  @override
  String get removeOnlyCopyConfirm => 'Sì, cancella';

  @override
  String get removeCopyGone =>
      'La copia nella cartella di salvataggio non c\'è più: non tolgo niente. Tocca di nuovo la X se vuoi cancellare il file.';

  @override
  String get statusPillWaitingWifi => 'Aspetto il Wi-Fi';

  @override
  String get waitingWifiTitle => 'Aspetto il Wi-Fi: poi riparto da solo';

  @override
  String get waitingWifiBody =>
      'Il telefono è sui dati mobili: non devi fare niente. Anche l\'hotspot di un altro telefono conta come dati mobili.';

  @override
  String get downloadWaitingWifi => 'Aspetto il Wi-Fi';

  @override
  String get statusPillStopped => 'Fermo';

  @override
  String get engineStoppedTitle => 'Il motore è fermo';

  @override
  String get engineStoppedBody =>
      'L\'hai fermato tu: non scarica e non invia file. Resta fermo finché non tocchi «Riavvia».';

  @override
  String get downloadEngineStopped => 'Fermo';

  @override
  String get statusPillFailed => 'Non parte';

  @override
  String get engineFailedTitle => 'Il motore non riesce a partire';

  @override
  String get engineFailedMissingBinaries =>
      'Manca una parte dell\'app. Prova a reinstallarla.';

  @override
  String get engineFailedGaveUp => 'Ci ho provato più volte, ma non riesco.';

  @override
  String get engineFailedStorage =>
      'Non riesco a raggiungere la memoria in cui tengo i file. Controlla la scheda di memoria.';

  @override
  String get engineFailedRefused =>
      'Qualcosa sul dispositivo non ha lasciato partire il motore.';

  @override
  String get engineFailedPortInUse =>
      'Un altro programma occupa la porta che serve al motore. Chiudi quel programma, poi chiudi l\'app e riaprila.';

  @override
  String get engineFailedStaleLock =>
      'Nella cartella dei dati del motore c\'è un file muleLock lasciato da un altro avvio, e non riesco a provare che sia mio. Se il motore non è acceso altrove, cancella quel file, poi chiudi l\'app e riaprila.';

  @override
  String get engineFailedAdviceRestart => 'Tocca «Riavvia».';

  @override
  String get engineFailedAdviceReopen => 'Chiudi l\'app e riaprila.';

  @override
  String engineFailedBody(String reason, String advice) {
    return '$reason $advice';
  }

  @override
  String get actionRestartEngine => 'Riavvia';

  @override
  String get wifiOnlyOffWarning =>
      'Attenzione: ora posso consumare i dati mobili.';

  @override
  String get searchStillConnecting =>
      'Mi sto ancora collegando: riprova tra poco.';

  @override
  String get errorEngineTryAgain => 'Il motore non risponde. Riprova tra poco.';

  @override
  String get removeCopyMissing =>
      'La copia nella cartella di salvataggio non c\'è più: la sto rifacendo. Il file resta qui.';

  @override
  String get removeDifferentFile =>
      'Questo file non è quello che ho copiato: non lo tolgo.';

  @override
  String get openRecopying =>
      'La copia nella cartella di salvataggio non c\'è più: la sto rifacendo.';

  @override
  String get exportWaitingEngine =>
      'Lo copio nella cartella quando riavvii il motore';

  @override
  String get meteredWifiTitle => 'Questo Wi-Fi conta i dati';

  @override
  String get meteredWifiBody =>
      'È come l\'hotspot di un telefono, quindi i download aspettano. Se per te va bene, spegni «Scarica solo con Wi-Fi».';

  @override
  String get actionOpenWifiSwitch => 'Vai all\'interruttore';

  @override
  String get settingsEngineSectionTitle => 'Motore';

  @override
  String get settingsSharingNote =>
      'Mentre è attivo, il motore invia agli altri i pezzi dei file che hai scaricato: questa rete funziona così.';

  @override
  String get actionStopEngine => 'Ferma il motore';

  @override
  String get notificationsOffNote =>
      'Gli avvisi sono spenti: non ti dico quando un file è pronto. Lo vedi comunque nella scheda Download.';

  @override
  String get actionOpenSystemSettings => 'Apri le impostazioni';

  @override
  String get fileReadyOfferTitle => 'Vuoi un avviso quando un file è pronto?';

  @override
  String get fileReadyOfferBody =>
      'Il telefono ti chiederà il permesso. Serve solo per questo, e funziono anche senza.';

  @override
  String get fileReadyOfferAccept => 'Sì, avvisami';

  @override
  String get fileReadyOfferDecline => 'No, grazie';

  @override
  String downloadStatusStoppedBelow(String size) {
    return 'Spazio quasi finito: mi fermo se restano meno di $size. Libera spazio, poi tocca Riprendi. Puoi anche togliere dalla lista i file finiti con la X.';
  }

  @override
  String get wifiOnlyRefused =>
      'Non sono riuscito a cambiare l\'impostazione: resta com\'era. Riprova tra poco.';

  @override
  String get speedProfileCustomTitle => 'Limiti personalizzati';

  @override
  String speedProfileCustomBody(String down, String up) {
    return 'Impostati altrove: in arrivo $down, in uscita $up. Tocca un profilo per cambiarli.';
  }

  @override
  String get speedLimitNone => 'nessun limite';

  @override
  String get conflictDownloadCompleted =>
      'Questo file è già finito: lo trovi tra i Finiti.';

  @override
  String get conflictDownloadHashing =>
      'Sto ancora controllando questo file. Riprova tra poco.';

  @override
  String get conflictSelectionChanged =>
      'Nel frattempo il file è cambiato. Riprova.';

  @override
  String privacyFooter(String lead, String body) {
    return '$lead $body';
  }

  @override
  String downloadProgressLine(String done, String total, double percent) {
    final intl.NumberFormat percentNumberFormat =
        intl.NumberFormat.percentPattern(localeName);
    final String percentString = percentNumberFormat.format(percent);

    return '$done di $total • $percentString';
  }

  @override
  String storageFreeStopsBelow(String size, String threshold) {
    return 'Spazio libero: $size. I download si fermano se ne restano meno di $threshold.';
  }

  @override
  String speedDown(String speed) {
    return '↓ $speed';
  }

  @override
  String speedUp(String speed) {
    return '↑ $speed';
  }

  @override
  String get serversTitle => 'Server eD2k';

  @override
  String get serversAutoPriorityNote =>
      'La priorità di ogni server la scelgo da solo, in base a quanti utenti ha e a quanto risponde in fretta.';

  @override
  String get serverPriorityHigh => 'Priorità alta';

  @override
  String get serverPriorityNormal => 'Priorità normale';

  @override
  String get serverPriorityLow => 'Priorità bassa';

  @override
  String get serverConnectedBadge => 'Collegato';

  @override
  String serverStatsLine(String users, String files, String ping) {
    return 'Utenti $users · File $files · Ping $ping';
  }

  @override
  String serverPingValue(int ms) {
    return '$ms ms';
  }

  @override
  String get actionConnectToServer => 'Collegati';

  @override
  String get actionRemoveServer => 'Togli';

  @override
  String get removeServerTitle => 'Togliere questo server?';

  @override
  String removeServerBody(String name) {
    return '«$name» non sarà più nella lista. Puoi sempre aggiungerlo di nuovo.';
  }

  @override
  String get removeServerKeep => 'No, tienilo';

  @override
  String get removeServerConfirm => 'Sì, togli';

  @override
  String get serverListEmpty => 'Nessun server nella lista.';

  @override
  String get actionAddServer => 'Aggiungi un server';

  @override
  String get serverAddressLabel => 'Indirizzo (IP:porta)';

  @override
  String get serverAddressHint => '203.0.113.5:4661';

  @override
  String get serverAddressInvalid =>
      'Scrivi un IP e una porta, per esempio 203.0.113.5:4661.';

  @override
  String get serverNameLabel => 'Nome (facoltativo)';

  @override
  String get actionAdd => 'Aggiungi';

  @override
  String get actionCancel => 'Annulla';

  @override
  String get actionUpdateServerList => 'Aggiorna la lista da un URL';

  @override
  String get urlLabel => 'Indirizzo web (URL)';

  @override
  String get urlInvalid =>
      'Scrivi un indirizzo che comincia con http:// o https://.';

  @override
  String get actionUpdate => 'Aggiorna';

  @override
  String serverConnectRequested(String name) {
    return 'Provo a collegarmi a $name.';
  }

  @override
  String get serverRemoved => 'Server tolto dalla lista.';

  @override
  String get serverAdded => 'Server aggiunto: comparirà nella lista fra poco.';

  @override
  String get serverListUpdateRequested =>
      'Download avviato: i server nuovi compariranno fra poco.';

  @override
  String engineRejectedReason(String reason) {
    return 'Il motore ha rifiutato: $reason';
  }

  @override
  String get kadTitle => 'Rete Kad';

  @override
  String get actionUpdateKadNodes => 'Aggiorna i nodi da un URL';

  @override
  String get updateKadNodesNote =>
      'Kad si ferma un momento e riparte con i nodi nuovi.';

  @override
  String get kadNodesUpdateRequested =>
      'Download avviato: Kad ripartirà con i nodi nuovi.';

  @override
  String get actionBootstrapKad => 'Avvia da un nodo';

  @override
  String get kadBootstrapRequested => 'Richiesta inviata al nodo.';

  @override
  String get actionPreview => 'Anteprima';

  @override
  String get previewTitle => 'Anteprima';

  @override
  String get previewNote =>
      'È solo un\'anteprima, per capire se il file è quello giusto: si vede soltanto la parte già arrivata.';

  @override
  String get previewOpening => 'Preparo l\'anteprima…';

  @override
  String get previewWaitingParts =>
      'Aspetto i pezzi del file che servono per cominciare: parto appena arrivano.';

  @override
  String get previewHeld =>
      'Questo pezzo del file non è ancora arrivato: riparto da solo appena c\'è.';

  @override
  String get previewSuspended =>
      'Ho fermato l\'anteprima quando sei uscito dall\'app.';

  @override
  String get previewResume => 'Riprendi';

  @override
  String get previewFailedUnsupported =>
      'Non so fare l\'anteprima di questo tipo di file.';

  @override
  String get previewFailedNotFound => 'Il download non c\'è più.';

  @override
  String get previewFailedUnavailable =>
      'Non riesco a leggere il file adesso. Riprova tra poco.';

  @override
  String get previewPlay => 'Riproduci';

  @override
  String get previewPause => 'Pausa';

  @override
  String get previewBuffering => 'Sto caricando';

  @override
  String get previewSeekBar =>
      'Posizione nel file: puoi saltare solo nei pezzi già arrivati';

  @override
  String get previewPlayerError =>
      'Non riesco a far partire questo file. Prova un altro punto, o riprova più tardi.';

  @override
  String previewTime(String minutes, String seconds) {
    return '$minutes:$seconds';
  }

  @override
  String previewTimeHours(String hours, String minutes, String seconds) {
    return '$hours:$minutes:$seconds';
  }

  @override
  String get actionClose => 'Chiudi';

  @override
  String get lanSectionTitle => 'Condividi in casa';

  @override
  String get lanToggleTitle => 'Condividi i file finiti';

  @override
  String get lanStateListening =>
      'Attiva: i dispositivi abbinati vedono i file finiti, sulla rete di casa.';

  @override
  String get lanStateOff => 'Spenta: nessun dispositivo vede i tuoi file.';

  @override
  String get lanStateStarting => 'Si sta avviando…';

  @override
  String get lanStateNoWifi => 'In pausa: non sei collegato a un Wi-Fi.';

  @override
  String get lanStateNoIpv4 =>
      'In pausa: questo Wi-Fi non mi dà un indirizzo che posso usare.';

  @override
  String get lanStateUnknownNetwork =>
      'In pausa: su questa rete non hai ancora abbinato un dispositivo.';

  @override
  String get lanStateBindFailed =>
      'In pausa: la porta è occupata da un\'altra app.';

  @override
  String get lanEngineStoppedNote =>
      'Il motore è fermo: condivido solo i file in casa.';

  @override
  String get lanUploadLoweredNote =>
      'Mentre guardi un file su un altro dispositivo, invio meno agli altri, così il video non si blocca.';

  @override
  String get lanPairHint =>
      'Per abbinare un computer o una TV, inquadra con la fotocamera il codice QR che mostrano.';

  @override
  String get lanClientsTitle => 'Dispositivi abbinati';

  @override
  String get lanClientsEmpty => 'Non hai ancora abbinato nessun dispositivo.';

  @override
  String lanClientPairedOn(DateTime date) {
    final intl.DateFormat dateDateFormat = intl.DateFormat.yMMMd(localeName);
    final String dateString = dateDateFormat.format(date);

    return 'Abbinato il $dateString';
  }

  @override
  String get lanRevokeTooltip => 'Togli il dispositivo';

  @override
  String lanRevokeTitle(String name) {
    return 'Togliere «$name»?';
  }

  @override
  String get lanRevokeBody =>
      'Non vedrà più i tuoi file. Per riaverlo dovrai abbinarlo di nuovo.';

  @override
  String get lanRevokeConfirm => 'Togli';

  @override
  String get pairTitle => 'Abbina un dispositivo';

  @override
  String get pairReadyQuestion =>
      'Vuoi che questo dispositivo veda i file finiti del telefono, sulla rete di casa?';

  @override
  String pairAddress(String host) {
    return 'Indirizzo: $host';
  }

  @override
  String get pairUnknownNetworkWarning =>
      'Questa rete è nuova: abbina solo se il codice è sul tuo schermo, adesso.';

  @override
  String get pairAction => 'Abbina';

  @override
  String get pairInProgress => 'Sto abbinando…';

  @override
  String get pairNoOffer => 'Non c\'è nessun abbinamento da confermare.';

  @override
  String get pairInvalid => 'Questo codice non funziona: inquadralo di nuovo.';

  @override
  String get pairExpired =>
      'Il codice è scaduto: fanne mostrare uno nuovo sull\'altro schermo.';

  @override
  String get pairUnavailable =>
      'Su questo dispositivo la condivisione in casa non è disponibile.';

  @override
  String get pairSharingOff =>
      'Per abbinare un dispositivo, accendi la condivisione in casa.';

  @override
  String get pairTurnOnSharing => 'Accendi la condivisione';

  @override
  String get pairServiceStopped =>
      'La condivisione si sta avviando, riprova tra poco.';

  @override
  String get pairBindFailed =>
      'La porta è occupata da un\'altra app: non posso abbinare.';

  @override
  String get pairNoWifi => 'Collegati al Wi-Fi di casa.';

  @override
  String get pairNoIpv4 =>
      'Questo Wi-Fi non mi dà un indirizzo che posso usare: non posso abbinare.';

  @override
  String get pairNotSameNetwork =>
      'Questo dispositivo non è sulla tua rete di casa.';

  @override
  String get pairAnnounceFailed =>
      'L\'altro dispositivo non ha risposto. Se è un computer, controlla che il suo firewall consenta l\'app e che la sua rete non sia impostata come «pubblica».';

  @override
  String get pairCancelled => 'Abbinamento annullato.';

  @override
  String pairPaired(String name) {
    return 'Abbinato! Controlla che anche l\'altro dispositivo dica che è andata a buon fine: se non lo dice, togli «$name» dai dispositivi abbinati.';
  }

  @override
  String get tabPhones => 'Sul telefono';

  @override
  String get phonesTitle => 'Telefoni abbinati';

  @override
  String get phonesIntro =>
      'Guarda qui i video e ascolta la musica che il telefono ha finito di scaricare, sulla rete di casa.';

  @override
  String get phonesEmpty => 'Non hai ancora abbinato un telefono.';

  @override
  String get phonesLoadFailed =>
      'Non riesco a leggere i telefoni abbinati dal portachiavi.';

  @override
  String get phonesPairAction => 'Abbina un telefono';

  @override
  String get phonePairingInstructions =>
      'Sul telefono, accendi «Condividi in casa» nelle impostazioni dell\'app, poi inquadra questo codice con la fotocamera.';

  @override
  String get phonePairingPrivacyNote =>
      'Il codice vale due minuti, come una password: non mostrarlo ad altri.';

  @override
  String phonePairingCountdown(String time) {
    return 'Il codice scade fra $time';
  }

  @override
  String get phonePairingPreparing => 'Preparo il codice…';

  @override
  String phonePairingClaiming(String name) {
    return '«$name» ha risposto: completo l\'abbinamento…';
  }

  @override
  String phonePairingSucceeded(String name) {
    return 'Abbinato con «$name».';
  }

  @override
  String get phonePairingOpenFiles => 'Vedi i file';

  @override
  String get phonePairingExpired =>
      'Il codice è scaduto senza che il telefono rispondesse.';

  @override
  String get phonePairingFirewallHint =>
      'Se il telefono dice che il computer non ha risposto, controlla il firewall di questo computer: deve consentire le connessioni in entrata all\'app e, su Windows, la rete non deve essere impostata come «pubblica».';

  @override
  String get phonePairingNewCode => 'Mostra un nuovo codice';

  @override
  String get phonePairingNoAddress =>
      'Questo computer non ha un indirizzo sulla rete di casa: collegalo al Wi-Fi o al cavo e riprova.';

  @override
  String get phonePairingClaimRejected =>
      'Il telefono ha rifiutato l\'abbinamento: un altro dispositivo potrebbe aver usato il codice prima di questo computer. Sul telefono togli dai dispositivi abbinati quello che non riconosci, poi mostra un nuovo codice.';

  @override
  String get phonePairingWrongCertificate =>
      'All\'indirizzo del telefono ha risposto un altro dispositivo. Mostra un nuovo codice e riprova.';

  @override
  String get phonePairingUnreachable =>
      'Il telefono ha risposto, ma poi non sono riuscito a raggiungerlo. Se il computer ha chiesto l\'accesso alla rete locale, consentilo; poi mostra un nuovo codice e riprova.';

  @override
  String get phonePairingBadResponse =>
      'Il telefono ha risposto in un modo che non capisco: aggiorna l\'app sul telefono e su questo computer.';

  @override
  String get phoneFilesSearching => 'Cerco il telefono…';

  @override
  String get phoneFilesEmpty =>
      'Il telefono non ha file finiti da mostrare: qui compaiono i video e la musica che ha finito di scaricare.';

  @override
  String get phoneFilesNotFound => 'Non trovo il telefono.';

  @override
  String get phoneFilesNotFoundHint =>
      'Controlla che sia sulla stessa rete Wi-Fi di questo computer e che «Condividi in casa» sia accesa. Se hai ripristinato il telefono o reinstallato l\'app, abbinalo di nuovo.';

  @override
  String get phoneFilesRevoked =>
      'Il telefono ha tolto questo computer dai suoi dispositivi: abbinalo di nuovo per rivedere i suoi file.';

  @override
  String get phonePairAgain => 'Abbina di nuovo';

  @override
  String get phoneForget => 'Dimentica';

  @override
  String phoneForgetTitle(String name) {
    return 'Dimenticare «$name»?';
  }

  @override
  String get phoneForgetBody =>
      'Questo computer non vedrà più i suoi file. Per riaverli dovrai abbinarlo di nuovo.';

  @override
  String get phoneForgetFailed =>
      'Non sono riuscito a dimenticare il telefono. Riprova.';

  @override
  String get phoneFileKindVideo => 'Video';

  @override
  String get phoneFileKindAudio => 'Audio';

  @override
  String phoneFileDetails(String kind, String size) {
    return '$kind · $size';
  }

  @override
  String get phonePlayOpening => 'Apro il file dal telefono…';

  @override
  String get phonePlayFileGone => 'Il file non è più sul telefono.';

  @override
  String get phonePlayNotFound =>
      'Non trovo il telefono: controlla che sia sulla stessa rete Wi-Fi di questo computer e che «Condividi in casa» sia accesa.';

  @override
  String get phonePlayFailed =>
      'Non riesco ad aprire il file dal telefono: chiudi e riprova.';

  @override
  String get phonePairingNotSaved =>
      'Il telefono ha accettato l\'abbinamento, ma questo computer non è riuscito a salvarlo. Sul telefono togli dai dispositivi abbinati quello che qui non compare, poi mostra un nuovo codice.';

  @override
  String seriesEpisodeCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count episodi',
      one: '1 episodio',
    );
    return '$_temp0';
  }

  @override
  String seriesSeasonCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count stagioni',
      one: '1 stagione',
    );
    return '$_temp0';
  }

  @override
  String seriesSummary(String episodes, String seasons) {
    return '$episodes · $seasons';
  }

  @override
  String seasonTitle(int number) {
    final intl.NumberFormat numberNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String numberString = numberNumberFormat.format(number);

    return 'Stagione $numberString';
  }

  @override
  String get seasonSpecials => 'Speciali';

  @override
  String get episodesWithoutSeason => 'Episodi';

  @override
  String get episodeExtra => 'Extra';

  @override
  String episodeTitle(int number) {
    final intl.NumberFormat numberNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String numberString = numberNumberFormat.format(number);

    return 'Episodio $numberString';
  }

  @override
  String episodeRangeTitle(int first, int last) {
    final intl.NumberFormat firstNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String firstString = firstNumberFormat.format(first);
    final intl.NumberFormat lastNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String lastString = lastNumberFormat.format(last);

    return 'Episodi $firstString–$lastString';
  }

  @override
  String episodeVariantsShow(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Altre $count versioni',
      one: 'Un\'altra versione',
    );
    return '$_temp0';
  }

  @override
  String get episodeVariantsHide => 'Nascondi le altre versioni';

  @override
  String get episodeOtherVersionTaken => 'Hai già un\'altra versione';

  @override
  String seriesFileCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count file',
      one: '1 file',
    );
    return '$_temp0';
  }

  @override
  String seriesEpisodeCountSoFar(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count episodi trovati finora',
      one: '1 episodio trovato finora',
    );
    return '$_temp0';
  }

  @override
  String get seriesExpand => 'Mostra gli episodi';

  @override
  String get seriesCollapse => 'Nascondi gli episodi';

  @override
  String seasonDownloadCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Scarica $count episodi',
      one: 'Scarica l\'episodio',
    );
    return '$_temp0';
  }

  @override
  String seasonDownloadConfirmTitle(int count, String size) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Scarico $count episodi, $size',
      one: 'Scarico 1 episodio, $size',
    );
    return '$_temp0';
  }

  @override
  String get seasonDownloadConfirmBody =>
      'Gli episodi che hai già o che stai scaricando restano come sono.';

  @override
  String get seasonDownloadConfirm => 'Scarica';

  @override
  String get seasonDownloadKeep => 'No, lascia stare';

  @override
  String seasonQueued(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count episodi in coda',
      one: '1 episodio in coda',
    );
    return '$_temp0';
  }

  @override
  String seasonPartlyQueued(int started, int total) {
    return '$started di $total episodi in coda';
  }

  @override
  String seasonDoesNotFit(String size) {
    return 'Questi episodi non ci stanno: servono circa $size liberi. Libera spazio e riprova: puoi anche togliere dalla lista i file finiti con la X.';
  }

  @override
  String get lanOpenCamera => 'Apri la fotocamera';

  @override
  String get lanCameraMissing =>
      'Da qui non riesco ad aprire la fotocamera: aprila tu e inquadra il codice.';

  @override
  String get phonePlayStoppedByPhone =>
      'Il telefono ha interrotto la riproduzione.';

  @override
  String get phonePlayResume => 'Riprendi';

  @override
  String get settingsStopAlsoStopsSharing =>
      'Ferma anche la condivisione in casa.';

  @override
  String lanPlaybackPlaying(String device, String file) {
    return 'In riproduzione su $device: «$file»';
  }

  @override
  String get lanPlaybackStop => 'Interrompi';
}
