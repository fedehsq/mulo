import 'package:amule_api/src/models/search_result.dart';
import 'package:amule_api/src/services/suspicious_search_results.dart';
import 'package:amule_api/testing.dart';
import 'package:test/test.dart';

void main() {
  group('result filter', () {
    SearchResultItem result(String name) =>
        aSearchResult(name: name, fileType: 'program');

    bool suspicious(
      String name, {
      String query = 'whatsapp',
      SearchFileType fileType = SearchFileType.any,
    }) => isSuspiciousSearchResult(
      result(name),
      query: query,
      fileType: fileType,
    );

    test('Android packages stay out', () {
      for (final name in ['app.apk', 'app.APK', 'a.xapk', 'a.apks', 'a.apkm']) {
        expect(suspicious(name), isTrue, reason: name);
      }
    });

    test(
      'even when the search names them or the program file type is chosen',
      () {
        // On a phone they install: the risk the filter exists for.
        expect(suspicious('app.apk', query: 'whatsapp .apk'), isTrue);
        expect(suspicious('app.apk', query: 'whatsapp apk'), isTrue);
        expect(suspicious('app.apk', fileType: SearchFileType.program), isTrue);
        expect(suspicious('film.avi.apk'), isTrue);
      },
    );

    test('an .exe stays out, unless programs were asked for', () {
      expect(suspicious('setup.exe'), isTrue);
      expect(
        suspicious('setup.exe', fileType: SearchFileType.program),
        isFalse,
      );
      // A double extension deceives anyway, even among programs.
      expect(
        suspicious('film.avi.exe', fileType: SearchFileType.program),
        isTrue,
      );
    });

    // Windows strips trailing dots and spaces from a name: `setup.exe.` opens
    // as an `.exe`, and read as it was it had no extension.
    test('trailing dots and spaces do not hide the extension', () {
      expect(suspicious('setup.exe.'), isTrue);
      expect(suspicious('app.apk. '), isTrue);
      expect(suspicious('setup.exe. . '), isTrue);
      expect(
        suspicious('film.avi.exe.', fileType: SearchFileType.program),
        isTrue,
      );
    });

    test('JScript scripts stay out', () {
      expect(suspicious('setup.js'), isTrue);
      expect(suspicious('setup.jse'), isTrue);
      expect(suspicious('film.mkv.js'), isTrue);
    });

    test('an ordinary file passes', () {
      expect(suspicious('manual-apk.pdf'), isFalse);
      expect(suspicious('film.mkv'), isFalse);
    });

    test('the search exempts only the extension it names', () {
      expect(suspicious('setup.exe', query: 'setup.exe'), isFalse);
      expect(suspicious('setup.exe', query: 'driver setup exe'), isFalse);
      expect(suspicious('tweak.reg', query: 'tweak .reg'), isFalse);
      // Naming `.exe` does not open the door to other executables.
      expect(suspicious('setup.scr', query: 'setup.exe'), isTrue);
    });

    test('a domain in the search does not turn the filter off', () {
      // «ubuntu.com» contained `.com`, which is among the dangerous ones:
      // `.exe` and `.scr` got through for anyone searching for a site.
      expect(suspicious('ubuntu.exe', query: 'ubuntu.com'), isTrue);
      expect(suspicious('ubuntu.scr', query: 'ubuntu.com'), isTrue);
      // Not even a `.com` passes: there `.com` is a domain, not a request.
      expect(suspicious('ubuntu.com', query: 'ubuntu.com'), isTrue);
      // A substring is not an extension: `.regular` does not name `.reg`.
      expect(suspicious('x.reg', query: 'x.regular'), isTrue);
      expect(suspicious('x.cmd', query: 'x.cmdline'), isTrue);
    });

    test('fake codec packs stay out', () {
      for (final name in [
        'XviD Codec Pack.zip',
        'codec_pack.rar',
        'codec-pack 2024.zip',
        'divx player.zip',
        'film PASSWORD INSIDE.rar',
      ]) {
        expect(suspicious(name), isTrue, reason: name);
      }
      // A word containing the pattern is not a match: a boundary is needed.
      expect(suspicious('mycodecpack.zip'), isFalse);
    });

    group('tiny files', () {
      bool tiny(
        String name, {
        required int size,
        String fileType = 'program',
      }) => isSuspiciousSearchResult(
        aSearchResult(name: name, sizeBytes: size, fileType: fileType),
        query: 'film',
      );

      test('a media file or an archive under 2 KB is bait', () {
        expect(tiny('film.mkv', size: 2047), isTrue);
        expect(tiny('film.zip', size: 100), isTrue);
        expect(tiny('film', size: 100, fileType: 'video'), isTrue);
        expect(tiny('film', size: 100, fileType: 'disc_image'), isTrue);
      });

      test('from 2 KB up, or for a text file, it passes', () {
        expect(tiny('film.mkv', size: 2048), isFalse);
        expect(tiny('note.txt', size: 100, fileType: 'text'), isFalse);
      });

      test('empty or nameless is always dropped', () {
        expect(tiny('note.txt', size: 0, fileType: 'text'), isTrue);
        expect(tiny('  ', size: 4096), isTrue);
      });
    });
  });

  group('emule-qt.org bridge pseudo-hashes', () {
    bool bridged(String hash) => isSuspiciousSearchResult(
      aSearchResult(hash: hash, name: 'tears_of_steel_1080p.webm'),
      query: 'tears of steel',
    );

    test('a hash starting with ED2B01 stays out', () {
      // Hashes from a real search (2026-11-27): 99/99 sources, 0 once queued.
      expect(bridged('ed2b0111ffff0b0051ddfbb89eb5ad43'), isTrue);
      expect(bridged('ed2b0112000028a0b174f612afba0d77'), isTrue);
      expect(bridged('ED2B0111FFFF540441E79C6266278B22'), isTrue);
    });

    test('the same name with a real hash passes', () {
      expect(bridged('9b99fa08955658fe57d634397d1a7d0a'), isFalse);
      // Only the whole prefix: ED2B without version 01 is just any MD4.
      expect(bridged('ed2b0211ffff0b0051ddfbb89eb5ad43'), isFalse);
      expect(bridged('0aed2b0111ffff0b0051ddfbb89eb5ad'), isFalse);
    });
  });

  group('applied to a read', () {
    test('removes the suspicious ones and counts them', () {
      final session = withoutSuspiciousResults(
        aSearchSession(
          query: 'film',
          results: [
            aSearchResult(hash: 'a' * 32, name: 'film.mkv'),
            aSearchResult(hash: 'b' * 32, name: 'film.avi.exe'),
            aSearchResult(hash: 'c' * 32, name: 'app.apk'),
          ],
        ),
      );

      expect(session.results.map((item) => item.name), ['film.mkv']);
      expect(session.filteredFakeCount, 2);
      expect(session.query, 'film');
    });
  });
}
