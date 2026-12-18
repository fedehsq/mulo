import 'dart:convert';

import '../api/amule_dtos.dart';
import '../models/engine_event.dart';
import 'engine_status_mapper.dart';

/// Maps a Server-Sent Events message (`event:` + `data:`) of `/api/v1/events`
/// to a domain [EngineEvent], or `null` if the event is of no interest to the
/// UI.
EngineEvent? parseSseEngineEvent(String eventName, String rawData) {
  switch (eventName) {
    case 'status_changed':
      if (rawData.isEmpty) return null;
      final decoded = jsonDecode(rawData);
      if (decoded is! Map<String, dynamic>) return null;
      return EngineStatusChangedEvent(
        engineStatusFromDto(StatusResponseDto.fromJson(decoded)),
      );
    case 'search_result_added':
    case 'search_result_updated':
    case 'search_result_removed':
    case 'search_progress':
      int? searchId;
      if (rawData.isNotEmpty) {
        final decoded = jsonDecode(rawData);
        if (decoded is Map<String, dynamic>) {
          final id = decoded['search_id'];
          if (id is int) searchId = id;
        }
      }
      return EngineSearchUpdatedEvent(searchId: searchId);
    case 'search_closed':
      if (rawData.isEmpty) return null;
      final decoded = jsonDecode(rawData);
      if (decoded is! Map<String, dynamic>) return null;
      final id = decoded['search_id'];
      return id is int ? EngineSearchClosedEvent(searchId: id) : null;
    case 'download_added':
    case 'download_updated':
    case 'download_removed':
      return const EngineDownloadsUpdatedEvent();
    case 'resync':
      return const EngineResyncEvent();
    default:
      return null;
  }
}
