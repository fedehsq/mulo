// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get phonesIntro =>
      'Watch the videos and play the music your phone has finished downloading, over your home network.';

  @override
  String get phonesEmpty =>
      'You haven\'t paired a phone yet: pair one to see its files.';

  @override
  String get phonesLoadFailed => 'I can\'t read the paired phones.';

  @override
  String get phonesPairAction => 'Pair a phone';

  @override
  String phonePairedOn(DateTime date) {
    final intl.DateFormat dateDateFormat = intl.DateFormat.yMMMd(localeName);
    final String dateString = dateDateFormat.format(date);

    return 'Paired on $dateString';
  }

  @override
  String get actionRetry => 'Retry';

  @override
  String get actionCancel => 'Cancel';

  @override
  String get pairingInstructions =>
      'On the phone, turn on “Home sharing” in the app\'s settings, then point the camera at this code.';

  @override
  String get pairingPrivacyNote =>
      'The code works for two minutes, like a password: don\'t show it to anyone else.';

  @override
  String pairingCountdown(String time) {
    return 'The code expires in $time';
  }

  @override
  String get pairingPreparing => 'Preparing the code…';

  @override
  String pairingClaiming(String name) {
    return '“$name” answered: finishing the pairing…';
  }

  @override
  String pairingSucceeded(String name) {
    return 'Paired with “$name”.';
  }

  @override
  String get pairingOpenFiles => 'See the files';

  @override
  String get pairingExpired =>
      'The code expired before the phone answered. Check that the TV and the phone are on the same home network.';

  @override
  String get pairingNewCode => 'Show a new code';

  @override
  String get pairingNoAddress =>
      'The TV has no address on your home network: connect it to the Wi-Fi or a cable and try again.';

  @override
  String get pairingClaimRejected =>
      'The phone refused the pairing: another device may have used the code before the TV. On the phone, remove any paired device you don\'t recognise, then show a new code.';

  @override
  String get pairingWrongCertificate =>
      'Another device answered at the phone\'s address. Show a new code and try again.';

  @override
  String get pairingUnreachable =>
      'The phone answered, but then I couldn\'t reach it. Show a new code and try again.';

  @override
  String get pairingBadResponse =>
      'The phone answered in a way I don\'t understand: update the app on the phone and on the TV.';

  @override
  String get pairingNotSaved =>
      'The phone accepted the pairing, but the TV couldn\'t save it. On the phone, remove the paired device that doesn\'t show up here, then show a new code.';

  @override
  String get phoneFilesSearching => 'Looking for the phone…';

  @override
  String get phoneFilesEmpty =>
      'The phone has no finished files to show: the videos and music it has finished downloading appear here.';

  @override
  String get phoneFilesNotFound => 'I can\'t find the phone.';

  @override
  String get phoneFilesNotFoundHint =>
      'Check that it\'s on the same home network as the TV and that “Home sharing” is on. If you reset the phone or reinstalled the app, pair it again.';

  @override
  String get phoneFilesRevoked =>
      'The phone removed the TV from its devices: pair it again to see its files.';

  @override
  String get phonePairAgain => 'Pair again';

  @override
  String get phoneForget => 'Forget';

  @override
  String phoneForgetTitle(String name) {
    return 'Forget “$name”?';
  }

  @override
  String get phoneForgetBody =>
      'The TV won\'t see its files any more. To get them back you\'ll have to pair it again.';

  @override
  String get phoneForgetFailed => 'I couldn\'t forget the phone. Try again.';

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
  String get phonePlayOpening => 'Opening the file from the phone…';

  @override
  String get phonePlayFileGone => 'The file is no longer on the phone.';

  @override
  String get phonePlayNotFound =>
      'I can\'t find the phone: check that it\'s on the same home network as the TV and that “Home sharing” is on.';

  @override
  String get phonePlayFailed =>
      'I can\'t open the file from the phone: go back and try again.';

  @override
  String get playerPlay => 'Play';

  @override
  String get playerPause => 'Pause';

  @override
  String get playerBuffering => 'Loading';

  @override
  String get playerSeekBar =>
      'Position in the file: the arrows jump ten seconds';

  @override
  String get playerError =>
      'I can\'t play this file. Try another point, or try again later.';

  @override
  String playerTime(String minutes, String seconds) {
    return '$minutes:$seconds';
  }

  @override
  String playerTimeHours(String hours, String minutes, String seconds) {
    return '$hours:$minutes:$seconds';
  }

  @override
  String get phonePlaySuspended => 'I stopped playback when you left the app.';

  @override
  String get phonePlayResume => 'Resume';

  @override
  String get phonePlayStoppedByPhone => 'The phone stopped playback.';
}
