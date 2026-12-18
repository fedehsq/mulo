/// A value read from the engine, as whoever shows it sees it.
///
/// It is not Riverpod's `AsyncValue`, for two reasons: the services cannot
/// know it, and `AsyncError` keeps the previous value — with the engine dead
/// the UI kept showing the last good state. Here a failure has no value to
/// read, so that mistake can no longer be written.
sealed class SyncedValue<T> {
  const SyncedValue();

  /// The value, only if it is the current one.
  T? get valueOrNull => switch (this) {
    SyncedData<T>(:final value) => value,
    SyncedLoading<T>() || SyncedFailure<T>() => null,
  };
}

/// No successful read so far, and the engine may still be starting.
final class SyncedLoading<T> extends SyncedValue<T> {
  const SyncedLoading();
}

final class SyncedData<T> extends SyncedValue<T> {
  const SyncedData(this.value);

  final T value;
}

/// The last read failed.
final class SyncedFailure<T> extends SyncedValue<T> {
  const SyncedFailure(this.error);

  final Object error;
}
