import 'package:amule_api/amule_api.dart';
import 'package:amule_api/testing.dart';
import 'package:amule_engine/models.dart';
import 'package:mule/models/download_controls.dart';
import 'package:mule/models/download_phrase.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const running = EngineLifecycle(phase: EngineRunPhase.running);
  const stopped = EngineLifecycle(phase: EngineRunPhase.stopped);
  const waitingWifi = EngineLifecycle(phase: EngineRunPhase.waitingForWifi);
  const failed = EngineLifecycle(phase: EngineRunPhase.failed);

  group('arriving right now', () {
    test('only while downloading, with a speed, and with the engine on', () {
      final receiving = aDownload(speedBytesPerSecond: 2048);

      expect(isReceivingNow(receiving, running), isTrue);
      expect(isReceivingNow(aDownload(), running), isFalse);
      expect(
        isReceivingNow(
          aDownload(status: DownloadStatus.waiting, speedBytesPerSecond: 2048),
          running,
        ),
        isFalse,
      );
    });

    test('with the engine stopped the last speed is stale', () {
      final receiving = aDownload(speedBytesPerSecond: 2048);

      expect(isReceivingNow(receiving, stopped), isFalse);
      expect(isReceivingNow(receiving, waitingWifi), isFalse);
    });
  });

  group('the round pause and resume button', () {
    test('is there on a download that can be paused or resumed', () {
      expect(offersTogglePause(aDownload(), running), isTrue);
    });

    test('not on a full disk, which already has «Riprendi» under the line', () {
      expect(
        offersTogglePause(
          aDownload(status: DownloadStatus.insufficientDisk),
          running,
        ),
        isFalse,
      );
    });

    test('with the engine stopped it is not there', () {
      expect(offersTogglePause(aDownload(), stopped), isFalse);
    });
  });

  group('the remove button', () {
    final finished = aDownload(status: DownloadStatus.completed);

    test('a download in progress is cancelled', () {
      expect(
        offersRemove(aDownload(), running, FileExportPhase.notTracked),
        isTrue,
      );
    });

    test('a finished shared file only once the public copy is made', () {
      expect(offersRemove(finished, running, FileExportPhase.pending), isFalse);
      expect(offersRemove(finished, running, FileExportPhase.exported), isTrue);
    });

    test('a finished file the engine no longer has can always be removed', () {
      expect(
        offersRemove(
          aDownload(status: DownloadStatus.completed, canClearFromList: true),
          running,
          FileExportPhase.pending,
        ),
        isTrue,
      );
    });

    test('not on a broken file, which already has «Annulla il download»', () {
      expect(
        offersRemove(
          aDownload(status: DownloadStatus.erroneous),
          running,
          FileExportPhase.notTracked,
        ),
        isFalse,
      );
    });

    test('with the engine stopped it is not there', () {
      expect(
        offersRemove(aDownload(), stopped, FileExportPhase.notTracked),
        isFalse,
      );
      expect(
        offersRemove(finished, waitingWifi, FileExportPhase.exported),
        isFalse,
      );
    });
  });

  test('the copy waits for the engine only if it is stopped or failed', () {
    const preparing = DownloadPhraseKind.exportPreparing;

    expect(exportWaitsForEngine(preparing, stopped), isTrue);
    expect(exportWaitsForEngine(preparing, failed), isTrue);
    // While waiting for Wi-Fi the native exporter runs all the same.

    expect(exportWaitsForEngine(preparing, waitingWifi), isFalse);
    expect(exportWaitsForEngine(preparing, running), isFalse);
    expect(
      exportWaitsForEngine(DownloadPhraseKind.exportReady, stopped),
      isFalse,
    );
  });
}
