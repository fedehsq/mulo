// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get actionRetry => 'Retry';

  @override
  String get actionRefresh => 'Refresh';

  @override
  String get actionClear => 'Clear search text';

  @override
  String get actionDownload => 'Download';

  @override
  String get actionDownloadQueued => 'Queued';

  @override
  String get actionPause => 'Pause';

  @override
  String get actionResume => 'Resume';

  @override
  String get downloadStatusCompleted => 'Done';

  @override
  String get downloadStatusPaused => 'Paused';

  @override
  String get errorGeneric => 'Something went wrong. Try again in a moment.';

  @override
  String get errorDaemonStarting =>
      'The engine is still starting: give it a moment.';

  @override
  String get connectionOptimal => 'Connected';

  @override
  String get connectionLimited => 'Limited connection';

  @override
  String get connectionConnecting => 'Connecting';

  @override
  String get connectionDisconnected => 'Not connected';

  @override
  String get advancedOptionsTitle => 'Technical details';

  @override
  String advancedAntiFakeHint(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Anti-fake filter enabled ($count suspicious results hidden)',
      one: 'Anti-fake filter enabled (1 suspicious result hidden)',
      zero: 'Anti-fake filter and source ranking enabled',
    );
    return '$_temp0';
  }

  @override
  String searchInProgress(String query) {
    return 'Looking for “$query”…';
  }

  @override
  String networkEd2kConnected(String server, String idType) {
    return 'eD2k: connected to $server ($idType)';
  }

  @override
  String get networkEd2kDisconnected => 'eD2k: not connected';

  @override
  String networkKadConnected(String mode) {
    return 'Kad: connected ($mode)';
  }

  @override
  String get networkKadConnectedUnknownMode => 'Kad: connected';

  @override
  String get networkKadDisconnected => 'Kad: not connected';

  @override
  String get idHigh => 'HighID';

  @override
  String get idLow => 'LowID';

  @override
  String get kadOpen => 'open';

  @override
  String get kadFirewalled => 'firewalled';

  @override
  String get searchHint => 'Search for a file…';

  @override
  String get searchEmptyPrompt =>
      'Type what you\'re looking for: a title, an artist, a name.';

  @override
  String searchNoResults(String query) {
    return 'I found nothing for “$query”. Try other words.';
  }

  @override
  String get brandName => 'Mulo.';

  @override
  String get brandTagline => 'Simple sharing, zero setup';

  @override
  String get openSourceLicenses => 'Open-source licences';

  @override
  String get statusPillOptimal => 'Connected';

  @override
  String get statusPillConnecting => 'Connecting';

  @override
  String get statusPillDisconnected => 'Not connected';

  @override
  String get tabSearch => 'Search';

  @override
  String get tabDownloads => 'Downloads';

  @override
  String get tabSettings => 'Settings';

  @override
  String get categoryAll => 'All';

  @override
  String get categoryDocuments => 'Documents and books';

  @override
  String get categoryVideo => 'Video';

  @override
  String get categoryAudio => 'Music and audio';

  @override
  String get categorySoftware => 'Programs';

  @override
  String get searchResultsFoundTitle => 'Here\'s what I found';

  @override
  String get searchOtherResults => 'Other results';

  @override
  String searchResultsReadyBadge(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files ready',
      one: '1 file ready',
      zero: '0 files ready',
    );
    return '$_temp0';
  }

  @override
  String get availabilityGood => 'Several people have it';

  @override
  String searchAntiFakeBanner(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'I hid $count files whose names looked dangerous. It\'s only a check on the name: I can\'t guarantee the others are safe.',
      one:
          'I hid 1 file whose name looked dangerous. It\'s only a check on the name: I can\'t guarantee the others are safe.',
      zero:
          'I hide files whose name looks dangerous. It\'s only a check on the name: I can\'t guarantee the others are safe.',
    );
    return '$_temp0';
  }

  @override
  String get privacyFooterLead => 'Good to know:';

  @override
  String get privacyFooterBody =>
      'like every app of this kind, it shares the files you download with other people, and those who exchange files with you can see your Internet address. Only download what you have the right to share.';

  @override
  String get transfersActivityTitle => 'Downloads and uploads';

  @override
  String get totalDownloadSpeedLabel => 'Coming in';

  @override
  String get totalUploadSpeedLabel => 'Going out';

  @override
  String get downloadsTabActive => 'In progress';

  @override
  String get downloadsTabCompleted => 'Finished';

  @override
  String get downloadsEmptyActive =>
      'I\'m not downloading anything. Search for a file and I\'ll get started.';

  @override
  String get downloadsEmptyCompleted =>
      'Finished files show up here. None yet.';

  @override
  String get uploadsCardTitle => 'Files you send to others';

  @override
  String get uploadsThankYouTitle => 'Thank you for keeping the network alive!';

  @override
  String get uploadsThankYouBody =>
      'The files you downloaded stay available to others, just as theirs are to you.';

  @override
  String get worldNetworkTitle => 'The network worldwide';

  @override
  String get worldIndexedFilesLabel => 'Files available';

  @override
  String get worldConnectedUsersLabel => 'People connected to the network';

  @override
  String get verifyAndUpdateTitle => 'Connection trouble?';

  @override
  String get verifyAndUpdateSubtitle =>
      'If something isn\'t connected, I\'ll try again right away.';

  @override
  String get actionReconnectNetwork => 'Try connecting again';

  @override
  String get advancedTechnicalLink => 'Technical details';

  @override
  String get settingsStorageSectionTitle => 'Downloads and space';

  @override
  String get settingsStorageSectionHint => 'On this device';

  @override
  String get settingsSaveFolderTitle => 'Save folder';

  @override
  String get settingsSaveFolderPath => 'Internal storage > Download > Mulo';

  @override
  String get settingsSaveFolderAppDocuments => 'Files > On My iPhone > Mulo.';

  @override
  String get settingsSaveFolderAppDocumentsIpad => 'Files > On My iPad > Mulo.';

  @override
  String get badgeAutomatic => 'Automatic';

  @override
  String get actionChangeFolder => 'Change';

  @override
  String get actionResetFolder => 'Reset';

  @override
  String get saveFolderUnavailable =>
      'I can\'t find the folder you chose any more: for now I\'m saving to the default folder, and I\'ll go back to it if it turns up.';

  @override
  String get saveFolderDownloadsUnavailable =>
      'I can\'t write to the Downloads folder, so I save here. If you give me access, I\'ll go back to it the next time I start.';

  @override
  String get saveFolderCopiesHalted =>
      'I can\'t read the list of copies I\'ve already made: so as not to redo them all, I\'m not making any for now. Finished files stay in the engine\'s folder.';

  @override
  String get saveFolderChooseFailed =>
      'I can\'t use this folder: choose another one.';

  @override
  String get settingsDiskSpaceTitle => 'Space for downloads';

  @override
  String get settingsDiskStopTitle => 'I stop when space runs out';

  @override
  String settingsDiskStopSubtitle(String free, String threshold) {
    return 'Free space: $free. I stop if less than $threshold is left.';
  }

  @override
  String get diskStopOffTitle => 'Remove the space limit?';

  @override
  String get diskStopOffBody =>
      'Without a limit I can fill all the free space: other apps would stop working properly, and the files I\'m downloading could get damaged.';

  @override
  String get diskStopOffConfirm => 'Remove the limit';

  @override
  String get diskStopOffKeep => 'Keep it on';

  @override
  String get settingsSpeedSectionTitle => 'Speed';

  @override
  String get settingsSpeedTapHint => 'Tap to change';

  @override
  String get speedProfileMaxTitle => 'Maximum speed';

  @override
  String get speedProfileMaxBadge => 'Default';

  @override
  String get speedProfileMaxBody =>
      'I download as fast as I can, with no limits.';

  @override
  String get speedProfileBalancedTitle => 'Balanced';

  @override
  String get speedProfileBalancedBody =>
      'I slow down a bit, to leave room for the other things you do online.';

  @override
  String get speedProfileNightTitle => 'Light';

  @override
  String get speedProfileNightBody =>
      'I download slowly, so I don\'t get in the way of anyone sharing your connection.';

  @override
  String get settingsMobileDataSectionTitle => 'Mobile data';

  @override
  String get settingsWifiOnlyTitle => 'Download on Wi-Fi only';

  @override
  String get settingsWifiOnlySubtitle => 'So I don\'t use up your mobile data';

  @override
  String get settingsKeepAliveTitle => 'Keep downloading with the screen off';

  @override
  String get settingsKeepAliveSubtitle =>
      'I keep the engine running with a silent audio track. It uses much more battery, and iOS can still stop it, for example during a call.';

  @override
  String get actionDownloadAlreadyHave => 'Already downloaded';

  @override
  String get downloadStartFailed =>
      'I couldn\'t start the download. Try again in a moment.';

  @override
  String get linkAccepted =>
      'Done: you\'ll find the file in the Downloads tab.';

  @override
  String get linkRejected =>
      'I can\'t use this link: check that it\'s complete. The file may already be in your downloads.';

  @override
  String get statusPillUnavailable => 'Not responding';

  @override
  String get statusPillStarting => 'Starting';

  @override
  String get errorEngineNotResponding =>
      'The engine isn\'t responding: I keep trying, you don\'t need to do anything.';

  @override
  String get networkOptimalTitle => 'Connected';

  @override
  String get networkOptimalBody =>
      'You\'re connected: you can search and download.';

  @override
  String get networkConnectingTitle => 'Connecting';

  @override
  String get networkConnectingBody =>
      'I\'m looking for other people to connect to: you don\'t need to do anything, it only takes a moment.';

  @override
  String get networkDisconnectedTitle => 'You\'re not connected';

  @override
  String get networkDisconnectedBody =>
      'You can\'t search or download right now. Check your Internet connection, then tap “Try connecting again” below.';

  @override
  String get networkUnavailableTitle => 'The engine isn\'t responding';

  @override
  String get networkUnavailableBody =>
      'I keep trying. If it doesn\'t clear up, close the app and open it again.';

  @override
  String get networkStartingTitle => 'Starting the engine';

  @override
  String get networkStartingBody =>
      'You don\'t need to do anything: it only takes a moment.';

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
      'Trying again: the status above updates by itself.';

  @override
  String get reconnectNotNeeded =>
      'You\'re already connected: nothing else to do.';

  @override
  String get reconnectFailed => 'That didn\'t work: try again in a moment.';

  @override
  String get downloadStatusHashing => 'Checking the file';

  @override
  String get downloadStatusAllocating => 'Preparing space for the file';

  @override
  String get downloadStatusCompleting => 'Almost done: saving the file';

  @override
  String get downloadStatusErroneous =>
      'This file got stuck on an error. Cancel it and search for it again.';

  @override
  String get downloadStatusInsufficientDisk =>
      'Almost out of space: free some up, then tap Resume. You can also remove finished files from the list with the X.';

  @override
  String get downloadStatusUnknown =>
      'I can\'t tell how this file is doing. Try refreshing.';

  @override
  String get downloadsLoadFailed => 'I can\'t read the list of downloads.';

  @override
  String get downloadActionFailed =>
      'That didn\'t work. Try again in a moment.';

  @override
  String get actionRemoveFromList => 'Remove from list';

  @override
  String get actionCancelDownload => 'Cancel the download';

  @override
  String get cancelDownloadTitle => 'Cancel this download?';

  @override
  String cancelDownloadBody(String name) {
    return 'I\'ll stop downloading “$name” and delete the part that has arrived.';
  }

  @override
  String get cancelDownloadConfirm => 'Yes, cancel';

  @override
  String get cancelDownloadKeep => 'No, keep going';

  @override
  String get preferencesLoadFailed => 'I can\'t read the settings.';

  @override
  String get settingsSaveFailed =>
      'I couldn\'t save the change. Try again in a moment.';

  @override
  String get searchSortMostAvailableFirst => 'Easiest to download first';

  @override
  String get availabilityHigh => 'Lots of people have it';

  @override
  String get availabilityLow => 'Few people have it';

  @override
  String get availabilityNone => 'Nobody has it right now';

  @override
  String get fileTypeVideo => 'Video';

  @override
  String get fileTypeAudio => 'Music or audio';

  @override
  String get fileTypePicture => 'Picture';

  @override
  String get fileTypeText => 'Text or book';

  @override
  String get fileTypeProgram => 'Program';

  @override
  String get fileTypeArchive => 'Compressed archive';

  @override
  String get fileTypeDiscImage => 'Disc image';

  @override
  String get fileTypeUnknown => 'File';

  @override
  String get fileTypeLinkList => 'Link list';

  @override
  String get linkListExplanation =>
      'It holds only links to the files, not the files.';

  @override
  String get completedGroupVideo => 'Video';

  @override
  String get completedGroupAudio => 'Music and audio';

  @override
  String get completedGroupPicture => 'Pictures';

  @override
  String get completedGroupText => 'Texts and books';

  @override
  String get completedGroupProgram => 'Programs';

  @override
  String get completedGroupArchive => 'Compressed archives';

  @override
  String get completedGroupDiscImage => 'Disc images';

  @override
  String get completedGroupOther => 'Other files';

  @override
  String get searchStillRunning => 'Still searching…';

  @override
  String get searchClosedNote =>
      'This search has expired: run it again to download from it.';

  @override
  String get actionSearchAgain => 'Search again';

  @override
  String fileDoesNotFit(String size) {
    return 'This file won\'t fit: it needs about $size free. Free some up and try again: you can also remove finished files from the list with the X.';
  }

  @override
  String uploadsSending(String speed) {
    return 'You are now sending at $speed';
  }

  @override
  String get uploadsIdle => 'You are not sending anything right now';

  @override
  String storageFreeLabel(String size) {
    return 'Free space: $size';
  }

  @override
  String get downloadEtaUnderMinute => 'Less than a minute left';

  @override
  String downloadEtaMinutes(int count) {
    return 'About $count minutes left';
  }

  @override
  String downloadEtaHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'About $count hours left',
      one: 'About 1 hour left',
    );
    return '$_temp0';
  }

  @override
  String downloadEtaDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'About $count days left',
      one: 'About 1 day left',
    );
    return '$_temp0';
  }

  @override
  String get downloadEtaVeryLong =>
      'It will take a long time: more than a month';

  @override
  String get reconnectAlreadyConnecting =>
      'I\'m already trying to connect: give it a moment.';

  @override
  String get statusPillNotReady => 'Not ready';

  @override
  String get networkNotReadyTitle => 'The engine isn\'t ready';

  @override
  String get networkNotReadyBody =>
      'Give it a moment. If it doesn\'t clear up, close the app and open it again.';

  @override
  String get exportPreparing => 'Preparing the file';

  @override
  String get exportReady => 'Ready: it\'s in the save folder';

  @override
  String get exportNoSpace =>
      'There\'s no room to copy it. Free up some space on the phone and I\'ll try again on my own.';

  @override
  String get exportFailed => 'I couldn\'t copy it. I\'ll try again on my own.';

  @override
  String get actionOpenFile => 'Open';

  @override
  String get actionShowInFolder => 'Show in folder';

  @override
  String get openNoApp => 'I can\'t find an app that opens this file';

  @override
  String get openMissing => 'The file is no longer in the save folder';

  @override
  String get openNotAllowed =>
      'To be safe, I don\'t open this kind of file from here: you\'ll find it in the folder.';

  @override
  String get removeCompletedTitle => 'Remove from the list?';

  @override
  String get removeCompletedBody =>
      'The file stays in the save folder. I\'ll stop sharing it with others.';

  @override
  String get removeCompletedConfirm => 'Yes, remove';

  @override
  String get removeCompletedKeep => 'No, keep it';

  @override
  String get removeNotConfirmed =>
      'I can\'t check the copy in the save folder, so I\'m not removing anything. Try again in a moment.';

  @override
  String get removeOnlyCopyTitle => 'Delete the file?';

  @override
  String get removeOnlyCopyBody =>
      'I can\'t find a copy of this file in the save folder: removing it from the list also deletes it from the disk, and I\'ll stop sharing it.';

  @override
  String get removeOnlyCopyConfirm => 'Yes, delete';

  @override
  String get removeCopyGone =>
      'The copy in the save folder is gone, so I\'m not removing anything. Tap the X again if you want to delete the file.';

  @override
  String get statusPillWaitingWifi => 'Waiting for Wi-Fi';

  @override
  String get waitingWifiTitle =>
      'Waiting for Wi-Fi: then I\'ll carry on by myself';

  @override
  String get waitingWifiBody =>
      'The phone is on mobile data: you don\'t need to do anything. Another phone\'s hotspot counts as mobile data too.';

  @override
  String get downloadWaitingWifi => 'Waiting for Wi-Fi';

  @override
  String get statusPillStopped => 'Stopped';

  @override
  String get engineStoppedTitle => 'The engine is stopped';

  @override
  String get engineStoppedBody =>
      'You stopped it: it doesn\'t download or send files. It stays stopped until you tap “Restart”.';

  @override
  String get downloadEngineStopped => 'Stopped';

  @override
  String get statusPillFailed => 'Won\'t start';

  @override
  String get engineFailedTitle => 'The engine can\'t start';

  @override
  String get engineFailedMissingBinaries =>
      'A part of the app is missing. Try installing it again.';

  @override
  String get engineFailedGaveUp =>
      'I tried several times, but it won\'t start.';

  @override
  String get engineFailedStorage =>
      'I can\'t reach the storage where I keep the files. Check the memory card.';

  @override
  String get engineFailedRefused =>
      'Something on this device did not let the engine start.';

  @override
  String get engineFailedPortInUse =>
      'Another program is using the port the engine needs. Close that program, then close the app and open it again.';

  @override
  String get engineFailedStaleLock =>
      'The engine\'s data folder holds a muleLock file left by another run, and I can\'t prove it\'s mine. If the engine isn\'t running elsewhere, delete that file, then close the app and open it again.';

  @override
  String get engineFailedAdviceRestart => 'Tap “Restart”.';

  @override
  String get engineFailedAdviceReopen => 'Close the app and open it again.';

  @override
  String engineFailedBody(String reason, String advice) {
    return '$reason $advice';
  }

  @override
  String get actionRestartEngine => 'Restart';

  @override
  String get wifiOnlyOffWarning => 'Heads up: I can now use your mobile data.';

  @override
  String get searchStillConnecting =>
      'I\'m still connecting: try again in a moment.';

  @override
  String get errorEngineTryAgain =>
      'The engine isn\'t responding. Try again in a moment.';

  @override
  String get removeCopyMissing =>
      'The copy in the save folder is gone: I\'m making it again. The file stays here.';

  @override
  String get removeDifferentFile =>
      'This isn\'t the file I copied: I\'m not removing it.';

  @override
  String get openRecopying =>
      'The copy in the save folder is gone: I\'m making it again.';

  @override
  String get exportWaitingEngine =>
      'I\'ll copy it to the folder when you restart the engine';

  @override
  String get meteredWifiTitle => 'This Wi-Fi counts data';

  @override
  String get meteredWifiBody =>
      'It works like a phone\'s hotspot, so downloads are waiting. If that\'s fine with you, turn off “Download on Wi-Fi only”.';

  @override
  String get actionOpenWifiSwitch => 'Go to the switch';

  @override
  String get settingsEngineSectionTitle => 'Engine';

  @override
  String get settingsSharingNote =>
      'While it\'s on, the engine sends other people pieces of the files you downloaded: that\'s how this network works.';

  @override
  String get actionStopEngine => 'Stop the engine';

  @override
  String get notificationsOffNote =>
      'Notifications are off: I won\'t tell you when a file is ready. You\'ll still see it in the Downloads tab.';

  @override
  String get actionOpenSystemSettings => 'Open settings';

  @override
  String get fileReadyOfferTitle =>
      'Would you like a notice when a file is ready?';

  @override
  String get fileReadyOfferBody =>
      'The phone will ask for permission. It\'s only for this, and I work without it too.';

  @override
  String get fileReadyOfferAccept => 'Yes, tell me';

  @override
  String get fileReadyOfferDecline => 'No, thanks';

  @override
  String downloadStatusStoppedBelow(String size) {
    return 'Almost out of space: I stop if less than $size is left. Free some up, then tap Resume. You can also remove finished files from the list with the X.';
  }

  @override
  String get wifiOnlyRefused =>
      'I couldn\'t change the setting: it stays as it was. Try again in a moment.';

  @override
  String get speedProfileCustomTitle => 'Custom limits';

  @override
  String speedProfileCustomBody(String down, String up) {
    return 'Set somewhere else: incoming $down, outgoing $up. Tap a profile to replace them.';
  }

  @override
  String get speedLimitNone => 'no limit';

  @override
  String get conflictDownloadCompleted =>
      'This file has already finished: you\'ll find it under Finished.';

  @override
  String get conflictDownloadHashing =>
      'I\'m still checking this file. Try again in a moment.';

  @override
  String get conflictSelectionChanged =>
      'The file changed in the meantime. Try again.';

  @override
  String privacyFooter(String lead, String body) {
    return '$lead $body';
  }

  @override
  String downloadProgressLine(String done, String total, double percent) {
    final intl.NumberFormat percentNumberFormat =
        intl.NumberFormat.percentPattern(localeName);
    final String percentString = percentNumberFormat.format(percent);

    return '$done of $total • $percentString';
  }

  @override
  String storageFreeStopsBelow(String size, String threshold) {
    return 'Free space: $size. Downloads stop if less than $threshold is left.';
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
  String get serversTitle => 'eD2k servers';

  @override
  String get serversAutoPriorityNote =>
      'I pick each server\'s priority on my own, from how many users it has and how fast it answers.';

  @override
  String get serverPriorityHigh => 'High priority';

  @override
  String get serverPriorityNormal => 'Normal priority';

  @override
  String get serverPriorityLow => 'Low priority';

  @override
  String get serverConnectedBadge => 'Connected';

  @override
  String serverStatsLine(String users, String files, String ping) {
    return 'Users $users · Files $files · Ping $ping';
  }

  @override
  String serverPingValue(int ms) {
    return '$ms ms';
  }

  @override
  String get actionConnectToServer => 'Connect';

  @override
  String get actionRemoveServer => 'Remove';

  @override
  String get removeServerTitle => 'Remove this server?';

  @override
  String removeServerBody(String name) {
    return '“$name” will no longer be in the list. You can always add it again.';
  }

  @override
  String get removeServerKeep => 'No, keep it';

  @override
  String get removeServerConfirm => 'Yes, remove';

  @override
  String get serverListEmpty => 'No servers in the list.';

  @override
  String get actionAddServer => 'Add a server';

  @override
  String get serverAddressLabel => 'Address (IP:port)';

  @override
  String get serverAddressHint => '203.0.113.5:4661';

  @override
  String get serverAddressInvalid =>
      'Enter an IP and a port, for example 203.0.113.5:4661.';

  @override
  String get serverNameLabel => 'Name (optional)';

  @override
  String get actionAdd => 'Add';

  @override
  String get actionCancel => 'Cancel';

  @override
  String get actionUpdateServerList => 'Update the list from a URL';

  @override
  String get urlLabel => 'Web address (URL)';

  @override
  String get urlInvalid =>
      'Enter an address starting with http:// or https://.';

  @override
  String get actionUpdate => 'Update';

  @override
  String serverConnectRequested(String name) {
    return 'Trying to connect to $name.';
  }

  @override
  String get serverRemoved => 'Server removed from the list.';

  @override
  String get serverAdded =>
      'Server added: it will show up in the list shortly.';

  @override
  String get serverListUpdateRequested =>
      'Download started: the new servers will show up shortly.';

  @override
  String engineRejectedReason(String reason) {
    return 'The engine refused: $reason';
  }

  @override
  String get kadTitle => 'Kad network';

  @override
  String get actionUpdateKadNodes => 'Update the nodes from a URL';

  @override
  String get updateKadNodesNote =>
      'Kad stops for a moment and starts again with the new nodes.';

  @override
  String get kadNodesUpdateRequested =>
      'Download started: Kad will restart with the new nodes.';

  @override
  String get actionBootstrapKad => 'Start from a node';

  @override
  String get kadBootstrapRequested => 'Request sent to the node.';

  @override
  String get actionPreview => 'Preview';

  @override
  String get previewTitle => 'Preview';

  @override
  String get previewNote =>
      'This is only a preview, to check it\'s the right file: you can watch just the part that has arrived.';

  @override
  String get previewOpening => 'Getting the preview ready…';

  @override
  String get previewWaitingParts =>
      'I\'m waiting for the pieces of the file I need to start: I\'ll begin as soon as they arrive.';

  @override
  String get previewHeld =>
      'This part of the file hasn\'t arrived yet: I\'ll carry on as soon as it does.';

  @override
  String get previewSuspended => 'I stopped the preview when you left the app.';

  @override
  String get previewResume => 'Resume';

  @override
  String get previewFailedUnsupported => 'I can\'t preview this kind of file.';

  @override
  String get previewFailedNotFound => 'The download is gone.';

  @override
  String get previewFailedUnavailable =>
      'I can\'t read the file right now. Try again in a moment.';

  @override
  String get previewPlay => 'Play';

  @override
  String get previewPause => 'Pause';

  @override
  String get previewBuffering => 'Loading';

  @override
  String get previewSeekBar =>
      'Position in the file: you can only jump to parts that have arrived';

  @override
  String get previewPlayerError =>
      'I can\'t play this file. Try another point, or try again later.';

  @override
  String previewTime(String minutes, String seconds) {
    return '$minutes:$seconds';
  }

  @override
  String previewTimeHours(String hours, String minutes, String seconds) {
    return '$hours:$minutes:$seconds';
  }

  @override
  String get actionClose => 'Close';

  @override
  String get lanSectionTitle => 'Home sharing';

  @override
  String get lanToggleTitle => 'Share finished files';

  @override
  String get lanStateListening =>
      'On: your paired devices can see your finished files on the home network.';

  @override
  String get lanStateOff => 'Off: no device can see your files.';

  @override
  String get lanStateStarting => 'Starting…';

  @override
  String get lanStateNoWifi => 'Paused: you\'re not connected to Wi-Fi.';

  @override
  String get lanStateNoIpv4 =>
      'Paused: this Wi-Fi didn\'t give me an address I can use.';

  @override
  String get lanStateUnknownNetwork =>
      'Paused: you haven\'t paired a device on this network yet.';

  @override
  String get lanStateBindFailed => 'Paused: another app is using the port.';

  @override
  String get lanEngineStoppedNote =>
      'The engine is stopped: I\'m only sharing your files at home.';

  @override
  String get lanUploadLoweredNote =>
      'While you\'re watching a file on another device, I send less to other people, so the video doesn\'t stall.';

  @override
  String get lanPairHint =>
      'To pair a computer or a TV, point your camera at the QR code it shows.';

  @override
  String get lanClientsTitle => 'Paired devices';

  @override
  String get lanClientsEmpty => 'You haven\'t paired any devices yet.';

  @override
  String lanClientPairedOn(DateTime date) {
    final intl.DateFormat dateDateFormat = intl.DateFormat.yMMMd(localeName);
    final String dateString = dateDateFormat.format(date);

    return 'Paired on $dateString';
  }

  @override
  String get lanRevokeTooltip => 'Remove device';

  @override
  String lanRevokeTitle(String name) {
    return 'Remove “$name”?';
  }

  @override
  String get lanRevokeBody =>
      'It won\'t see your files any more. To get it back you\'ll have to pair it again.';

  @override
  String get lanRevokeConfirm => 'Remove';

  @override
  String get pairTitle => 'Pair a device';

  @override
  String get pairReadyQuestion =>
      'Do you want this device to see the phone\'s finished files on the home network?';

  @override
  String pairAddress(String host) {
    return 'Address: $host';
  }

  @override
  String get pairUnknownNetworkWarning =>
      'This network is new: pair only if the code is on your screen right now.';

  @override
  String get pairAction => 'Pair';

  @override
  String get pairInProgress => 'Pairing…';

  @override
  String get pairNoOffer => 'There\'s no pairing to confirm.';

  @override
  String get pairInvalid => 'This code doesn\'t work: scan it again.';

  @override
  String get pairExpired =>
      'The code has expired: show a new one on the other screen.';

  @override
  String get pairUnavailable => 'Home sharing isn\'t available on this device.';

  @override
  String get pairSharingOff => 'To pair a device, turn on home sharing.';

  @override
  String get pairTurnOnSharing => 'Turn on sharing';

  @override
  String get pairServiceStopped =>
      'Sharing is starting, try again in a moment.';

  @override
  String get pairBindFailed => 'Another app is using the port: I can\'t pair.';

  @override
  String get pairNoWifi => 'Connect to your home Wi-Fi.';

  @override
  String get pairNoIpv4 =>
      'This Wi-Fi didn\'t give me an address I can use: I can\'t pair.';

  @override
  String get pairNotSameNetwork => 'This device isn\'t on your home network.';

  @override
  String get pairAnnounceFailed =>
      'The other device didn\'t answer. If it\'s a computer, check that its firewall allows the app and that its network isn\'t set to “public”.';

  @override
  String get pairCancelled => 'Pairing cancelled.';

  @override
  String pairPaired(String name) {
    return 'Paired! Check that the other device shows success too: if it doesn\'t, remove “$name” from your paired devices.';
  }

  @override
  String get tabPhones => 'On the phone';

  @override
  String get phonesTitle => 'Paired phones';

  @override
  String get phonesIntro =>
      'Watch the videos and play the music your phone has finished downloading, over your home network.';

  @override
  String get phonesEmpty => 'You haven\'t paired a phone yet.';

  @override
  String get phonesLoadFailed =>
      'I can\'t read the paired phones from the keychain.';

  @override
  String get phonesPairAction => 'Pair a phone';

  @override
  String get phonePairingInstructions =>
      'On the phone, turn on “Home sharing” in the app\'s settings, then point the camera at this code.';

  @override
  String get phonePairingPrivacyNote =>
      'The code works for two minutes, like a password: don\'t show it to anyone else.';

  @override
  String phonePairingCountdown(String time) {
    return 'The code expires in $time';
  }

  @override
  String get phonePairingPreparing => 'Preparing the code…';

  @override
  String phonePairingClaiming(String name) {
    return '“$name” answered: finishing the pairing…';
  }

  @override
  String phonePairingSucceeded(String name) {
    return 'Paired with “$name”.';
  }

  @override
  String get phonePairingOpenFiles => 'See the files';

  @override
  String get phonePairingExpired =>
      'The code expired before the phone answered.';

  @override
  String get phonePairingFirewallHint =>
      'If the phone says the computer didn\'t answer, check this computer\'s firewall: it must allow incoming connections to the app and, on Windows, the network must not be set to “public”.';

  @override
  String get phonePairingNewCode => 'Show a new code';

  @override
  String get phonePairingNoAddress =>
      'This computer has no address on your home network: connect it to the Wi-Fi or a cable and try again.';

  @override
  String get phonePairingClaimRejected =>
      'The phone refused the pairing: another device may have used the code before this computer. On the phone, remove any paired device you don\'t recognise, then show a new code.';

  @override
  String get phonePairingWrongCertificate =>
      'Another device answered at the phone\'s address. Show a new code and try again.';

  @override
  String get phonePairingUnreachable =>
      'The phone answered, but then I couldn\'t reach it. If this computer asked for access to the local network, allow it; then show a new code and try again.';

  @override
  String get phonePairingBadResponse =>
      'The phone answered in a way I don\'t understand: update the app on the phone and on this computer.';

  @override
  String get phoneFilesSearching => 'Looking for the phone…';

  @override
  String get phoneFilesEmpty =>
      'The phone has no finished files to show: the videos and music it has finished downloading appear here.';

  @override
  String get phoneFilesNotFound => 'I can\'t find the phone.';

  @override
  String get phoneFilesNotFoundHint =>
      'Check that it\'s on the same Wi-Fi as this computer and that “Home sharing” is on. If you reset the phone or reinstalled the app, pair it again.';

  @override
  String get phoneFilesRevoked =>
      'The phone removed this computer from its devices: pair it again to see its files.';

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
      'This computer won\'t see its files any more. To get them back you\'ll have to pair it again.';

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
  String get phonePlayOpening => 'Opening the file from the phone…';

  @override
  String get phonePlayFileGone => 'The file is no longer on the phone.';

  @override
  String get phonePlayNotFound =>
      'I can\'t find the phone: check that it\'s on the same Wi-Fi as this computer and that “Home sharing” is on.';

  @override
  String get phonePlayFailed =>
      'I can\'t open the file from the phone: close this and try again.';

  @override
  String get phonePairingNotSaved =>
      'The phone accepted the pairing, but this computer couldn\'t save it. On the phone, remove the paired device that doesn\'t show up here, then show a new code.';

  @override
  String seriesEpisodeCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count episodes',
      one: '1 episode',
    );
    return '$_temp0';
  }

  @override
  String seriesSeasonCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count seasons',
      one: '1 season',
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

    return 'Season $numberString';
  }

  @override
  String get seasonSpecials => 'Specials';

  @override
  String get episodesWithoutSeason => 'Episodes';

  @override
  String get episodeExtra => 'Extra';

  @override
  String episodeTitle(int number) {
    final intl.NumberFormat numberNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String numberString = numberNumberFormat.format(number);

    return 'Episode $numberString';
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

    return 'Episodes $firstString–$lastString';
  }

  @override
  String episodeVariantsShow(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count other versions',
      one: '1 other version',
    );
    return '$_temp0';
  }

  @override
  String get episodeVariantsHide => 'Hide the other versions';

  @override
  String get episodeOtherVersionTaken => 'You already have another version';

  @override
  String seriesFileCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files',
      one: '1 file',
    );
    return '$_temp0';
  }

  @override
  String seriesEpisodeCountSoFar(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count episodes found so far',
      one: '1 episode found so far',
    );
    return '$_temp0';
  }

  @override
  String get seriesExpand => 'Show the episodes';

  @override
  String get seriesCollapse => 'Hide the episodes';

  @override
  String seasonDownloadCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Download $count episodes',
      one: 'Download the episode',
    );
    return '$_temp0';
  }

  @override
  String seasonDownloadConfirmTitle(int count, String size) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Downloading $count episodes, $size',
      one: 'Downloading 1 episode, $size',
    );
    return '$_temp0';
  }

  @override
  String get seasonDownloadConfirmBody =>
      'The episodes you already have or are downloading stay as they are.';

  @override
  String get seasonDownloadConfirm => 'Download';

  @override
  String get seasonDownloadKeep => 'No, leave it';

  @override
  String seasonQueued(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count episodes queued',
      one: '1 episode queued',
    );
    return '$_temp0';
  }

  @override
  String seasonPartlyQueued(int started, int total) {
    return '$started of $total episodes queued';
  }

  @override
  String seasonDoesNotFit(String size) {
    return 'These episodes won\'t fit: they need about $size free. Free some up and try again: you can also remove finished files from the list with the X.';
  }

  @override
  String get lanOpenCamera => 'Open the camera';

  @override
  String get lanCameraMissing =>
      'I can\'t open the camera from here: open it yourself and point it at the code.';

  @override
  String get phonePlayStoppedByPhone => 'The phone stopped playback.';

  @override
  String get phonePlayResume => 'Resume';

  @override
  String get settingsStopAlsoStopsSharing => 'Also stops home sharing.';

  @override
  String lanPlaybackPlaying(String device, String file) {
    return 'Playing on $device: “$file”';
  }

  @override
  String get lanPlaybackStop => 'Stop';
}
