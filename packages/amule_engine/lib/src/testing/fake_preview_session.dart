import 'package:flutter/foundation.dart';

import '../models/preview.dart';
import '../services/preview_service.dart';

/// A fake preview session: the test decides the state, and checks whether it
/// was closed. The real one is tested with a real server, in
/// `test/services/preview_service_test.dart`.
class FakePreviewSession implements PreviewSession {
  FakePreviewSession([PreviewState initial = PreviewState.opening])
    : stateNotifier = ValueNotifier(initial);

  final ValueNotifier<PreviewState> stateNotifier;
  bool closed = false;
  int resumes = 0;

  @override
  ValueListenable<PreviewState> get state => stateNotifier;

  @override
  void resume() => resumes++;

  @override
  Future<void> close() async => closed = true;
}
