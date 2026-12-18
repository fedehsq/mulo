import 'package:mule/providers/retry_policy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hooks_riverpod/misc.dart';

/// A Riverpod container, disposed automatically.
///
/// Notifiers are tested this way, not inside a widget tree: what matters is
/// the state they produce.
ProviderContainer createContainer({List<Override> overrides = const []}) {
  // The app's own policy: a container that does not receive it retries on
  // its own, and a test about the error would never see the error.

  final container = ProviderContainer(
    overrides: overrides,
    retry: noAutomaticRetry,
  );
  addTearDown(container.dispose);
  return container;
}
