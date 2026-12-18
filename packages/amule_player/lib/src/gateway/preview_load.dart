import 'mpv_options.dart';

/// One load of the file into the player: sets [options], reads back the
/// security ones ([mpvGuardedProperties]), and only if they took
/// ([mpvOptionsApplied]) opens references for media_kit's playlist
/// (`access-references=yes`, see the gateway's `_load`) and calls [open].
///
/// Returns the error text to publish, or null when there is nothing to say.
/// It never throws: the caller does not always await the result (the bar
/// discards `reloadAt`'s future), and an exception would end up in the zone,
/// leaving the wait's spinner up for good — the error must arrive as
/// `PreviewPlayback.error`, which ends the wait.
///
/// [superseded] says whether a newer load or a stop arrived meanwhile: it is
/// checked after every await, and a superseded load stops without opening
/// anything and without errors — the state now belongs to whoever superseded
/// it. Otherwise an old reload finishing after a new one would reopen the
/// file from the stale point, or a stop would be followed by an open.
///
/// Kept apart from the gateway because the real player loads libmpv, which a
/// `flutter test` does not have: this way the rule "no protections, no open"
/// has a test.
Future<String?> loadPreview({
  required Map<String, String> options,
  required Future<void> Function(String name, String value) setProperty,
  required Future<String> Function(String name) getProperty,
  required Future<void> Function() open,
  required bool Function() superseded,
}) async {
  var referencesOpened = false;
  try {
    for (final option in options.entries) {
      if (superseded()) return null;
      // media_kit's `setProperty` does not return mpv's outcome: a rejected
      // property is invisible here...
      await setProperty(option.key, option.value);
    }
    // ...which is why the security ones are read back: if the protections
    // are not in place the file does not open, and the viewer sees the
    // player's error instead of the video.
    final readBack = <String, String>{};
    for (final name in mpvGuardedProperties) {
      if (superseded()) return null;
      readBack[name] = await getProperty(name);
    }
    if (superseded()) return null;
    if (!mpvOptionsApplied(readBack)) {
      return 'mpv options not applied: $readBack';
    }
    // Set here, not inside [open], so that a stop or a newer load arriving
    // while it is being set is seen before `Player.open`: inside [open] the
    // stop opened the file anyway (project review, 2026-11-27).
    referencesOpened = true;
    await setProperty(_referencesProperty, 'yes');
    if (superseded()) {
      await _closeReferences(setProperty);
      return null;
    }
    await open();
    return null;
  } on Object catch (error) {
    // A load that fails after opening references leaves them closed: the
    // `on_load` hook that would close them runs only for a file mpv loads.
    if (referencesOpened) await _closeReferences(setProperty);
    // The error of a superseded load belongs to no one any more.
    return superseded() ? null : '$error';
  }
}

const _referencesProperty = 'access-references';

/// Puts `access-references` back to `no` for a load that opened references
/// and then opened nothing. Best effort: a player already disposed may throw,
/// and that error is not the load's.
Future<void> _closeReferences(
  Future<void> Function(String name, String value) setProperty,
) async {
  try {
    await setProperty(_referencesProperty, 'no');
  } on Object {
    // Nothing to do: the next load sets `no` first anyway.
  }
}

/// Queues the loads: the next one starts only when the previous one has
/// finished, its open included.
///
/// Two overlapping loads (an `open` and a `reloadAt`, two `reloadAt` in a
/// row) touch the same mpv properties: B could set `access-references=yes`
/// and then wait for media_kit's lock while A's `on_load` hook put back `no`,
/// and B's playlist could not be read ("Unable to load playlist"); or A's
/// `yes` fell between B's `no` and its read-back, and B said "mpv options not
/// applied". Queued, one load's set, read-back, `yes` and `Player.open`
/// finish before the next one starts. A load superseded while waiting for
/// its turn sees it at [loadPreview]'s first check, and opens nothing.
class LoadQueue {
  Future<void> _last = Future<void>.value();

  /// Runs [load] after every load queued before it. A load that throws does
  /// not stop the queue: its error goes to whoever awaits it, not to the
  /// next ones.
  Future<T> run<T>(Future<T> Function() load) {
    final result = _last.then((_) => load());
    _last = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}
