// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Italian (`it`).
class AppLocalizationsIt extends AppLocalizations {
  AppLocalizationsIt([String locale = 'it']) : super(locale);

  @override
  String get phonesIntro =>
      'Guarda qui i video e ascolta la musica che il telefono ha finito di scaricare, sulla rete di casa.';

  @override
  String get phonesEmpty =>
      'Non hai ancora abbinato un telefono: abbinane uno per vedere i suoi file.';

  @override
  String get phonesLoadFailed => 'Non riesco a leggere i telefoni abbinati.';

  @override
  String get phonesPairAction => 'Abbina un telefono';

  @override
  String phonePairedOn(DateTime date) {
    final intl.DateFormat dateDateFormat = intl.DateFormat.yMMMd(localeName);
    final String dateString = dateDateFormat.format(date);

    return 'Abbinato il $dateString';
  }

  @override
  String get actionRetry => 'Riprova';

  @override
  String get actionCancel => 'Annulla';

  @override
  String get pairingInstructions =>
      'Sul telefono, accendi «Condividi in casa» nelle impostazioni dell\'app, poi inquadra questo codice con la fotocamera.';

  @override
  String get pairingPrivacyNote =>
      'Il codice vale due minuti, come una password: non mostrarlo ad altri.';

  @override
  String pairingCountdown(String time) {
    return 'Il codice scade fra $time';
  }

  @override
  String get pairingPreparing => 'Preparo il codice…';

  @override
  String pairingClaiming(String name) {
    return '«$name» ha risposto: completo l\'abbinamento…';
  }

  @override
  String pairingSucceeded(String name) {
    return 'Abbinato con «$name».';
  }

  @override
  String get pairingOpenFiles => 'Vedi i file';

  @override
  String get pairingExpired =>
      'Il codice è scaduto senza che il telefono rispondesse. Controlla che la TV e il telefono siano sulla stessa rete di casa.';

  @override
  String get pairingNewCode => 'Mostra un nuovo codice';

  @override
  String get pairingNoAddress =>
      'La TV non ha un indirizzo sulla rete di casa: collegala al Wi-Fi o al cavo e riprova.';

  @override
  String get pairingClaimRejected =>
      'Il telefono ha rifiutato l\'abbinamento: un altro dispositivo potrebbe aver usato il codice prima della TV. Sul telefono togli dai dispositivi abbinati quello che non riconosci, poi mostra un nuovo codice.';

  @override
  String get pairingWrongCertificate =>
      'All\'indirizzo del telefono ha risposto un altro dispositivo. Mostra un nuovo codice e riprova.';

  @override
  String get pairingUnreachable =>
      'Il telefono ha risposto, ma poi non sono riuscito a raggiungerlo. Mostra un nuovo codice e riprova.';

  @override
  String get pairingBadResponse =>
      'Il telefono ha risposto in un modo che non capisco: aggiorna l\'app sul telefono e sulla TV.';

  @override
  String get pairingNotSaved =>
      'Il telefono ha accettato l\'abbinamento, ma la TV non è riuscita a salvarlo. Sul telefono togli dai dispositivi abbinati quello che qui non compare, poi mostra un nuovo codice.';

  @override
  String get phoneFilesSearching => 'Cerco il telefono…';

  @override
  String get phoneFilesEmpty =>
      'Il telefono non ha file finiti da mostrare: qui compaiono i video e la musica che ha finito di scaricare.';

  @override
  String get phoneFilesNotFound => 'Non trovo il telefono.';

  @override
  String get phoneFilesNotFoundHint =>
      'Controlla che sia sulla stessa rete di casa della TV e che «Condividi in casa» sia accesa. Se hai ripristinato il telefono o reinstallato l\'app, abbinalo di nuovo.';

  @override
  String get phoneFilesRevoked =>
      'Il telefono ha tolto la TV dai suoi dispositivi: abbinalo di nuovo per rivedere i suoi file.';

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
      'La TV non vedrà più i suoi file. Per riaverli dovrai abbinarlo di nuovo.';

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
  String get phonePlayOpening => 'Apro il file dal telefono…';

  @override
  String get phonePlayFileGone => 'Il file non è più sul telefono.';

  @override
  String get phonePlayNotFound =>
      'Non trovo il telefono: controlla che sia sulla stessa rete di casa della TV e che «Condividi in casa» sia accesa.';

  @override
  String get phonePlayFailed =>
      'Non riesco ad aprire il file dal telefono: torna indietro e riprova.';

  @override
  String get playerPlay => 'Riproduci';

  @override
  String get playerPause => 'Pausa';

  @override
  String get playerBuffering => 'Sto caricando';

  @override
  String get playerSeekBar =>
      'Posizione nel file: le frecce saltano di dieci secondi';

  @override
  String get playerError =>
      'Non riesco a far partire questo file. Prova un altro punto, o riprova più tardi.';

  @override
  String playerTime(String minutes, String seconds) {
    return '$minutes:$seconds';
  }

  @override
  String playerTimeHours(String hours, String minutes, String seconds) {
    return '$hours:$minutes:$seconds';
  }

  @override
  String get phonePlaySuspended =>
      'Ho fermato la riproduzione quando sei uscito dall\'app.';

  @override
  String get phonePlayResume => 'Riprendi';

  @override
  String get phonePlayStoppedByPhone =>
      'Il telefono ha interrotto la riproduzione.';
}
