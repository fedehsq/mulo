import '../api/amule_dtos.dart';
import '../models/search_result.dart';
import '../models/search_state.dart';

/// Maps [SearchResultItemDto] to the domain model [SearchResultItem].
SearchResultItem searchResultItemFromDto(SearchResultItemDto dto) {
  return SearchResultItem(
    hash: dto.hash,
    name: dto.name,
    sizeBytes: dto.sizeBytes,
    totalSources: dto.sources.total,
    completeSources: dto.sources.complete,
    fileType: searchResultFileTypeFromWire(dto.fileType),
    alreadyDownloaded: dto.alreadyDownloaded,
    status: searchResultStatusFromWire(dto.status),
  );
}

/// Maps the `status` field of a search result.
///
/// An unknown value maps to [SearchResultStatus.fresh]: the worst that can
/// happen is offering a download the engine then refuses.
SearchResultStatus searchResultStatusFromWire(String status) =>
    switch (status) {
      'queued' => SearchResultStatus.queued,
      'downloaded' => SearchResultStatus.downloaded,
      'canceled' => SearchResultStatus.canceled,
      'queued_canceled' => SearchResultStatus.queuedCanceled,
      _ => SearchResultStatus.fresh,
    };

/// Maps the `file_type` field of a search result (upstream docs: see
/// docs/vendor/amule.md).
SearchResultFileType searchResultFileTypeFromWire(String token) =>
    switch (token) {
      'video' => SearchResultFileType.video,
      'audio' => SearchResultFileType.audio,
      'picture' => SearchResultFileType.picture,
      'text' => SearchResultFileType.document,
      'program' => SearchResultFileType.program,
      'archive' => SearchResultFileType.archive,
      'disc_image' => SearchResultFileType.discImage,
      _ => SearchResultFileType.other,
    };

/// Maps [SearchResultsResponseDto] to the domain model [SearchSession], sorting
/// the results by complete and total sources. On a tie, by size and then by
/// hash: the same order at every read.
///
/// The results are all of the daemon's: which ones to hide is a business rule,
/// applied by `SearchService` (`withoutSuspiciousResults`).
SearchSession searchSessionFromDto(
  SearchResultsResponseDto dto, {
  SearchFileType fileType = SearchFileType.any,
}) {
  final items = dto.results.map(searchResultItemFromDto).toList();

  items.sort((a, b) {
    final byComplete = b.completeSources.compareTo(a.completeSources);
    if (byComplete != 0) return byComplete;
    final byTotal = b.totalSources.compareTo(a.totalSources);
    if (byTotal != 0) return byTotal;
    final bySize = b.sizeBytes.compareTo(a.sizeBytes);
    if (bySize != 0) return bySize;
    // The hash last, so the order is total: with everything else equal, the
    // order the daemon sends them in counted, which can change from one read
    // to the next, and two equal cards swapped places after a tap on
    // the download button, which reads the search again (2026-11-17).
    // Case-insensitive: the same hash written two ways keeps its place.
    return a.hash.toLowerCase().compareTo(b.hash.toLowerCase());
  });

  return SearchSession(
    searchId: dto.searchId,
    query: dto.query,
    isRunning: dto.progress.state == 'running',
    progressPercent: dto.progress.percent,
    results: List<SearchResultItem>.unmodifiable(items),
    fileType: fileType,
  );
}

/// The value of the `file_type` field of `POST /api/v1/search`; `null` for
/// [SearchFileType.any], which does not filter.
String? searchFileTypeToWire(SearchFileType fileType) => switch (fileType) {
  SearchFileType.any => null,
  SearchFileType.video => 'video',
  SearchFileType.audio => 'audio',
  SearchFileType.archive => 'archive',
  SearchFileType.document => 'text',
  SearchFileType.picture => 'picture',
  SearchFileType.discImage => 'disc_image',
  SearchFileType.program => 'program',
};

/// The search `type` amuleapi reads in `POST /api/v1/search`.
String searchScopeToWire(SearchScope scope) => switch (scope) {
  SearchScope.global => 'global',
  SearchScope.all => 'all',
};
