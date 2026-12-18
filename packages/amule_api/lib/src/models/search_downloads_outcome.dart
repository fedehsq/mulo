import '../exceptions/amule_exception.dart';

/// How starting several search results at once (the episodes of a season)
/// went: the ones the engine accepted and the ones it refused, by hash. A
/// partial outcome is not rolled back: the files that started stay queued.
final class SearchDownloadsOutcome {
  const SearchDownloadsOutcome({required this.started, required this.failed});

  /// The accepted hashes, in the order they were requested.
  final List<String> started;

  /// The refused hashes, each with its error.
  final Map<String, AmuleException> failed;
}
