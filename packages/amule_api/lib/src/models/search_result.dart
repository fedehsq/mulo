import 'release_names.dart';

/// A file category a search on `amuleapi` can be filtered by.
enum SearchFileType {
  any,
  video,
  audio,
  archive,
  document,
  picture,
  discImage,
  program,
}

/// What the engine on this device knows about a search result (`status` in
/// `GET /api/v1/search/{id}/results`).
enum SearchResultStatus { fresh, queued, downloaded, canceled, queuedCanceled }

/// The type of a search result (the engine's `file_type`). A token the client
/// does not know maps to [other]: the UI shows it as a generic file.
enum SearchResultFileType {
  video,
  audio,
  picture,
  document,
  program,
  archive,
  discImage,
  other,
}

/// A single file returned by an eD2k/Kad search.
class SearchResultItem {
  const SearchResultItem({
    required this.hash,
    required this.name,
    required this.sizeBytes,
    required this.totalSources,
    required this.completeSources,
    required this.fileType,
    required this.alreadyDownloaded,
    required this.status,
  });

  final String hash;
  final String name;
  final int sizeBytes;
  final int totalSources;
  final int completeSources;
  final SearchResultFileType fileType;
  final bool alreadyDownloaded;
  final SearchResultStatus status;
}

/// The most results of a search that are read, before the anti-fake filter: a
/// [SearchSession] never holds more.
///
/// A window, not the whole search: the cards are drawn on a phone. The daemon
/// sorts before cutting, so these are the files most people have. It sits
/// among the models because an MCP server tells it to its agent.
const int searchResultsWindow = 200;

/// The state and results of a search session.
class SearchSession {
  const SearchSession({
    required this.searchId,
    required this.query,
    required this.isRunning,
    required this.progressPercent,
    required this.results,
    this.filteredFakeCount = 0,
    this.fileType = SearchFileType.any,
  });

  final int searchId;
  final String query;
  final bool isRunning;
  final int progressPercent;
  final List<SearchResultItem> results;

  /// The number of suspicious/fake results the filter discarded automatically.
  final int filteredFakeCount;

  /// The category filter applied to the search.
  final SearchFileType fileType;
}

/// How easy a file is to get, said in words and not as a percentage: a
/// percentage would be a measurement nobody made.
enum ResultAvailability { none, low, good, high }

/// The thresholds on [item]'s sources. Complete sources weigh more: one person
/// with the whole file is worth more than many with a piece of it.
ResultAvailability availabilityOf(SearchResultItem item) {
  if (item.totalSources == 0) return ResultAvailability.none;
  if (item.completeSources >= 10 || item.totalSources >= 25) {
    return ResultAvailability.high;
  }
  if (item.completeSources >= 3 || item.totalSources >= 8) {
    return ResultAvailability.good;
  }
  return ResultAvailability.low;
}

/// A file name made readable, as the title of a result's card.
///
/// - Removes the extension (up to five characters, at least one letter: a
///   trailing `.04` is a version number, not an extension).
/// - Removes the tags in square and curly brackets (`[eng]`, `{GROUP}`): they
///   belong to whoever put the file on the network. Round brackets stay,
///   because they usually say something about the content: the year
///   (`(2008)`), `(Live)`, `(feat. …)`.
/// - Removes release noise (resolution, codec, source: `720p`, `x264`,
///   `webrip`…) and the group attached with a hyphen to the last of them
///   (`x264-GROUP`). Any other trailing hyphen stays: there is no group in
///   `ubuntu-24.04`.
/// - Puts spaces in place of `_` and of dots, but not of dots between two
///   digits: `ubuntu-24.04.iso` becomes `ubuntu 24.04`, not `ubuntu 24 04`.
///   Hyphens become spaces only if the name does not already use spaces: in
///   `Big Buck Bunny - poster` or in `Wi-Fi` a person wrote them.
///
/// Never returns an empty string: if cleaning leaves nothing, it returns the
/// name with only the separators replaced, and at worst the name as it is.
String humanizedTitleOf(String fileName) {
  final base = withoutExtension(fileName);
  final usesSpaces = base.contains(' ');
  var title = base
      .replaceAll(bracketedTags, ' ')
      .replaceAll(releaseNoise, ' ')
      .replaceAll('_', ' ')
      .replaceAll(_separatorDots, ' ');
  if (!usesSpaces) {
    // A hyphen alone between spaces (`Artist_-_Title`) separates two parts,
    // and stays; those attached to words were only separators.
    title = title.replaceAll(RegExp(r'(?<=\S)-|-(?=\S)'), ' ');
  }
  title = title
      .replaceAll(RegExp(r'\(\s*\)'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'^[\s-]+|[\s-]+$'), '');
  if (title.isNotEmpty) return title;
  final plain = base.replaceAll(RegExp(r'[._\-\s]+'), ' ').trim();
  return plain.isNotEmpty ? plain : fileName;
}

/// Whether the file name says something [humanizedTitleOf] does not already
/// say, and so is worth writing under the title. Only letters and digits are
/// compared, case-insensitively, and without the extension (the file type is
/// already on the card): `ubuntu-24.04.iso` and `ubuntu 24.04` are the same
/// thing, `Sintel.2010.720p.x264-GRP.mkv` says more than `Sintel 2010`.
bool fileNameAddsToTitle(String fileName) {
  String letters(String text) => text.toLowerCase().replaceAll(
    RegExp(r'[^\p{L}\p{N}]', unicode: true),
    '',
  );
  return letters(withoutExtension(fileName)) !=
      letters(humanizedTitleOf(fileName));
}

final _separatorDots = RegExp(r'(?<!\d)\.|\.(?!\d)');

/// The type of a file from its extension, in the same categories as the
/// `file_type` the engine gives search results. Used where the engine does not
/// report it, as in `GET /api/v1/downloads`.
SearchResultFileType fileTypeOfName(String fileName) {
  final dotIndex = fileName.lastIndexOf('.');
  if (dotIndex <= 0) return SearchResultFileType.other;
  final extension = fileName.substring(dotIndex + 1).toLowerCase();
  for (final MapEntry(key: type, value: extensions)
      in _extensionsByType.entries) {
    if (extensions.contains(extension)) return type;
  }
  return SearchResultFileType.other;
}

// An exact copy of aMule's table, `CED2KFileTypes` in `src/OtherFunctions.cpp`
// (the one `GetED2KFileTypeID` reads), entry by entry: search results take
// their type from there, and a file must have the same type in search results
// and in the downloads. No extra extensions, even where they would seem
// obvious (`apk`, `heic`, `opus`, `xz`): for aMule they are "other", and here
// too. For the same reason `cbr`/`cbz` and `msi` are archives.
//
// One string per type and not a `Set` literal: the formatter would put one
// extension per line, and the table could no longer be read at a glance.
final _extensionsByType = <SearchResultFileType, Set<String>>{
  SearchResultFileType.video: _extensions(
    '3g2 3gp 3gp2 3gpp amv asf avi bik divx dvr-ms flc fli flic flv hdmov ifo '
    'm1v m2t m2ts m2v m4b m4v mkv mov movie mp1v mp2v mp4 mpe mpeg mpg mps mpv '
    'mpv1 mpv2 ogm ogv pva qt ram ratdvd rm rmm rmvb rv rv9 smil smk swf tp ts '
    'vid video vivo vob vp6 webm wm wmv xvid',
  ),
  SearchResultFileType.audio: _extensions(
    '669 aac ac3 aif aifc aiff amf amr ams ape au aud audio cda dbm dmf dsm dts '
    'far flac it m1a m2a m4a mdl med mid midi mka mod mol mp1 mp2 mp3 mpa mpc '
    'mpp mtm nst ogg okt psm ptm ra rmi s3m snd stm ult umx wav wma wow xm',
  ),
  SearchResultFileType.picture: _extensions(
    'bmp dcx emf gif ico jfif jpe jpeg jpg pct pcx pic pict png psd psp tga tif '
    'tiff wbmp webp wmf wmp xif xpm',
  ),
  SearchResultFileType.document: _extensions(
    'azw chm css diz doc dot epub hlp htm html mobi nfo odp ods odt otp ots ott '
    'pdf pps ppt ps rtf stc sti stw sxc sxi sxw text txt wri xls xlt xml',
  ),
  SearchResultFileType.program: _extensions(
    'bat cmd com exe hta js jse msc vbe vbs wsf wsh',
  ),
  SearchResultFileType.archive: _extensions(
    '7z ace alz arc arj bz2 cab cbr cbt cbz gz hqx lha lzh msi pak par par2 rar '
    'sea sit sitx tar tbz2 tgz uc2 xpi z zip zoo',
  ),
  SearchResultFileType.discImage: _extensions(
    'bin bwa bwi bws bwt ccd cue dmg dmz img iso mdf mds nrg sub toast',
  ),
};

Set<String> _extensions(String spaced) => spaced.split(' ').toSet();

/// The search bar's text is a link to download, not words to search for.
bool isDownloadLink(String text) =>
    text.startsWith('ed2k://') || text.startsWith('magnet:');
