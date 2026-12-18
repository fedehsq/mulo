import 'package:amule_api/src/models/search_result.dart';
import 'package:amule_api/src/models/search_state.dart';
import 'package:amule_api/testing.dart';
import 'package:test/test.dart';

void main() {
  group('availability', () {
    ResultAvailability of(int total, int complete) => availabilityOf(
      aSearchResult(totalSources: total, completeSources: complete),
    );

    test('with no sources there is none', () {
      expect(of(0, 0), ResultAvailability.none);
    });

    test('the thresholds, on both sides of each', () {
      expect(of(1, 0), ResultAvailability.low);
      expect(of(7, 2), ResultAvailability.low);
      expect(of(8, 0), ResultAvailability.good);
      expect(of(3, 3), ResultAvailability.good);
      expect(of(24, 9), ResultAvailability.good);
      expect(of(25, 0), ResultAvailability.high);
      expect(of(10, 10), ResultAvailability.high);
    });
  });

  group('readable title', () {
    test('drops the extension and the separators', () {
      expect(
        humanizedTitleOf('Home_cooking__made.easy.pdf'),
        'Home cooking made easy',
      );
      // A leading dot is not an extension: `.bashrc` does not become empty.
      expect(humanizedTitleOf('.bashrc'), 'bashrc');
    });

    test('dots between two digits are version numbers, and stay', () {
      // It used to become `ubuntu 24 04`: another version, to whoever read it.
      expect(humanizedTitleOf('ubuntu-24.04.iso'), 'ubuntu 24.04');
      expect(
        humanizedTitleOf('debian-13.1.0-amd64-netinst.iso'),
        'debian 13.1.0 amd64 netinst',
      );
      // With no extension, `.04` must not be taken for one.
      expect(humanizedTitleOf('ubuntu-24.04'), 'ubuntu 24.04');
    });

    test('drops the release noise and the attached group', () {
      expect(
        humanizedTitleOf('Big.Buck.Bunny.2008.720p.BluRay.x264-GROUP.mkv'),
        'Big Buck Bunny 2008',
      );
      expect(
        humanizedTitleOf('Big Buck Bunny (2008) 1080p.mkv'),
        'Big Buck Bunny (2008)',
      );
      expect(
        humanizedTitleOf('big_buck_bunny_720p_surround.avi'),
        'big buck bunny surround',
      );
      expect(
        humanizedTitleOf('[eng] Sintel.2010.WEB-DL.H.264.AAC.mp4'),
        'Sintel 2010',
      );
      expect(
        humanizedTitleOf('Elephants.Dream.DVDRip.XviD.{AC3}.avi'),
        'Elephants Dream',
      );
      // A word that contains a token is not noise.
      expect(
        humanizedTitleOf('Isaac_Asimov_-_Foundation.epub'),
        'Isaac Asimov - Foundation',
      );
    });

    test('dashes written by a person stay', () {
      expect(
        humanizedTitleOf('Kevin MacLeod - Local Forecast.mp3'),
        'Kevin MacLeod - Local Forecast',
      );
      expect(humanizedTitleOf('Wi-Fi Setup (2002).avi'), 'Wi-Fi Setup (2002)');
    });

    test('never comes back empty', () {
      expect(humanizedTitleOf('720p.x264.mkv'), '720p x264');
      expect(humanizedTitleOf('[eng].mkv'), '[eng]');
    });
  });

  test('the name under the title only when it says something more', () {
    expect(fileNameAddsToTitle('ubuntu-24.04.iso'), isFalse);
    expect(fileNameAddsToTitle('Home_cooking__made.easy.pdf'), isFalse);
    expect(fileNameAddsToTitle('Kevin MacLeod - Local Forecast.mp3'), isFalse);
    expect(fileNameAddsToTitle('Big Buck Bunny (2008) 1080p.mkv'), isTrue);
    expect(
      fileNameAddsToTitle('Big.Buck.Bunny.2008.720p.BluRay.x264-GROUP.mkv'),
      isTrue,
    );
  });

  test('the type from the extension, in the engine\'s categories', () {
    expect(fileTypeOfName('movie.MKV'), SearchResultFileType.video);
    expect(fileTypeOfName('song.mp3'), SearchResultFileType.audio);
    expect(fileTypeOfName('photo.jpg'), SearchResultFileType.picture);
    expect(fileTypeOfName('book.epub'), SearchResultFileType.document);
    expect(fileTypeOfName('setup.exe'), SearchResultFileType.program);
    // The table is aMule's, even where it surprises: a `cbr` comic and an
    // `msi` are archives, and aMule does not know an `apk`.
    expect(fileTypeOfName('comic.cbr'), SearchResultFileType.archive);
    expect(fileTypeOfName('setup.msi'), SearchResultFileType.archive);
    expect(fileTypeOfName('app.apk'), SearchResultFileType.other);
    expect(fileTypeOfName('photo.heic'), SearchResultFileType.other);
    expect(
      fileTypeOfName('ubuntu-plus-curl.zip'),
      SearchResultFileType.archive,
    );
    expect(fileTypeOfName('ubuntu-24.04.iso'), SearchResultFileType.discImage);
    // The last extension counts: an `.avi.exe` is a program, not a movie.
    expect(fileTypeOfName('movie.avi.exe'), SearchResultFileType.program);
    expect(fileTypeOfName('no-extension'), SearchResultFileType.other);
    expect(fileTypeOfName('.bashrc'), SearchResultFileType.other);
    expect(fileTypeOfName('odd.xyz'), SearchResultFileType.other);
  });

  test('a link is recognised by its prefix, not by its words', () {
    expect(isDownloadLink('ed2k://|file|a|1|abc|/'), isTrue);
    expect(isDownloadLink('magnet:?xt=urn:btih:abc'), isTrue);
    expect(isDownloadLink('how to use ed2k://'), isFalse);
    expect(isDownloadLink('ubuntu'), isFalse);
  });

  test('searches everywhere only where the engine can', () {
    expect(searchScopeFor(searchAllSupported: true), SearchScope.all);
    expect(searchScopeFor(searchAllSupported: false), SearchScope.global);
  });
}
