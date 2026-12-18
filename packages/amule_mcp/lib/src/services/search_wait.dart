import 'dart:async';

import 'package:amule_api/amule_api.dart';

/// The search will not change by itself any more: finished, closed, failed or
/// never started.
bool isSearchSettled(SearchState state) => switch (state) {
  SearchShowing(:final phase) => phase != SearchPhase.running,
  SearchStarting() => false,
  SearchIdle() || SearchFailed() => true,
};

/// The search state as soon as it [isSearchSettled], or as it is after [wait].
///
/// An agent waits for an answer, not a stream: after [wait] it gets what is
/// there, and reads the results that arrive later with `search_results`.
Future<SearchState> waitForSearch(
  ObservableValue<SearchState> state,
  Duration wait,
) {
  if (wait <= Duration.zero || isSearchSettled(state.value)) {
    return Future.value(state.value);
  }
  final done = Completer<SearchState>();
  void onChange() {
    if (!done.isCompleted && isSearchSettled(state.value)) {
      done.complete(state.value);
    }
  }

  state.addListener(onChange);
  final timer = Timer(wait, () {
    if (!done.isCompleted) done.complete(state.value);
  });
  return done.future.whenComplete(() {
    timer.cancel();
    state.removeListener(onChange);
  });
}
