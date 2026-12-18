import 'package:amule_api/models.dart';
import 'package:amule_engine/models.dart';

import 'dart:math' as math;

import '../../l10n/l10n.dart';
import '../../models/download_phrase.dart';
import '../../models/link_list.dart';

const int _kib = 1024;
const int _mib = _kib * 1024;
const int _gib = _mib * 1024;

/// A speed written in the app's language: `intl` knows the comma.
String speedLabel(AppLocalizations l10n, int bytesPerSecond) =>
    bytesPerSecond >= _mib
    ? l10n.speedMegabytes(bytesPerSecond / _mib)
    : l10n.speedKilobytes((bytesPerSecond / _kib).round());

/// A file size written in the app's language.
String sizeLabel(AppLocalizations l10n, int bytes) {
  if (bytes >= _gib) return l10n.sizeGigabytes(bytes / _gib);
  if (bytes >= _mib) return l10n.sizeMegabytes(bytes / _mib);
  if (bytes >= _kib) return l10n.sizeKilobytes((bytes / _kib).round());
  return l10n.sizeBytes(math.max(bytes, 0));
}

/// The free-space threshold: below a gigabyte it is written in MB, because
/// the daemon starts from 1 MiB and «1 GB» would be false.
String freeSpaceLabel(AppLocalizations l10n, int mebibytes) => mebibytes < 1024
    ? l10n.storageMegabytes(mebibytes)
    : l10n.storageGigabytes(mebibytes / 1024);

/// What to tell the user about an engine error.
String engineErrorMessage(AppLocalizations l10n, Object error) =>
    error is AmuleException
    ? switch (error) {
        InsufficientSpaceException(:final requiredBytes) => l10n.fileDoesNotFit(
          sizeLabel(l10n, requiredBytes),
        ),
        DaemonUnavailableException() => l10n.errorDaemonStarting,
        NetworkException() => l10n.errorEngineNotResponding,
        EngineRejectedException() => l10n.errorGeneric,
        UnauthorizedException() => l10n.errorGeneric,
        NotFoundException() => l10n.errorGeneric,
        ConflictException(:final code) =>
          conflictMessage(l10n, code) ?? l10n.errorGeneric,
        ExportNotConfirmedException(:final reason) => switch (reason) {
          ExportRefusal.copyMissing => l10n.removeCopyMissing,
          ExportRefusal.differentFile => l10n.removeDifferentFile,
          ExportRefusal.unverifiable => l10n.removeNotConfirmed,
          ExportRefusal.noCopy => l10n.removeCopyGone,
        },
        UnexpectedException() => l10n.errorGeneric,
      }
    : l10n.errorGeneric;

/// What to say about a `409` refusal from the engine, when whoever uses the
/// app can do something about it: look among the finished files, wait for
/// the check, retry. `null` for a code we cannot explain: the caller picks
/// the generic sentence.
String? conflictMessage(AppLocalizations l10n, String code) => switch (code) {
  'download_completed' => l10n.conflictDownloadCompleted,
  'download_hashing' => l10n.conflictDownloadHashing,
  'selection_changed' => l10n.conflictSelectionChanged,
  _ => null,
};

/// An error of an action asked for now: here nobody retries on their own,
/// and saying so would be false. An engine that refuses a search is usually
/// not connected yet.
String actionErrorMessage(AppLocalizations l10n, Object error) =>
    switch (error) {
      EngineRejectedException() => l10n.searchStillConnecting,
      NetworkException() => l10n.errorEngineTryAgain,
      _ => engineErrorMessage(l10n, error),
    };

/// A download's phrase in the app's language. [minFreeLabel] is the
/// threshold below which the engine stops, if known.
String downloadPhraseText(
  AppLocalizations l10n,
  DownloadPhrase phrase, {
  String? minFreeLabel,
}) => switch (phrase.kind) {
  DownloadPhraseKind.finished => l10n.downloadStatusCompleted,
  DownloadPhraseKind.exportPreparing => l10n.exportPreparing,
  DownloadPhraseKind.exportReady => l10n.exportReady,
  DownloadPhraseKind.exportNoSpace => l10n.exportNoSpace,
  DownloadPhraseKind.exportFailed => l10n.exportFailed,
  DownloadPhraseKind.saving => l10n.downloadStatusCompleting,
  DownloadPhraseKind.checking => l10n.downloadStatusHashing,
  DownloadPhraseKind.preparing => l10n.downloadStatusAllocating,
  DownloadPhraseKind.paused => l10n.downloadStatusPaused,
  DownloadPhraseKind.noSpace =>
    minFreeLabel == null
        ? l10n.downloadStatusInsufficientDisk
        : l10n.downloadStatusStoppedBelow(minFreeLabel),
  DownloadPhraseKind.broken => l10n.downloadStatusErroneous,
  DownloadPhraseKind.unreadable => l10n.downloadStatusUnknown,
  DownloadPhraseKind.remaining => _remainingText(
    l10n,
    phrase.remaining ?? Duration.zero,
  ),
};

String _remainingText(AppLocalizations l10n, Duration remaining) {
  final eta = roundedEta(remaining);
  return switch (eta.unit) {
    EtaUnit.underAMinute => l10n.downloadEtaUnderMinute,
    EtaUnit.minutes => l10n.downloadEtaMinutes(eta.count),
    EtaUnit.hours => l10n.downloadEtaHours(eta.count),
    EtaUnit.days => l10n.downloadEtaDays(eta.count),
    EtaUnit.veryLong => l10n.downloadEtaVeryLong,
  };
}

/// A file's type, from the engine's token (upstream docs, `file_type`). A new
/// token reads «File»: better generic than the token itself on screen.
String fileTypeLabel(AppLocalizations l10n, SearchResultFileType type) =>
    switch (type) {
      SearchResultFileType.video => l10n.fileTypeVideo,
      SearchResultFileType.audio => l10n.fileTypeAudio,
      SearchResultFileType.picture => l10n.fileTypePicture,
      SearchResultFileType.document => l10n.fileTypeText,
      SearchResultFileType.program => l10n.fileTypeProgram,
      SearchResultFileType.archive => l10n.fileTypeArchive,
      SearchResultFileType.discImage => l10n.fileTypeDiscImage,
      SearchResultFileType.other => l10n.fileTypeUnknown,
    };

/// A result's type, as its card says it: an eMule collection has its own,
/// even though the engine calls it just «File».
String resultTypeLabel(AppLocalizations l10n, SearchResultItem item) =>
    isLinkList(item.name)
    ? l10n.fileTypeLinkList
    : fileTypeLabel(l10n, item.fileType);

/// Title and explanation of an engine stopped on purpose; `null` if it is not.
(String, String)? engineHoldTexts(
  AppLocalizations l10n,
  EngineLifecycle lifecycle,
) => switch (lifecycle.phase) {
  EngineRunPhase.starting || EngineRunPhase.running => null,
  // On a metered Wi-Fi nobody resumes on their own: the phone already has
  // Wi-Fi.
  EngineRunPhase.waitingForWifi =>
    lifecycle.onMeteredWifi
        ? (l10n.meteredWifiTitle, l10n.meteredWifiBody)
        : (l10n.waitingWifiTitle, l10n.waitingWifiBody),
  EngineRunPhase.stopped => (l10n.engineStoppedTitle, l10n.engineStoppedBody),
  EngineRunPhase.failed => (
    l10n.engineFailedTitle,
    _engineFailedBody(l10n, lifecycle),
  ),
};

/// Why the engine does not start, with the advice that holds where it is
/// read: «Riavvia» only where the button exists. On the desktop it does not
/// (the daemon is not restarted, by decision), and a text that said to tap it
/// was a dead end; nor on iOS after a failure, which only a new launch
/// undoes (`EngineLifecycle.canRestart`). The port and the lock are desktop-only: their advice is
/// already in the text. Memory goes through the advice like the others: today
/// it is Android-only, but the text must not promise a button that is not
/// there.
String _engineFailedBody(AppLocalizations l10n, EngineLifecycle lifecycle) {
  final advice = lifecycle.canRestart
      ? l10n.engineFailedAdviceRestart
      : l10n.engineFailedAdviceReopen;
  return switch (lifecycle.failure) {
    EngineFailure.missingBinaries => l10n.engineFailedMissingBinaries,
    EngineFailure.storageUnavailable => l10n.engineFailedBody(
      l10n.engineFailedStorage,
      advice,
    ),
    EngineFailure.portInUse => l10n.engineFailedPortInUse,
    EngineFailure.staleLock => l10n.engineFailedStaleLock,
    EngineFailure.serviceRefused => l10n.engineFailedBody(
      l10n.engineFailedRefused,
      advice,
    ),
    EngineFailure.gaveUp ||
    null => l10n.engineFailedBody(l10n.engineFailedGaveUp, advice),
  };
}
