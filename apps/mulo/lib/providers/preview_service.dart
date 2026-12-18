import 'package:amule_engine/amule_engine.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'preview_service.g.dart';

/// The preview service: which downloads can already be watched. Built by the
/// engine, in `bootstrap.dart`.
@Riverpod(keepAlive: true)
PreviewService previewService(Ref ref) =>
    throw UnimplementedError('overridden in bootstrap.dart');
