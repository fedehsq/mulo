import 'engine_status.dart';

/// A real-time event emitted by the daemon's SSE stream, `/api/v1/events`.
sealed class EngineEvent {
  const EngineEvent();
}

/// The daemon accepted the connection to the stream.
class EngineStreamOpenedEvent extends EngineEvent {
  const EngineStreamOpenedEvent();
}

/// The eD2k/Kad connection state or the speeds changed.
class EngineStatusChangedEvent extends EngineEvent {
  const EngineStatusChangedEvent(this.status);

  final EngineStatus status;
}

/// A search's results or progress changed.
class EngineSearchUpdatedEvent extends EngineEvent {
  const EngineSearchUpdatedEvent({this.searchId});

  final int? searchId;
}

/// The search no longer exists: its results can no longer be read or
/// downloaded (upstream docs, `search_closed`: see docs/vendor/amule.md).
class EngineSearchClosedEvent extends EngineEvent {
  const EngineSearchClosedEvent({required this.searchId});

  final int searchId;
}

/// The list or the progress of the downloads changed.
class EngineDownloadsUpdatedEvent extends EngineEvent {
  const EngineDownloadsUpdatedEvent();
}

/// A request to resynchronize the whole state.
class EngineResyncEvent extends EngineEvent {
  const EngineResyncEvent();
}

/// A message of the stream: [id] is there even when [event] is of no interest
/// to the UI, because it is what goes back in `Last-Event-ID` on reconnection.
class EngineEventFrame {
  const EngineEventFrame({this.id, this.event});

  final String? id;
  final EngineEvent? event;
}
