// The parts of a file name that are not the title: the extension, the tags in
// square and curly brackets, the release tags. In a file of their own because
// both `humanizedTitleOf` and the host app's episode parser
// (`lib/services/episode_names.dart`) read them: one list, not two copies that
// drift. `amule_api.dart` exports it, not `models.dart`: no extra public name
// for the UI.

/// [fileName] without its extension: up to five characters, at least one
/// letter (a trailing `.04` is a version number, not an extension).
String withoutExtension(String fileName) {
  final match = _extension.firstMatch(fileName);
  return match != null && match.start > 0
      ? fileName.substring(0, match.start)
      : fileName;
}

final _extension = RegExp(r'\.(?=[A-Za-z0-9]*[A-Za-z])[A-Za-z0-9]{1,5}$');

/// The tags in square and curly brackets (`[eng]`, `{GROUP}`): they belong to
/// whoever put the file on the network, not to the content.
final bracketedTags = RegExp(r'\[[^\]]*\]|\{[^}]*\}');

/// Release noise: resolution, codec, source (`720p`, `x264`, `webrip`…), and
/// the group attached with a hyphen to the last of them.
///
/// A whole word, delimited by what is not a letter or a digit, so `aac` does
/// not eat part of `Isaac`. The group after the hyphen is removed only if it
/// is at the end of the name and attached to a noise token. It only makes the
/// titles found on the network readable: it strips the release tags for
/// display, and does nothing else.
final releaseNoise = RegExp(
  r'(?<![A-Za-z0-9])'
  r'(?:480p|576p|720p|1080p|2160p|[xh]\.?26[45]|xvid|divx|hevc|aac|ac3'
  r'|dvdrip|bdrip|brrip|hdrip|webrip|web[-.]?dl|hdtv|bluray)'
  r'(?:-[A-Za-z0-9]+$)?'
  r'(?![A-Za-z0-9])',
  caseSensitive: false,
);
