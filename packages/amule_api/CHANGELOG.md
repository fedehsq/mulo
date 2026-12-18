# Changelog

## 0.1.0

First version, extracted from the app Mulo.

- A hand-written retrofit client and DTOs for `amuleapi` (REST + SSE); only
  the client class is exported, the DTOs stay inside.
- The domain models and the sealed `AmuleException` hierarchy, in
  `models.dart` for UI code. Wire values stay in the mappers: connection
  states, file types, search scopes (`SearchScope`) and network selections
  (`NetworkSelection`) are enums.
- `AmuleRepository`, behind `P2pEngineRepository`: health (`fetchHealth`, no
  login needed), status, search, downloads, shared files, preferences
  (bandwidth limits in KiB/s), eD2k servers and Kad, and the event stream.
  Transport errors are translated narrowly: `amuled_rejected` becomes
  `EngineRejectedException` whatever its status, a `409` a
  `ConflictException` with its code, and in a `207` bulk response only an
  item with `amuled_rejected` is a rejection.
- `AmuleAuthInterceptor`: logs in with the admin password, logs in again
  once on a `401`, and backs off after rejected logins.
- `EngineSyncService`: the SSE stream with backoff and `Last-Event-ID`, a
  safety poll, automatic reconnection of a network found down (`autoHeal`),
  speed averages, finished files kept across engine restarts through
  `/shared`, and the download commands. A search result, several at once
  (`startSearchDownloads`, all or none on the total space), or an
  `ed2k://|file|…|<size>|<hash>|…` link (not URL-encoded) is refused with `InsufficientSpaceException` when it does
  not fit; `missingSpaceFor` is the rule as a pure function. A finished,
  shared file is removed only once its copy is confirmed
  (`confirmExported`), or with `deletesOnlyCopy`.
- `SearchService`: one search at a time, from request to results, with an
  anti-fake filter that can be turned off or replaced
  (`isSuspiciousSearchResult` is the default rule).
- `ServerPriorityService`: ranks the eD2k servers and writes their
  priorities, so `amuled`'s own autoconnect picks good ones.
- `downloadCompletions` and `downloadsInProgress`, pure, for a host that
  announces finished files or keeps the machine awake.
- `AmuleEndpoints`: the default loopback host and ports.
- `testing.dart`: a fake HTTP transport, a fake repository and fixtures
  shaped like the server's real payloads.
