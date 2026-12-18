import 'dart:ui';

import 'package:amule_api/amule_api.dart';
import 'package:amule_engine/models.dart';
import 'package:mule/l10n/l10n.dart';
import 'package:mule/models/download_phrase.dart';
import 'package:mule/widgets/engine/engine_labels.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final italian = lookupAppLocalizations(const Locale('it'));
  final english = lookupAppLocalizations(const Locale('en'));

  test('speeds follow the language: comma in Italian, dot in English', () {
    expect(speedLabel(italian, 2516582), '2,4 MB/s');
    expect(speedLabel(english, 2516582), '2.4 MB/s');
    expect(speedLabel(italian, 450 * 1024), '450 KB/s');
  });

  test('sizes follow the language', () {
    expect(sizeLabel(italian, 2791728742), '2,60 GB');
    expect(sizeLabel(english, 2791728742), '2.60 GB');
    expect(sizeLabel(italian, 493), '493 B');
  });

  test('the threshold below a gigabyte is written in MB', () {
    expect(freeSpaceLabel(italian, 1), '1 MB');
    expect(freeSpaceLabel(italian, 5120), '5 GB');
  });

  test('the threshold in gigabytes keeps decimals, in the app language', () {
    // Rounded, 1536 MiB became «2 GB»: half a gigabyte more than the engine
    // really leaves free.
    expect(freeSpaceLabel(italian, 1536), '1,5 GB');
    expect(freeSpaceLabel(english, 1536), '1.5 GB');
  });

  test('every error has its own message, without jargon', () {
    expect(
      engineErrorMessage(italian, const NetworkException('x')),
      contains('non risponde'),
    );
    expect(
      engineErrorMessage(italian, const DaemonUnavailableException('x')),
      contains('si sta ancora avviando'),
    );
    expect(engineErrorMessage(italian, StateError('x')), italian.errorGeneric);
  });

  test('a 409 says what to do, when something can be done', () {
    String say(AppLocalizations l10n, String code) =>
        engineErrorMessage(l10n, ConflictException('x', code: code));

    expect(say(italian, 'download_completed'), contains('Finiti'));
    expect(say(italian, 'download_hashing'), contains('controllando'));
    expect(say(italian, 'selection_changed'), contains('Riprova'));
    expect(say(english, 'download_hashing'), contains('checking'));
    // Every known code has its own phrase, different from the generic one.
    for (final code in [
      'download_completed',
      'download_hashing',
      'selection_changed',
    ]) {
      expect(say(english, code), isNot(english.errorGeneric), reason: code);
    }
    // A code we cannot explain is not made up.
    expect(say(italian, 'conflict'), italian.errorGeneric);
    expect(conflictMessage(italian, 'conflict'), isNull);
  });

  group('the remaining time, in words', () {
    String say(AppLocalizations l10n, Duration remaining) => downloadPhraseText(
      l10n,
      DownloadPhrase(DownloadPhraseKind.remaining, remaining: remaining),
    );

    test('in Italian', () {
      final l10n = lookupAppLocalizations(const Locale('it'));

      expect(say(l10n, const Duration(seconds: 20)), 'Manca meno di un minuto');
      expect(say(l10n, const Duration(minutes: 12)), 'Mancano circa 15 minuti');
      expect(say(l10n, const Duration(hours: 1)), 'Manca circa 1 ora');
      expect(
        say(l10n, const Duration(hours: 2, minutes: 10)),
        'Mancano circa 2 ore',
      );
      expect(say(l10n, const Duration(days: 3)), 'Mancano circa 3 giorni');
      expect(say(l10n, const Duration(days: 60)), startsWith('Ci vorrà'));
    });

    test('in English', () {
      final l10n = lookupAppLocalizations(const Locale('en'));

      expect(
        say(l10n, const Duration(hours: 2, minutes: 10)),
        'About 2 hours left',
      );
    });
  });
  group('an engine that does not start: the advice fits where it is read', () {
    String failedBody(
      AppLocalizations l10n,
      EngineFailure failure, {
      required bool nativeControl,
    }) => engineHoldTexts(
      l10n,
      EngineLifecycle(
        phase: EngineRunPhase.failed,
        failure: failure,
        nativeControlAvailable: nativeControl,
      ),
    )!.$2;

    test('where the button exists the text says «Riavvia»', () {
      for (final failure in [
        EngineFailure.gaveUp,
        EngineFailure.serviceRefused,
        EngineFailure.storageUnavailable,
      ]) {
        expect(
          failedBody(italian, failure, nativeControl: true),
          endsWith('Tocca «Riavvia».'),
          reason: '$failure',
        );
      }
    });

    test('on the desktop, without a button, it says to reopen the app', () {
      // It used to say «tocca Riavvia» even where the button did nothing;
      // the storage one still said it, written inside its text.
      for (final failure in [
        EngineFailure.gaveUp,
        EngineFailure.serviceRefused,
        EngineFailure.storageUnavailable,
      ]) {
        for (final l10n in [italian, english]) {
          final body = failedBody(l10n, failure, nativeControl: false);
          expect(body, endsWith(l10n.engineFailedAdviceReopen));
          expect(body, isNot(contains(l10n.actionRestartEngine)));
        }
      }
    });

    test('a failure only a new launch undoes says to reopen the app', () {
      // iOS: the engine runs in the app's process, and «Riavvia» on a failed
      // one did nothing, though the native side takes commands.
      final body = engineHoldTexts(
        italian,
        const EngineLifecycle(
          phase: EngineRunPhase.failed,
          failure: EngineFailure.gaveUp,
          restartable: false,
        ),
      )!.$2;
      expect(body, endsWith(italian.engineFailedAdviceReopen));
      expect(body, isNot(contains(italian.actionRestartEngine)));
    });

    test('the texts also seen on the desktop do not name the phone', () {
      for (final failure in [
        EngineFailure.gaveUp,
        EngineFailure.serviceRefused,
        EngineFailure.portInUse,
        EngineFailure.staleLock,
        EngineFailure.missingBinaries,
      ]) {
        expect(
          failedBody(italian, failure, nativeControl: false),
          isNot(contains('telefono')),
          reason: '$failure',
        );
        expect(
          failedBody(english, failure, nativeControl: false),
          isNot(contains('phone')),
          reason: '$failure',
        );
      }
    });

    test('the port taken by another program has its own phrase', () {
      expect(
        failedBody(italian, EngineFailure.portInUse, nativeControl: false),
        italian.engineFailedPortInUse,
      );
      expect(italian.engineFailedPortInUse, contains('altro programma'));
    });

    test('an ownerless muleLock says to delete it, not only to reopen', () {
      // It used to be `serviceRefused`, «chiudi l'app e riaprila»: the lock
      // stays and blocks every start until someone deletes it by hand.

      for (final l10n in [italian, english]) {
        final body = failedBody(
          l10n,
          EngineFailure.staleLock,
          nativeControl: false,
        );
        expect(body, l10n.engineFailedStaleLock);
        expect(body, contains('muleLock'));
        expect(body, isNot(contains(l10n.actionRestartEngine)));
      }
      expect(italian.engineFailedStaleLock, contains('cancella'));
      expect(english.engineFailedStaleLock, contains('delete'));
    });
  });
}
