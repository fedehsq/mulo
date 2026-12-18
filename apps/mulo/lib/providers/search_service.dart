import 'package:amule_api/amule_api.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'search_service.g.dart';

/// The service that owns the search in progress.
@Riverpod(keepAlive: true)
SearchService searchService(Ref ref) =>
    throw UnimplementedError('overridden in bootstrap.dart');
