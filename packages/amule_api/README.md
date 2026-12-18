# amule_api

A pure Dart client for `amuleapi`, the REST + SSE front end of the
[aMule](https://github.com/amule-org/amule) daemon `amuled`: the HTTP client
and its DTOs, the domain models, a repository that returns them, and the
services that keep the engine's state current from the event stream.

No Flutter, no Riverpod: it runs in any Dart program, and its suite runs with
`dart test`. It knows nothing about how the engine is started — for that, see
[`amule_engine`](../amule_engine), which builds and wires this package for a
Flutter app.

What is inside:

- `AmuleRepository`, behind the `P2pEngineRepository` interface the services
  depend on (and the fake in `testing.dart` implements): intention-revealing
  methods (`fetchHealth`, `fetchStatus`,
  `startSearch`, `fetchSearchResults`, `pauseDownload`, `listServers`, …)
  returning domain models, with transport errors translated into
  `AmuleException` subtypes (`UnauthorizedException`, `NotFoundException`,
  `ConflictException`, `EngineRejectedException`, `DaemonUnavailableException`,
  …). `AmuleException` is `sealed`, so a `switch` over it is exhaustive: a
  new subtype is a breaking change of this package.
- `AmuleAuthInterceptor`: logs in with the admin password, keeps the token in
  memory, logs in again once on a `401`, and backs off after rejected logins
  (15 s, doubling, up to 5 minutes) so it never trips `amuleapi`'s login
  limiter.
- `EngineSyncService`: opens the SSE stream, re-reads status and downloads on
  its events, reconnects with backoff and `Last-Event-ID`, and keeps a safety
  poll. Its state is an `ObservableValue` — a current value plus listeners.
  Before starting a search result, or an `ed2k://|file|<name>|<size>|<hash>|…`
  link (written out, not URL-encoded), it checks the free space (see
  *Options*; a magnet, or any other link, is not checked);
  `startSearchDownloads` starts several results at once, all or none on the
  total space (`missingSpaceForResults` asks first), and returns a
  `SearchDownloadsOutcome`. A status read that finds eD2k or Kad down asks
  the daemon to reconnect it, at most once every 15 s.
- `SearchService`: one search at a time, from request to results. By default
  it also hides likely fakes (executables, Android packages, tiny "media"
  files) and counts them in `filteredFakeCount`; `fetchSearchResults` on the
  repository returns, unfiltered, every result in the window it reads: the
  `searchResultsWindow` (200) with the most sources.
- `ServerPriorityService`: ranks the eD2k servers and writes their priorities,
  so `amuled`'s own autoconnect picks good ones.
- `AmuleEndpoints`: the default loopback host and ports (`127.0.0.1`, API
  `4713`, EC `4712`, eD2k `4662`/`4672`).

The DTOs and mappers stay in `src/`: what leaves the package is domain models.

## Install

The packages are not on pub.dev: they are taken from this repository, with a
git dependency (pin a commit with `ref:` for a reproducible build).

```yaml
dependencies:
  amule_api:
    git:
      url: https://github.com/fedehsq/mulo
      path: packages/amule_api
```

A command-line sample is in [example/main.dart](example/main.dart).

## Usage

```dart
import 'package:amule_api/amule_api.dart';
import 'package:dio/dio.dart';

Future<void> main() async {
  final dio = Dio(
    BaseOptions(
      baseUrl: 'http://${AmuleEndpoints.loopbackHost}:${AmuleEndpoints.apiPort}',
    ),
  );
  dio.interceptors.add(
    AmuleAuthInterceptor(
      dio: dio,
      passwordProvider: () async => 'the amuleapi admin password',
    ),
  );
  final repository = AmuleRepository(apiClient: AmuleApiClient(dio), dio: dio);

  final status = await repository.fetchStatus();
  print('eD2k: ${status.ed2k.state}, Kad: ${status.kad.state}');

  final searchId = await repository.startSearch(query: 'big buck bunny');
  await Future<void>.delayed(const Duration(seconds: 10));
  final session = await repository.fetchSearchResults(searchId);
  for (final result in session.results) {
    print('${result.name}  ${result.sizeBytes} B  ${result.totalSources} sources');
  }
  await repository.closeSearch(searchId);

  // Or keep the state current from the event stream:
  final sync = EngineSyncService(repository: repository);
  sync.status.addListener(() => print(sync.status.value.valueOrNull));
  sync.start();
}
```

The base URL is the bare origin: the client's paths already carry `/api/v1`.

## Wiring

The services work alone, but together they share one event stream: only
`EngineSyncService` opens it, and hands the others what concerns them through
its constructor's callbacks.

```dart
final search = SearchService(repository: repository);
final priorities = ServerPriorityService(repository: repository);
final sync = EngineSyncService(
  repository: repository,
  onSearchEvent: search.onEngineEvent, // the search's events, and resyncs
  refreshSearch: search.refresh, // re-read after a download starts
  onStatus: priorities.onEngineStatus, // every status read
);
sync.start();
```

A host that copies the finished files elsewhere also passes
`confirmExported` (see *Removing a finished file the engine shares*, below).

## Options

These behaviours can be changed in the constructors; the defaults suit an app that makes no copy of the finished files:

| Parameter | Default | What it does |
| --- | --- | --- |
| `EngineSyncService(diskCopiesPerDownload:)` | `1` | How many times a finished file sits on the disk. A download is refused (`InsufficientSpaceException`) when its size times this number, plus what the active downloads still need, does not fit above the daemon's stop threshold. Pass `2` if your app copies each finished file elsewhere on the same disk. `missingSpaceFor(diskCopies:)` is the same rule as a pure function. |
| `EngineSyncService(autoHeal:)` | `true` | Reconnects a network found down on a status read (`connectNetworks`, at most once every 15 s). With `false` nothing reconnects on its own; `reconnectNetworks()` still does on request. |
| `EngineSyncService(safetyPollInterval:)` | 30 s | How often status and downloads are re-read while the event stream is up: only a net against a lost event. |
| `EngineSyncService(fastPollInterval:)` | 3 s | How often they are re-read while the stream is down or the engine has not answered yet: then the poll is what keeps the state current. |
| `EngineSyncService(startupGrace:)` | 30 s | How long after `start()` a failed read still reads as `SyncedLoading` ("still starting") instead of `SyncedFailure`. Raise it for a daemon that takes longer to come up. |
| `SearchService(filterSuspicious:)` | `true` | Hides likely fakes from the results and counts them in `filteredFakeCount`. With `false` every result the daemon sent is shown, and `filteredFakeCount` stays `0`. |
| `SearchService(isSuspicious:)` | `isSuspiciousSearchResult` | The rule the filter applies, a `SuspiciousResultTest`. To change one rule, write your own and call `isSuspiciousSearchResult` for the rest — for example, to keep Android packages: `(item, {required query, required fileType}) => !item.name.endsWith('.apk') && isSuspiciousSearchResult(item, query: query, fileType: fileType)`. |
| `SearchService(searchTimeout:)` | 2 minutes | How long a search the daemon still reports as running is waited for before it is shown as finished. |

**Removing a finished file the engine shares.** `removeDownload` on a
completed, shared file deletes the engine's file. With a
`confirmExported` callback (an app that copies finished files elsewhere) it
deletes only once the callback confirms the copy. Without one there is no copy
to check, so the engine's file is the only one: it is deleted only when you
pass `removeDownload(item, deletesOnlyCopy: true)` — say so to whoever asked —
and otherwise refused with `ExportNotConfirmedException`
(`ExportRefusal.unverifiable`). Name and completeness are checked against the
engine before deleting, in both cases; without `confirmExported` the folder is
not, so a file with the same hash and name in any folder amuled shares is the
one deleted.

`package:amule_api/models.dart` exports the models and exceptions only — the
library UI code should import. `package:amule_api/testing.dart` has a fake HTTP
transport, a fake repository and fixtures shaped like the server's real
payloads, for tests.

## Notes

- `amuleapi` publishes no OpenAPI spec, so the retrofit interface
  (`src/api/amule_api_client.dart`) and the DTOs (`src/api/amule_dtos.dart`)
  are written by hand; only their `.g.dart` is generated:
  `fvm dart run build_runner build --delete-conflicting-outputs`.
- What `amuled` and `amuleapi` really do — error envelope, SSE details,
  search lifetime, list limits, the login limiter — is in
  [docs/vendor/amule.md](https://github.com/fedehsq/mulo/blob/main/docs/vendor/amule.md).

## Tests

```sh
fvm dart test
```

## Legal note

This package is a client for a peer-to-peer engine on public networks. While
the engine runs it shares the files you download with other people, and the
peers you exchange files with can see your IP address. **You are responsible
for what you search for, download and share**: respect copyright and the laws
of your country, and download only content you have the right to obtain. The
authors do not host, index or control any content on the eD2k or Kad networks.

## License

MIT — see [LICENSE](LICENSE).
