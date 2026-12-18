import 'dart:io';

import 'package:amule_api/amule_api.dart';
import 'package:amule_api/testing.dart';
import 'package:amule_engine/src/services/desktop_daemon_service.dart';
import 'package:amule_engine/src/services/desktop_exports.dart';
import 'package:flutter_test/flutter_test.dart';

// The separator the exporter builds paths with: on Windows the expectations
// written with '/' did not match the real paths.
final sep = Platform.pathSeparator;

void main() {
  group('the copy name', () {
    test('never over a file of the person\'s: name (1), then name (2)', () {
      expect(desktopExportName('film.mp4', []), 'film.mp4');
      expect(desktopExportName('film.mp4', ['film.mp4']), 'film (1).mp4');
      expect(
        desktopExportName('film.mp4', ['Film.MP4', 'film (1).mp4']),
        'film (2).mp4',
        reason: 'case does not matter',
      );
      expect(desktopExportName('LEGGIMI', ['leggimi']), 'LEGGIMI (1)');
    });

    test('nobody would find a hidden copy', () {
      expect(desktopExportName('.film.mp4', []), 'film.mp4');
      expect(desktopExportName('...', []), 'file');
    });
  });

  group('the copies ledger', () {
    const entry = DesktopExportEntry(
      name: 'riga\ncon\ta capo:e due punti.mkv',
      sizeBytes: 7,
      modifiedMs: 1000,
      copyName: 'riga (1).mkv',
      folderPath: '/copie',
    );

    test('reads back as written, odd names included', () {
      final read = parseDesktopExportLedger(formatDesktopExportLedger([entry]));
      expect(read, hasLength(1));
      expect(read!.single.signature, entry.signature);
      expect(read.single.copyName, 'riga (1).mkv');
    });

    test('an unreadable ledger is not an empty ledger', () {
      // Empty would copy every file again as `name (1)`.
      expect(parseDesktopExportLedger('{broken'), isNull);
      expect(parseDesktopExportLedger('{}'), isNull);
      expect(parseDesktopExportLedger('[]'), isEmpty);
    });

    test('a file\'s copy is the last one with its name and size', () {
      final ledger = [
        entry,
        const DesktopExportEntry(
          name: 'a.mkv',
          sizeBytes: 7,
          modifiedMs: 1,
          copyName: 'a.mkv',
          folderPath: '/copie',
        ),
        const DesktopExportEntry(
          name: 'a.mkv',
          sizeBytes: 7,
          modifiedMs: 2,
          copyName: 'a (1).mkv',
          folderPath: '/copie',
        ),
      ];
      expect(desktopExportedCopy(ledger, 'a.mkv', 7)?.copyName, 'a (1).mkv');
      expect(desktopExportedCopy(ledger, 'a.mkv', 8), isNull);
      expect(desktopExportedCopy(ledger, 'b.mkv', 7), isNull);
    });

    // Whoever is about to delete the original asks for that file's copy: with
    // name and size alone, the copy of another file equal in both would have
    // had the only instance deleted without warning.
    test('with the modification time, only that file\'s copy', () {
      final ledger = [
        const DesktopExportEntry(
          name: 'a.mkv',
          sizeBytes: 7,
          modifiedMs: 1,
          copyName: 'a.mkv',
          folderPath: '/copie',
        ),
        const DesktopExportEntry(
          name: 'a.mkv',
          sizeBytes: 7,
          modifiedMs: 2,
          copyName: 'a (1).mkv',
          folderPath: '/copie',
        ),
      ];
      expect(
        desktopExportedCopy(ledger, 'a.mkv', 7, modifiedMs: 1)?.copyName,
        'a.mkv',
      );
      expect(desktopExportedCopy(ledger, 'a.mkv', 7, modifiedMs: 3), isNull);
    });

    test('remembers the copy\'s folder, and whether it is pending', () {
      const moved = DesktopExportEntry(
        name: 'a.mkv',
        sizeBytes: 7,
        modifiedMs: 1,
        copyName: 'a.mkv',
        folderPath: '/Volumes/Disco/Film',
        pending: true,
      );
      final read = parseDesktopExportLedger(
        formatDesktopExportLedger([moved, entry]),
      )!;
      expect(read.first.folderPath, '/Volumes/Disco/Film');
      expect(read.first.pending, isTrue);
      expect(read.last.folderPath, '/copie');
      expect(read.last.pending, isFalse);
    });

    test(
      'a pending entry: the copy is there under its name, or it is redone',
      () {
        const pending = DesktopExportEntry(
          name: 'a.mkv',
          sizeBytes: 7,
          modifiedMs: 1,
          copyName: 'a.mkv',
          folderPath: '/copie',
          pending: true,
        );
        final settled = settleDesktopExportEntry(
          pending,
          looked: true,
          copySizeBytes: 7,
        );
        expect(settled?.pending, isFalse);
        expect(settled?.copyName, 'a.mkv');
        expect(
          settleDesktopExportEntry(pending, looked: true, copySizeBytes: null),
          isNull,
          reason: 'no copy: the file is copied again',
        );
        expect(
          settleDesktopExportEntry(pending, looked: true, copySizeBytes: 0),
          isNull,
          reason: 'only the reserved name, empty',
        );
        expect(
          settleDesktopExportEntry(pending, looked: false, copySizeBytes: null),
          same(pending),
          reason: 'a folder that does not answer: dropping it would duplicate',
        );
        expect(
          settleDesktopExportEntry(entry, looked: true, copySizeBytes: null),
          same(entry),
          reason: 'a settled entry is left alone',
        );
      },
    );

    test('the empty reserved name goes with its entry', () {
      const pending = DesktopExportEntry(
        name: 'a.mkv',
        sizeBytes: 7,
        modifiedMs: 1,
        copyName: 'a.mkv',
        folderPath: '/copie',
        pending: true,
      );
      expect(isDesktopReservedPlaceholder(pending, copySizeBytes: 0), isTrue);
      expect(
        isDesktopReservedPlaceholder(pending, copySizeBytes: 7),
        isFalse,
        reason: 'the finished copy',
      );
      expect(
        isDesktopReservedPlaceholder(pending, copySizeBytes: null),
        isFalse,
        reason: 'no file to delete',
      );
      expect(
        isDesktopReservedPlaceholder(entry, copySizeBytes: 0),
        isFalse,
        reason: 'a settled entry: the file is the copy, the person\'s',
      );
      const empty = DesktopExportEntry(
        name: 'vuoto.txt',
        sizeBytes: 0,
        modifiedMs: 1,
        copyName: 'vuoto.txt',
        folderPath: '/copie',
        pending: true,
      );
      expect(
        isDesktopReservedPlaceholder(empty, copySizeBytes: 0),
        isFalse,
        reason: 'an empty file copied is its copy',
      );
    });
  });

  test('our leftovers are recognised, and only those', () {
    expect(isDesktopCopyLeftover('.amule-copy-0a1b'), isTrue);
    expect(isDesktopCopyLeftover('.amule-write-check'), isTrue);
    expect(isDesktopCopyLeftover('.amule-copy-'), isFalse);
    expect(isDesktopCopyLeftover('.amule-copy-note.txt'), isFalse);
    expect(isDesktopCopyLeftover('amule-copy-0a1b'), isFalse);
    expect(isDesktopCopyLeftover('film.mkv'), isFalse);
  });

  group('the copy before deleting the original', () {
    test('confirms only a copy that is there and is not the original', () {
      expect(
        desktopCopyStatus(
          copyPath: '/copie/a.mkv',
          originalPath: '/in/a.mkv',
          copyPresent: true,
        ),
        ExportCheckStatus.confirmed,
      );
      expect(
        desktopCopyStatus(
          copyPath: '/copie/a.mkv',
          originalPath: '/in/a.mkv',
          copyPresent: false,
        ),
        ExportCheckStatus.noCopy,
        reason: 'the copy deleted by the person',
      );
      expect(
        desktopCopyStatus(
          copyPath: null,
          originalPath: '/in/a.mkv',
          copyPresent: false,
        ),
        ExportCheckStatus.noCopy,
        reason: 'never copied',
      );
      expect(
        desktopCopyStatus(
          copyPath: '/copie/a.mkv',
          originalPath: '/copie/a.mkv',
          copyPresent: true,
        ),
        ExportCheckStatus.noCopy,
        reason:
            'an earlier amuled already writes into the copies: it is the only file',
      );
    });
  });

  group('the folder the person chose', () {
    test('absolute, and never inside the engine\'s data folder', () {
      bool allowed(String path, {String separator = '/'}) =>
          desktopExportDirAllowed(
            path: path,
            dataDirPath: separator == '/' ? '/data/amule' : r'C:\data\amule',
            separator: separator,
          );

      expect(allowed('/Users/x/Film'), isTrue);
      expect(allowed('/data/amule2'), isTrue, reason: 'only the prefix');
      expect(allowed('/data'), isTrue, reason: 'above the data, not inside');
      expect(allowed('Film'), isFalse);
      expect(allowed('/data/amule'), isFalse);
      expect(allowed('/data/amule/'), isFalse);
      expect(allowed('/data/amule/Incoming'), isFalse);
      expect(allowed('/DATA/Amule/incoming'), isFalse);
      expect(allowed(r'D:\Film', separator: r'\'), isTrue);
      expect(allowed(r'\\nas\Film', separator: r'\'), isTrue);
      expect(allowed(r'Film', separator: r'\'), isFalse);
      expect(allowed(r'c:\DATA\amule\Incoming', separator: r'\'), isFalse);
      // macOS: the same folder, through the data volume's firmlink.
      expect(allowed('/System/Volumes/Data/data/amule/Incoming'), isFalse);
      expect(allowed('/System/Volumes/Data/data/amule'), isFalse);
      expect(
        desktopExportDirAllowed(
          path: '/data/amule/Incoming',
          dataDirPath: '/System/Volumes/Data/data/amule',
          separator: '/',
        ),
        isFalse,
      );
      expect(allowed('/System/Volumes/Data/Users/x/Film'), isTrue);
      expect(allowed('/System/Volumes/Database/data/amule'), isTrue);
    });

    group('on disk', () {
      late Directory root;
      late Directory data;

      setUp(() {
        root = Directory.systemTemp.createTempSync('scelta');
        addTearDown(() => root.deleteSync(recursive: true));
        data = Directory('${root.path}/data')..createSync();
      });

      Future<bool> usable(String path, {bool probe = true}) =>
          desktopChosenExportDirUsable(
            path,
            dataDirPath: data.path,
            probe: probe,
          );

      test(
        'a folder that exists and takes writes is used, leaving no trace',
        () async {
          final chosen = Directory('${root.path}/Film')..createSync();

          expect(await usable(chosen.path), isTrue);
          expect(chosen.listSync(), isEmpty);
        },
      );

      test('a vanished folder is not recreated', () async {
        // An unplugged external disk: recreating it would put it on the Mac.
        final gone = '${root.path}/Disco/Film';

        expect(await usable(gone), isFalse);
        expect(Directory(gone).existsSync(), isFalse);
      });

      test('a link into the engine\'s data does not pass', () async {
        final incoming = Directory('${data.path}/Incoming')..createSync();
        final link = Link('${root.path}/Film')..createSync(incoming.path);

        expect(await usable(link.path), isFalse);
      });

      test('a folder that takes no writes is not used, when probed', () async {
        final locked = Directory('${root.path}/Bloccata')..createSync();
        Process.runSync('chmod', ['555', locked.path]);
        addTearDown(() => Process.runSync('chmod', ['755', locked.path]));

        expect(await usable(locked.path), isFalse);
        // At start it is not probed: the copier does it, before copying.
        expect(await usable(locked.path, probe: false), isTrue);
      }, skip: Platform.isWindows ? 'no chmod' : false);

      test('a folder that does not answer counts as unreachable', () async {
        // A write to a FIFO with no reader hangs, as on a dead network
        // share.
        final hung = Directory('${root.path}/Rete')..createSync();
        final fifo = '${hung.path}/$desktopWriteCheckName';
        Process.runSync('mkfifo', [fifo]);
        // Unblocks the hanging write, or the test process would wait for
        // it.
        addTearDown(() => File(fifo).readAsBytes());

        expect(
          await desktopChosenExportDirUsable(
            hung.path,
            dataDirPath: data.path,
            probe: true,
            timeout: const Duration(milliseconds: 200),
          ),
          isFalse,
        );
      }, skip: Platform.isWindows ? 'no mkfifo' : false);

      test('the choice is remembered and forgotten', () {
        expect(readDesktopChosenExportDir(data.path), isNull);

        writeDesktopChosenExportDir(data.path, '/Volumes/Disco/Film à');
        expect(readDesktopChosenExportDir(data.path), '/Volumes/Disco/Film à');

        writeDesktopChosenExportDir(data.path, null);
        expect(readDesktopChosenExportDir(data.path), isNull);
      });

      test('the choice first; if unusable, the default folder', () async {
        final chosen = Directory('${root.path}/Film')..createSync();
        final defaultPath = '${root.path}/Download/App';
        Future<String?> resolve(
          String? chosenPath, {
          Set<String> unwritable = const {},
        }) => resolveDesktopExportDir(
          chosenDirPath: chosenPath,
          defaultDirPath: defaultPath,
          dataDirPath: data.path,
          probe: false,
          unwritable: unwritable,
        );

        expect(await resolve(chosen.path), chosen.path);
        expect(Directory(defaultPath).existsSync(), isFalse);
        expect(await resolve('${root.path}/Sparita'), defaultPath);
        expect(Directory(defaultPath).existsSync(), isTrue);
        expect(await resolve(null), defaultPath);
        expect(
          await resolveDesktopExportDir(
            chosenDirPath: null,
            defaultDirPath: null,
            dataDirPath: data.path,
            probe: false,
          ),
          isNull,
        );
        // Where the copier failed to write is not offered again.
        expect(
          await resolve(chosen.path, unwritable: {chosen.path}),
          defaultPath,
        );
        expect(
          await resolve(chosen.path, unwritable: {chosen.path, defaultPath}),
          isNull,
        );
      });
    });
  });

  group('copying the finished files', () {
    late Directory root;
    late Directory data;
    late Directory incoming;
    late Directory copies;

    setUp(() {
      root = Directory.systemTemp.createTempSync('copie');
      addTearDown(() => root.deleteSync(recursive: true));
      data = Directory('${root.path}/data')..createSync();
      incoming = Directory('${data.path}/Incoming')..createSync();
      copies = Directory('${root.path}/Download/App')
        ..createSync(recursive: true);
    });

    // The files marked as downloaded, in order.
    late List<String> marked;
    late List<String> unwritable;

    setUp(() {
      marked = [];
      unwritable = [];
    });

    // With the host's real copy: on macOS `cp -c`, the command the app uses.
    DesktopExporter exporter({
      DesktopCopyFile copyFile = copyDesktopFile,
      bool markSucceeds = true,
    }) => DesktopExporter(
      dataDirPath: data.path,
      incomingDirPath: incoming.path,
      exportDirPath: copies.path,
      copyFile: copyFile,
      markDownloaded: (path) async {
        marked.add(path);
        return markSucceeds;
      },
      onExportDirUnwritable: (path) async => unwritable.add(path),
      // The host's: the folders are real, and on Windows listing a folder
      // gives paths with '\'.
      separator: Platform.pathSeparator,
    );

    DownloadItem finished(String name, {String hash = 'aa11'}) => aDownload(
      hash: hash,
      name: name,
      sizeBytes: File('${incoming.path}/$name').lengthSync(),
      status: DownloadStatus.completed,
    );

    List<String> names(Directory dir) => [
      for (final entity in dir.listSync())
        entity.path.substring(dir.path.length + 1),
    ]..sort();

    test('a finished file is copied once only, even after a restart', () async {
      File('${incoming.path}/film.mkv').writeAsStringSync('the film data');
      final item = finished('film.mkv');

      await exporter().exportFinished([item]);
      expect(names(copies), ['film.mkv']);
      expect(
        File('${copies.path}/film.mkv').readAsStringSync(),
        'the film data',
      );

      // The person deletes it; at the next start it does not come back.
      File('${copies.path}/film.mkv').deleteSync();
      await exporter().exportFinished([item]);
      expect(names(copies), isEmpty);
      expect(File('${incoming.path}/film.mkv').existsSync(), isTrue);
    });

    test('a file of the person\'s with the same name is left alone', () async {
      File('${incoming.path}/film.mkv').writeAsStringSync('the film data');
      File('${copies.path}/Film.mkv').writeAsStringSync('della persona');

      final copier = exporter();
      await copier.exportFinished([finished('film.mkv')]);

      expect(names(copies), ['Film.mkv', 'film (1).mkv']);
      expect(
        File('${copies.path}/Film.mkv').readAsStringSync(),
        'della persona',
      );
      expect(
        copier.copyPathOf('film.mkv', 13),
        '${copies.path}${sep}film (1).mkv',
      );
    });

    test(
      'only finished ones, and only with a name that stays in the folder',
      () async {
        File('${incoming.path}/film.mkv').writeAsStringSync('data');
        File('${data.path}/outside.mkv').writeAsStringSync('data');

        await exporter().exportFinished([
          aDownload(name: 'film.mkv', sizeBytes: 4),
          aDownload(
            name: '../outside.mkv',
            sizeBytes: 4,
            status: DownloadStatus.completed,
          ),
          // The engine reports another size: it is not that file.
          aDownload(
            name: 'film.mkv',
            sizeBytes: 5,
            status: DownloadStatus.completed,
          ),
        ]);

        expect(names(copies), isEmpty);
      },
    );

    test(
      'a failed copy leaves nothing and is retried at the restart',
      () async {
        File('${incoming.path}/film.mkv').writeAsStringSync('the film data');
        final item = finished('film.mkv');
        var attempts = 0;

        final failing = exporter(
          copyFile: (source, target, {abandon}) async {
            attempts++;
            // Halfway: a truncated file under the hidden name.
            File(target).writeAsStringSync('data');
            return false;
          },
        );
        await failing.exportFinished([item]);
        await failing.exportFinished([item]);
        expect(attempts, 1, reason: 'not repeated in the same session');
        expect(names(copies), isEmpty);

        await exporter().exportFinished([item]);
        expect(names(copies), ['film.mkv']);
      },
    );

    test('a broken ledger copies nothing again', () async {
      File('${incoming.path}/film.mkv').writeAsStringSync('the film data');
      File(
        '${data.path}/$desktopExportLedgerName',
      ).writeAsStringSync('{broken');

      await exporter().exportFinished([finished('film.mkv')]);

      expect(names(copies), isEmpty);
    });

    test(
      'with the folder changed, new copies go there and old ones stay',
      () async {
        File('${incoming.path}/primo.mkv').writeAsStringSync('primo');
        File('${incoming.path}/secondo.mkv').writeAsStringSync('secondo');
        final other = Directory('${root.path}/Altrove')..createSync();
        final copier = exporter();

        await copier.exportFinished([finished('primo.mkv', hash: 'aa')]);
        copier.exportDirPath = other.path;
        await copier.exportFinished([
          finished('primo.mkv', hash: 'aa'),
          finished('secondo.mkv', hash: 'bb'),
        ]);

        expect(names(copies), ['primo.mkv']);
        expect(names(other), ['secondo.mkv']);
        // Even after a restart, opening a file finds each where it is.
        final restarted = exporter()..exportDirPath = other.path;
        expect(
          restarted.copyPathOf('primo.mkv', 5),
          '${copies.path}${sep}primo.mkv',
        );
        expect(
          restarted.copyPathOf('secondo.mkv', 7),
          '${other.path}${sep}secondo.mkv',
        );
      },
    );

    test('no folder, no copy; once it arrives, the copy', () async {
      File('${incoming.path}/film.mkv').writeAsStringSync('the film data');
      final item = finished('film.mkv');
      final copier = exporter()..exportDirPath = null;

      await copier.exportFinished([item]);
      copier.exportDirPath = copies.path;
      await copier.exportFinished([item]);

      expect(names(copies), ['film.mkv']);
    });

    test('two passes at once do not copy twice', () async {
      File('${incoming.path}/film.mkv').writeAsStringSync('the film data');
      final item = finished('film.mkv');
      final copier = exporter();

      await Future.wait([
        copier.exportFinished([item]),
        copier.exportFinished([item]),
      ]);

      expect(names(copies), ['film.mkv']);
    });

    test('a file not yet in Incoming is looked at again later', () async {
      // An adopted amuled writing elsewhere, until its folder is known:
      // marked as looked at, the file was skipped for the session.
      final item = aDownload(
        hash: 'aa11',
        name: 'film.mkv',
        sizeBytes: 13,
        status: DownloadStatus.completed,
      );
      final copier = exporter();

      await copier.exportFinished([item]);
      expect(names(copies), isEmpty);

      final elsewhere = Directory('${root.path}/Altra')..createSync();
      File('${elsewhere.path}/film.mkv').writeAsStringSync('the film data');
      copier.incomingDirPath = elsewhere.path;
      await copier.exportFinished([item]);

      expect(names(copies), ['film.mkv']);
    });

    test('the copy is marked as downloaded before it gets its name', () async {
      File('${incoming.path}/film.zip').writeAsStringSync('archivio');

      await exporter().exportFinished([finished('film.zip')]);

      expect(marked, ['${copies.path}$sep.amule-copy-aa11']);
      expect(names(copies), ['film.zip']);
    });

    test('unmarked, the copy is made anyway', () async {
      File('${incoming.path}/film.zip').writeAsStringSync('archivio');

      await exporter(
        markSucceeds: false,
      ).exportFinished([finished('film.zip')]);

      expect(names(copies), ['film.zip']);
    });

    test(
      'a name taken after it was read as free: the next name, never over it',
      () async {
        // The person creates the file between the folder listing and the copy.
        File('${copies.path}/film.mkv').writeAsStringSync('della persona');

        final reserved = await createDesktopExportFile(
          folderPath: copies.path,
          name: 'film.mkv',
          taken: const [],
          separator: '/',
        );

        expect(reserved.path, '${copies.path}/film (1).mkv');
        expect(
          File('${copies.path}/film.mkv').readAsStringSync(),
          'della persona',
        );
      },
    );

    test('a ledger that fails to save: no copy, and at the next start '
        'the right name, not a duplicate', () async {
      File('${incoming.path}/film.mkv').writeAsStringSync('the film data');
      final item = finished('film.mkv');
      Process.runSync('chmod', ['555', data.path]);
      addTearDown(() => Process.runSync('chmod', ['755', data.path]));

      await exporter().exportFinished([item]);
      expect(
        names(copies),
        isEmpty,
        reason: 'no reserved name and no hidden files',
      );

      Process.runSync('chmod', ['755', data.path]);
      await exporter().exportFinished([item]);
      expect(names(copies), ['film.mkv']);
    }, skip: Platform.isWindows ? 'no chmod' : false);

    test(
      'an entry left pending: with the copy in place it is not redone',
      () async {
        File('${incoming.path}/film.mkv').writeAsStringSync('the film data');
        final item = finished('film.mkv');
        final modifiedMs = File(
          '${incoming.path}/film.mkv',
        ).lastModifiedSync().millisecondsSinceEpoch;
        File('${copies.path}/film.mkv').writeAsStringSync('the film data');
        File('${data.path}/$desktopExportLedgerName').writeAsStringSync(
          formatDesktopExportLedger([
            DesktopExportEntry(
              name: 'film.mkv',
              sizeBytes: 13,
              modifiedMs: modifiedMs,
              copyName: 'film.mkv',
              folderPath: copies.path,
              pending: true,
            ),
          ]),
        );

        await exporter().exportFinished([item]);

        expect(names(copies), ['film.mkv']);
        final ledger = parseDesktopExportLedger(
          File('${data.path}/$desktopExportLedgerName').readAsStringSync(),
        )!;
        expect(ledger.single.pending, isFalse);
      },
    );

    test('an entry left pending without a copy: the file is copied', () async {
      File('${incoming.path}/film.mkv').writeAsStringSync('the film data');
      final item = finished('film.mkv');
      final modifiedMs = File(
        '${incoming.path}/film.mkv',
      ).lastModifiedSync().millisecondsSinceEpoch;
      File('${data.path}/$desktopExportLedgerName').writeAsStringSync(
        formatDesktopExportLedger([
          DesktopExportEntry(
            name: 'film.mkv',
            sizeBytes: 13,
            modifiedMs: modifiedMs,
            copyName: 'film.mkv',
            folderPath: copies.path,
            pending: true,
          ),
        ]),
      );

      await exporter().exportFinished([item]);

      expect(names(copies), ['film.mkv']);
    });

    // An exit between reserving the name and the copy left an empty file
    // with the film's name for good, and the real copy as `film (1)`.
    test(
      'a pending entry with only the reserved name: the empty file goes, and '
      'the copy takes its name',
      () async {
        File('${incoming.path}/film.mkv').writeAsStringSync('the film data');
        final item = finished('film.mkv');
        final modifiedMs = File(
          '${incoming.path}/film.mkv',
        ).lastModifiedSync().millisecondsSinceEpoch;
        File('${copies.path}/film.mkv').createSync();
        File('${data.path}/$desktopExportLedgerName').writeAsStringSync(
          formatDesktopExportLedger([
            DesktopExportEntry(
              name: 'film.mkv',
              sizeBytes: 13,
              modifiedMs: modifiedMs,
              copyName: 'film.mkv',
              folderPath: copies.path,
              pending: true,
            ),
          ]),
        );

        await exporter().exportFinished([item]);

        expect(names(copies), ['film.mkv']);
        expect(
          File('${copies.path}/film.mkv').readAsStringSync(),
          'the film data',
        );
      },
    );

    test(
      'the ledger is saved before reserving the name, at every name tried',
      () async {
        File('${copies.path}/film.mkv').writeAsStringSync('della persona');
        final reserved = <String>[];

        final file = await createDesktopExportFile(
          folderPath: copies.path,
          name: 'film.mkv',
          taken: const [],
          separator: '/',
          reserve: (name) async {
            // When the entry is written the file has not been created yet.
            expect(
              File('${copies.path}/$name').existsSync(),
              name == 'film.mkv',
            );
            reserved.add(name);
          },
        );

        expect(reserved, ['film.mkv', 'film (1).mkv']);
        expect(file.path, '${copies.path}/film (1).mkv');

        // A ledger that fails to save: no name created.
        await expectLater(
          createDesktopExportFile(
            folderPath: copies.path,
            name: 'other.mkv',
            taken: const [],
            separator: '/',
            reserve: (_) async =>
                throw const FileSystemException('ledger not saved'),
          ),
          throwsA(isA<FileSystemException>()),
        );
        expect(names(copies), ['film (1).mkv', 'film.mkv']);
      },
    );

    // An external disk unplugged mid-session: the folder was already probed,
    // the copy failed silently and the settings row still showed the chosen
    // folder, until the restart.
    test(
      'a folder lost mid-session is reported, and the file is copied into the '
      'next folder',
      () async {
        File('${incoming.path}/primo.mkv').writeAsStringSync('primo');
        File('${incoming.path}/secondo.mkv').writeAsStringSync('secondo');
        final copier = exporter();

        await copier.exportFinished([finished('primo.mkv', hash: 'aa')]);
        expect(names(copies), ['primo.mkv']);
        expect(unwritable, isEmpty);

        copies.deleteSync(recursive: true);
        final second = finished('secondo.mkv', hash: 'bb');
        await copier.exportFinished([second]);
        expect(unwritable, [copies.path]);

        final other = Directory('${root.path}/Altrove')..createSync();
        copier.exportDirPath = other.path;
        await copier.exportFinished([second]);
        expect(names(other), ['secondo.mkv']);
      },
    );

    test('a broken ledger is reported', () {
      File(
        '${data.path}/$desktopExportLedgerName',
      ).writeAsStringSync('{broken');

      expect(exporter().ledgerUnreadable, isTrue);
    });

    test('a missing ledger is not broken', () {
      expect(exporter().ledgerUnreadable, isFalse);
    });

    test(
      'the leftovers of an interrupted copy are deleted, the person\'s files are not',
      () async {
        File('${copies.path}/.amule-copy-bb22').writeAsStringSync('a meta');
        File('${copies.path}/.amule-copy-appunti').writeAsStringSync('suo');
        File('${incoming.path}/film.mkv').writeAsStringSync('the film data');

        await exporter().exportFinished([finished('film.mkv')]);

        expect(names(copies), ['.amule-copy-appunti', 'film.mkv']);
      },
    );

    test(
      'a folder that takes no writes gets no copy, and it is reported',
      () async {
        File('${incoming.path}/film.mkv').writeAsStringSync('the film data');
        final item = finished('film.mkv');
        Process.runSync('chmod', ['555', copies.path]);
        addTearDown(() => Process.runSync('chmod', ['755', copies.path]));
        final copier = exporter();

        await copier.exportFinished([item]);
        expect(unwritable, [copies.path]);

        // The file is not marked as looked at: another folder receives it.
        final other = Directory('${root.path}/Altrove')..createSync();
        copier.exportDirPath = other.path;
        await copier.exportFinished([item]);
        expect(names(other), ['film.mkv']);
      },
      skip: Platform.isWindows ? 'no chmod' : false,
    );

    test('the app quitting stops the copy, and starts no others', () async {
      File('${incoming.path}/primo.mkv').writeAsStringSync('primo');
      File('${incoming.path}/secondo.mkv').writeAsStringSync('secondo');
      var attempts = 0;
      late DesktopExporter copier;
      copier = exporter(
        copyFile: (source, target, {abandon}) async {
          attempts++;
          File(target).writeAsStringSync('a me');
          copier.stop();
          await abandon;
          return false;
        },
      );

      await copier.exportFinished([
        finished('primo.mkv', hash: 'aa'),
        finished('secondo.mkv', hash: 'bb'),
      ]);

      expect(attempts, 1);
      expect(names(copies), isEmpty);
    });
  });
}
