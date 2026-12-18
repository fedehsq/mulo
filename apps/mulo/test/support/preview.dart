import 'package:amule_api/testing.dart';
import 'package:amule_engine/amule_engine.dart';
import 'package:hooks_riverpod/misc.dart';
import 'package:mule/providers/preview_service.dart';

/// The real preview service, with no downloads to watch: for the screens that
/// show the downloads list and have nothing to do with the preview. Nobody
/// hands it the list, so no file becomes previewable.

Override get noPreviews => previewServiceProvider.overrideWithValue(
  PreviewService(repository: FakeEngineRepository()),
);
