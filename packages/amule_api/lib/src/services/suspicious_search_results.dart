import '../models/search_result.dart';

// The anti-fake filter is a business rule, not a translation of the wire
// format: it lives among the services, and `SearchService` applies it at every
// read.

/// Executable and script extensions commonly used by fakes on eD2k/Kad.
const Set<String> _dangerousExtensions = {
  'exe',
  'scr',
  'bat',
  'cmd',
  'com',
  'msi',
  'vbs',
  'vbe',
  'wsf',
  'wsh',
  'ps1',
  'hta',
  'pif',
  'lnk',
  'reg',
  'cpl',
  'js',
  'jse',
};

/// Android packages and code: the real risk, on a phone. Unlike an `.exe` they
/// install there, and the person using the app cannot tell them apart: they
/// stay out even when the search names them.
const Set<String> _androidPackageExtensions = {
  'apk',
  'apks',
  'apkm',
  'xapk',
  'dex',
};

/// Media, disc image and archive extensions that cannot legitimately be only a
/// few bytes long.
const Set<String> _nonTinyExtensions = {
  'iso',
  'dmg',
  'img',
  'mkv',
  'mp4',
  'avi',
  'mov',
  'wmv',
  'flv',
  'mp3',
  'flac',
  'wav',
  'aac',
  'ogg',
  'zip',
  'rar',
  '7z',
  'tar',
  'gz',
  'bz2',
  'xz',
  'pdf',
  'epub',
};

final RegExp _trailingDotsAndSpaces = RegExp(r'[.\s]+$');

/// Keywords typical of malware and fakes on the eD2k network.
final RegExp _fakeKeywordPattern = RegExp(
  r'\b(codec[_\-\s]?pack|xvid[_\-\s]?codec|divx[_\-\s]?player|password[_\-\s]?inside)\b',
  caseSensitive: false,
);

/// The start of the pseudo-hashes of emule-qt.org's bridges (torrent, usenet,
/// web): the bytes `ED 2B` and version `01` of `enodemeta`'s `metahash`
/// format. They are not a file's MD4 but a catalogue row, with made-up sources
/// (99/99): no eD2K client downloads them, and once queued they stay at 0
/// sources (2026-11-27, see `docs/vendor/amule.md`). A real MD4 starts this way
/// once in 2^24, and it is the same prefix JEmuleServer refuses.
const String _bridgePseudoHashPrefix = 'ed2b01';

/// The rule that decides whether a result is suspicious, for the search
/// [query] made with the [fileType] filter: the shape of
/// [isSuspiciousSearchResult], and what `SearchService(isSuspicious:)` accepts
/// in its place.
typedef SuspiciousResultTest =
    bool Function(
      SearchResultItem item, {
      required String query,
      required SearchFileType fileType,
    });

/// Whether a search result shows the typical signs of a fake or malicious file.
///
/// It is a heuristic on the name and the size, plus the pseudo-hash of the
/// bridges that cannot be downloaded: it never opens the file, so what passes
/// is not «verified», and a UI must not say it is.
///
/// Suspicious means: a bridge pseudo-hash (`ed2b01…`); an empty name or a zero
/// size; an Android package (`.apk`, `.apks`, `.apkm`, `.xapk`, `.dex`),
/// always; a Windows executable or script, unless the search names it or
/// [fileType] is [SearchFileType.program]; a double extension hiding one of
/// those (`film.avi.exe`); a media file, a disc image or an archive under
/// 2 KB; a fake codec pack's name. To change one rule, write your own
/// [SuspiciousResultTest] and call this function for the others.
bool isSuspiciousSearchResult(
  SearchResultItem item, {
  required String query,
  SearchFileType fileType = SearchFileType.any,
}) {
  // A rule on the hash's shape, not the name: it drops the row at the top of
  // the sources that, once queued, never arrives.
  if (item.hash.toLowerCase().startsWith(_bridgePseudoHashPrefix)) {
    return true;
  }

  final trimmedName = item.name.trim();
  if (trimmedName.isEmpty || item.sizeBytes <= 0) {
    return true;
  }

  final lowerName = trimmedName.toLowerCase();
  final lowerQuery = query.trim().toLowerCase();
  // Windows ignores trailing dots and spaces in a name: `setup.exe.` is still
  // an `.exe` to whoever opens it, and read as it is it had no extension.
  final parts = lowerName.replaceFirst(_trailingDotsAndSpaces, '').split('.');
  final ext = parts.length > 1 ? parts.last : '';

  if (_androidPackageExtensions.contains(ext)) {
    return true;
  }

  // Unless the user explicitly searched for a Windows executable, drop
  // executables, screensavers and scripts. The program file type is an
  // explicit request: without this, it would leave whoever picks it
  // empty-handed.
  final userAskedExecutable =
      fileType == SearchFileType.program ||
      // Never `com`: in a query it is almost always a domain («ubuntu.com»),
      // and losing a real `.com` is better than letting through a fake
      // executable named after the site.
      (ext != 'com' && _namedExtensions(lowerQuery).contains(ext));
  if (!userAskedExecutable && _dangerousExtensions.contains(ext)) {
    return true;
  }

  // Misleading double extension (e.g. film.avi.exe, document.pdf.scr).
  if (parts.length >= 3) {
    final prevExt = parts[parts.length - 2];
    if (_nonTinyExtensions.contains(prevExt) &&
        (_dangerousExtensions.contains(ext) ||
            _androidPackageExtensions.contains(ext))) {
      return true;
    }
  }

  // Tiny (< 2 KB) media files, ISOs or archives used as bait.
  final resultType = item.fileType;
  if (item.sizeBytes < 2048 &&
      (_nonTinyExtensions.contains(ext) ||
          resultType == SearchResultFileType.video ||
          resultType == SearchResultFileType.audio ||
          resultType == SearchResultFileType.discImage)) {
    return true;
  }

  // Known fake codec pack patterns.
  if (_fakeKeywordPattern.hasMatch(lowerName)) {
    return true;
  }

  return false;
}

// The extensions the query really names: what follows the last dot of each
// word, plus an `exe`/`msi` written as a separate last word («setup exe»). The
// exemption holds for that extension only: any substring used to be enough,
// and with `com` among the dangerous ones «ubuntu.com» let `.exe` and `.scr`
// through too.
Set<String> _namedExtensions(String lowerQuery) {
  final words = lowerQuery.split(RegExp(r'\s+'));
  return {
    for (final word in words)
      if (word.contains('.')) word.substring(word.lastIndexOf('.') + 1),
    if (words.length > 1 && (words.last == 'exe' || words.last == 'msi'))
      words.last,
  };
}

/// [session] without the results [isSuspicious] calls suspicious, counted in
/// `filteredFakeCount`.
SearchSession withoutSuspiciousResults(
  SearchSession session, {
  SuspiciousResultTest isSuspicious = isSuspiciousSearchResult,
}) {
  final kept = [
    for (final item in session.results)
      if (!isSuspicious(item, query: session.query, fileType: session.fileType))
        item,
  ];
  return SearchSession(
    searchId: session.searchId,
    query: session.query,
    isRunning: session.isRunning,
    progressPercent: session.progressPercent,
    results: List<SearchResultItem>.unmodifiable(kept),
    filteredFakeCount: session.results.length - kept.length,
    fileType: session.fileType,
  );
}
