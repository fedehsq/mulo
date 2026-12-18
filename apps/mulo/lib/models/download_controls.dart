import 'package:amule_api/models.dart';
import 'package:amule_engine/models.dart';

import 'download_phrase.dart';

/// The file is arriving right now.
///
/// With the engine stopped the last read is old: «sta arrivando» would be false.
bool isReceivingNow(DownloadItem item, EngineLifecycle lifecycle) =>
    !lifecycle.isHeld &&
    item.status == DownloadStatus.downloading &&
    item.speedBytesPerSecond > 0;

/// The round button that pauses or resumes a download.
///
/// With the engine stopped it would talk to nobody. Stopped for space, there is
/// already «Riprendi» under the row to resume it: two controls for one action.
bool offersTogglePause(DownloadItem item, EngineLifecycle lifecycle) =>
    !lifecycle.isHeld &&
    item.status != DownloadStatus.insufficientDisk &&
    (item.canResume || item.canPause);

/// The round button that cancels a download or removes a completed one from
/// the list.
///
/// With the engine stopped it would talk to nobody. A shared completed one is
/// removed only if the public copy is there: removing it deletes the original.
/// `canClearFromList` is one the engine no longer has a file for. A corrupted
/// file already has «Annulla il download» under the row: two controls for one
/// action.
///
/// Where finished files stay in place ([inPlace], `FileExports.inPlace`: the
/// desktop) the copies have no phases, and the completed one can always be
/// removed: the copy is checked at the tap, and if it is not there that is said
/// before deleting.
bool offersRemove(
  DownloadItem item,
  EngineLifecycle lifecycle,
  FileExportPhase exportPhase, {
  bool inPlace = false,
}) =>
    !lifecycle.isHeld &&
    item.status != DownloadStatus.erroneous &&
    (item.isCompleted
        ? item.canClearFromList ||
              inPlace ||
              exportPhase == FileExportPhase.exported
        : item.canCancel);

/// The copy in the public folder waits for the engine: stopped, the exporter
/// does not run, and «sto preparando» would be false.
bool exportWaitsForEngine(DownloadPhraseKind kind, EngineLifecycle lifecycle) =>
    kind == DownloadPhraseKind.exportPreparing &&
    (lifecycle.phase == EngineRunPhase.stopped ||
        lifecycle.phase == EngineRunPhase.failed);
