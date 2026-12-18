import 'search_result.dart';

/// What was asked: kept so it can be run again exactly as it was.
class SearchRequest {
  const SearchRequest({
    required this.query,
    this.scope = SearchScope.global,
    this.fileType = SearchFileType.any,
  });

  final String query;
  final SearchScope scope;
  final SearchFileType fileType;
}

/// Where a search looks.
enum SearchScope {
  /// The eD2k servers, one after the other: it always exists.
  global,

  /// The servers and Kad together, where the engine supports it
  /// (`EngineStatus.searchAllSupported`).
  all,
}

/// Where to search, the [SearchRequest.scope]: [SearchScope.all] where the
/// engine supports it, otherwise [SearchScope.global], which always exists.
SearchScope searchScopeFor({required bool searchAllSupported}) =>
    searchAllSupported ? SearchScope.all : SearchScope.global;

/// How far along the search being looked at is.
enum SearchPhase {
  /// The engine is still searching.
  running,

  /// It finished, or we stopped waiting for it.
  finished,

  /// The engine closed it: the results are visible but can no longer be
  /// downloaded.
  closed,
}

/// The state of the search, as `SearchService` owns it.
sealed class SearchState {
  const SearchState();
}

/// Nothing has been searched yet.
final class SearchIdle extends SearchState {
  const SearchIdle();
}

/// The request went out and the engine has not answered yet.
final class SearchStarting extends SearchState {
  const SearchStarting(this.request);

  final SearchRequest request;
}

/// The search could not be made: [request] is what a retry runs again.
final class SearchFailed extends SearchState {
  const SearchFailed(this.request, this.error);

  final SearchRequest request;
  final Object error;
}

/// A search with its results.
final class SearchShowing extends SearchState {
  const SearchShowing(this.session, this.phase);

  final SearchSession session;
  final SearchPhase phase;
}
