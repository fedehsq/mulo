import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../services/preview_controller.dart';

part 'preview_controller_factory.g.dart';

/// How a download's preview is opened: the engine's session and the real
/// player are wired by `bootstrap.dart`, tests put in fake ones.
@Riverpod(keepAlive: true)
PreviewControllerFactory previewControllerFactory(Ref ref) =>
    throw UnimplementedError('overridden in bootstrap.dart');
