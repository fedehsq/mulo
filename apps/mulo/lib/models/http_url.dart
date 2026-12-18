/// Whether [text] is a URL the engine accepts for a server or nodes list:
/// `http://` or `https://`, with a host.
///
/// The same check as amuleapi: a URL it would refuse with a `400`, which in
/// the dialog would only be «something went wrong».
bool isHttpUrl(String text) {
  final uri = Uri.tryParse(text);
  return uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.isNotEmpty;
}
