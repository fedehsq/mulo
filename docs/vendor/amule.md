# aMule: amuled and amuleapi

The P2P engine is two processes from the static release of aMule 3.2.0
(`github.com/amule-org/amule`), which the plugin does not ship: the build
downloads them and verifies them by hash (on Android the plugin's Gradle task
`fetchAmuleBinaries<Variant>`, on the desktop
`packages/amule_engine/tool/engine_binaries.sh`), with version and hash in
`packages/amule_engine/amule_release.properties`. The declared contract is in
the upstream documentation, [`docs/api/REFERENCE.md`][ref] and
[`docs/api/EVENTS.md`][events]; here is what was found out by using them, and
what the code holds in place.

[ref]: https://github.com/amule-org/amule/blob/master/docs/api/REFERENCE.md
[events]: https://github.com/amule-org/amule/blob/master/docs/api/EVENTS.md

## Processes and ports

- **amuled** is the actual eD2k/Kad client. It listens for the EC protocol on
  `127.0.0.1:4712`, and without EC it exits at once: `AcceptExternalConnections`
  necessarily stays at 1, it can only be kept on the loopback.
- **amuleapi** is launched by amuled itself (the `[AmuleApi]` section of
  `amule.conf`, with the path of the binary). It speaks EC with amuled and
  exposes REST + SSE on `127.0.0.1:4713`, paths `/api/v1/...`. It is the only
  thing Dart talks to.
- Towards the outside: `4662` TCP, `4672` and `4665` UDP. Without open ports
  amuled stays LowID, and it decides at the first contact with the server: this
  is why Android tries port mapping (NAT-PMP, PCP, UPnP, in
  `packages/amule_engine/android/.../AmulePortMapper.kt`) *before* starting it,
  with a waiting budget. amuled's own UPnP and GeoIP stay off.
- An orphaned amuleapi keeps 4713 open after amuled has died: the engine's
  liveness is decided on the process, not on the port. Leftovers are looked for
  in `/proc` by comparing the full path of the binary, not the name. On the
  desktop they are looked for with `/bin/ps`: amuled launches amuleapi as
  `<Path> --config-dir=<folder>/ --bind=... --http-port=... --host=...
  --port=...`, with the folder **followed by the separator**, and amuleapi
  writes no pid file. (On macOS, a SIGKILL to amuled took amuleapi down with it
  within a second: the orphan was not reproduced that way, but it is not ruled
  out.)
- `muleLock`, in the configuration folder, is amuled's lock: two lines, the pid
  and `amuled`. A SIGKILL leaves it behind (verified), with the pid of a process
  that no longer exists (or, later on, of another one). This is why the pid
  alone proves nothing: the command line has to be compared.
- On SIGTERM amuled saves credits, queues and routing table, and it takes
  seconds. A second SIGTERM during the wait kills it instantly (the first one
  resets `SIG_DFL`): it must never be sent.
- amuled can **hang without dying** (macOS, 3.2.0, 2026-11-18): a SIGSEGV in
  `CPreferences::GetServerListURLs()`, while building the EC preferences
  packet for a `GET /api/v1/preferences`, and its fatal-signal handler
  (`CamuleApp::OnFatalException`) crashed again inside `wxMB2WC`. The process
  stayed alive at ~900% CPU with 4712 still listening and answering nothing.
  After 30 s amuleapi logged «External Connection lost - exiting» and exited,
  and amuled does not launch it again: nothing listened on 4713. Only SIGKILL
  ends it. The desktop's `DesktopEngineWatchdog` catches it through
  `/api/v1/health` (four failed probes 15 s apart, after a healthy one),
  sends one SIGTERM, SIGKILL 5 s later, and restarts it once.
- amuled can also **exit on its own** (macOS, 3.2.0, 2026-11-18): deleting a
  part file while its write thread still had pending writes logged
  «PartFiles: Write thread: I/O failure … Cannot seek on closed file», then
  «Terminated after throwing an instance of 'std::__1::system_error' what():
  mutex lock failed: Invalid argument», and the process exited. The desktop
  restarts it once, on the hang restart's 10-minute budget. The cause, read
  in the 3.2.0 source: `CPartFile::Delete` (`PartFile.cpp:2722`) strips only
  the writes still *queued* (`DropReferencesTo`), never waits for the batch
  the write thread already took (`m_iWrites`), closes `m_hpartfile` and ends
  in `delete this`; the thread goes on with that batch (`Cannot seek`), then
  locks the freed `m_hpartfileMutex` (`PartFileWriteThread.cpp:193`). It
  happens on cancelling a download that is receiving data. The API exposes no
  pending-write count, so `EngineSyncService.removeDownload` pauses a file
  that can receive (`canPause`) first (sources stop sending:
  `DownloadClient.cpp:856`), waits 2 s (`cancelWriteDrainWait`) and only then
  sends the `DELETE`; a paused, failed or out-of-space file is cancelled at
  once, and the card's pause button is off meanwhile. It narrows the
  window, it does not close it on a stalled disk. Unfixed upstream on master
  (2026-11-18).
- amuled writes `server.met` and `nodes.dat` on exit, with what it has learned.
  Downloading them again on expiry threw away exactly what makes it restart
  quickly: on Android and on the desktop they are downloaded only if missing.
- The stdout pipes must always be drained: when full, amuled blocks on the next
  write, and `--log-stdout` writes on every event.
- `GET /api/v1/health` needs no login and answers `200` whenever amuleapi's
  HTTP server is up: `{"status": "ok", "ec_connected": true,
  "snapshot_ready": true}` — the 3.2.0 binary sends all three (seen on
  2026-11-15). `ec_connected` is the live EC link, `snapshot_ready` whether
  the first refresh has landed. The MCP server waits on it (`fetchHealth`)
  without touching the password; a `snapshot_ready` missing (another amuleapi
  version) is read as `ec_connected`, so the probe still parses.
- Right after starting, amuleapi answers but the EC channel does not have the
  snapshot yet: `503` (`DaemonUnavailableException`). A cold start lasts
  seconds, and with bootstrap files to download on a slow network even minutes.

## Android: binaries, seccomp, SELinux

- Since Android 10 nothing can be executed from the data folder (W^X). The
  binaries travel in the plugin, in `jniLibs/arm64-v8a/`, as `libamuled.so` and
  `libamuleapi.so`, with `useLegacyPackaging = true`: the system extracts them
  into `nativeLibraryDir` as executables. That path changes on every install of
  the APK, so amuleapi's `Path` in `amule.conf` is rewritten at every start.
- The binaries are static musl arm64, and the seccomp filter of `untrusted_app`
  is not the one musl expects. `accept()` uses syscall 202, which bionic does
  not use (it uses `accept4`, 242) and which is therefore blocked: amuled died
  of **SIGSYS at the first incoming peer, only on the phone**. The script
  rewrites it to 242, and turns the other syscalls missing from the filter
  (`set_robust_list`, `setuid`, `setgid`, `shm*`, `fchmodat2`) into `-ENOSYS`.
  If the pattern is not found the build fails, instead of delivering a
  half-patched binary. The patch lives in the plugin's Gradle build, in Kotlin
  (it was Python): same result byte for byte on 3.2.0 (`libamuled.so`
  `2a6833d8…`, `libamuleapi.so` `2697948c…`).
- `getifaddrs()` is blocked by SELinux since Android 11: the local IP and the
  gateway for port mapping come from `ConnectivityManager`.
- On a Pixel 10 Pro (Android 17) logcat shows an SELinux `avc: denied {
  ioctl } … ioctlcmd=0x5413` from amuled on its own logfile once a second
  (2026-11-16): noise, harmless so far, and unrelated to home sharing.
- arm64 only: an APK for other ABIs would install with nothing to start.
- Desktop: `engine_binaries.sh fetch <platform>` extracts them into a per-user
  cache, `bin/` and on macOS the dylibs in `libs/` next to it, because they are
  loaded from `@executable_path/../libs/`. The daemon is looked for only in the
  bundle, where the build copies them, never in the `PATH`: it receives the
  password.

## Windows

Tried on a Windows 11 PC with `aMule-3.2.0-Windows-x64.zip`, 2026-11-15.

- The archive's `amule-portable-x64/bin/` holds `amuled.exe`, `amuleapi.exe`,
  about fifty DLLs (wxWidgets, crypto++, libupnp, curl, OpenSSL...) and
  curl's `ca-bundle.crt`. They are loaded from the `.exe`'s own folder, so
  the build copies the whole set into one `bin\`.
- `amule.conf` is read with `wxFileConfig`, where `\` in a value is an escape:
  `IncomingDir=C:\Users\...\new\Incoming` written plain was read as
  `C:sers...` with `\n` turned into a newline, the folder «couldn't be
  created» (amuled fell back to its default),
  and `[AmuleApi] Path=` became a file that does not exist, so `amuleapi`
  never started. With every `\` doubled all three are right. amuled writes
  the file back in CRLF, keeping the lines it did not change as they were.
- `amuled` writes `muleLock` as on macOS (`<pid>\n` `amuled\n`), and a forced
  exit leaves it behind.
- `amuled` starts `amuleapi` with every argument quoted and the config folder
  followed by a separator: `"...\amuleapi.exe" "--config-dir=<dir>\\"
  "--bind=127.0.0.1" "--http-port=4713" "--host=127.0.0.1" "--port=4712"`
  (the `\\` before the quote is one `\` once parsed). Both command lines are
  readable from PowerShell's `Win32_Process` by the same user.
- There is no graceful stop from outside: no signal, no REST endpoint for it.
  `taskkill /T /F` on `amuled` ends `amuleapi` too. An `amuleapi` whose
  `amuled` was killed alone stays up on the port, and `/api/v1/health` still
  answers `"ec_connected": true` from it.
- The first start of an `amuled.exe` path raises Windows Defender Firewall's
  prompt for «aMule eDonkey/Kademlia client», publisher unknown.

## Authentication and secrets

- The login is `POST /api/v1/auth/login?include_token=true`, with the admin
  password, and it returns a JWT. At the first `401` the interceptor logs in
  again and repeats the request only once; a second `401` is the real answer.
- The password is set with `amuleapi --set-admin-pass-stdin`, which replaces it
  without asking for the old one and invalidates the tokens already issued
  (upstream says so too). It works with amuleapi running as well: it re-reads
  `amuleapi-passwords`, and the next login accepts the new one and rejects the
  old one (verified) — there is no need to restart it to change it. amuled
  wants in `ECPassword` the MD5 of a password nobody uses: amuleapi gets in
  with a one-time token, so 16 random bytes are enough.
- Both are generated per install: on the loopback any app (Android) or any
  program of the user (desktop) can talk to 4712 and 4713. Android keeps them
  in `noBackupFilesDir` (`AmuleSecretStore.kt`), out of the backup: restored on
  another phone they would be reused secrets. The desktop keeps them in the
  keychain (`EngineSecretRepository`). A non-empty `amule.conf` or
  `amuleapi-passwords` is not enough: they may hold the previous secrets (a
  reset keychain), and without rewriting them the login would fail forever.
- Login limiter (defaults declared upstream: 5 failures in 60 s, a 300 s block,
  `429` with `Retry-After`). The block applies per address, so also to the
  right password arriving afterwards; without a wait the 3-second polling armed
  it on its own. This is the reason for the backoff of rejected logins (15 s,
  doubling, capped at 5 min) and for the daemon that does not start if the
  password has not been applied.
- On Android 10 `getExternalFilesDir` is readable by other apps with legacy
  storage: the configuration (with `ECPassword`, `amuleapi-passwords`,
  `cryptkey.dat`) always stays in internal storage; Temp and Incoming stay
  outside.

## Errors

The envelope is `{"error": {"code": "...", "message": "..."}}`. It is
translated in `packages/amule_api/lib/src/repositories/transport_errors.dart`,
narrow on purpose:

- `401`/`403` -> `UnauthorizedException`; `404` -> `NotFoundException`
  (search closed, file already removed); `503` -> `DaemonUnavailableException`.
- `409` -> `ConflictException`, with the `code` from the envelope:
  `selection_changed` (the file changed between reading and confirming),
  `download_completed`, `download_hashing`. Retrying the same thing does not
  help.
- `amuled_rejected` -> `EngineRejectedException` *by code, not by status*:
  upstream sends it as `400` or as `502` depending on the endpoint, and the
  message is amuled's, untranslated. Any other `400` is our own mistake.
- Bulk mutations answer `207` with one outcome per item: a rejected link is a
  `207` with `ok:false`, which has to be read or it passes for a success.

## SSE stream

`GET /api/v1/events?channels=status,downloads,search`. `resync` arrives anyway,
whatever the filter. How `EngineSyncService` uses it:

- First the stream and then the reads (upstream, «Bootstrap»): whatever changes
  between the two arrives anyway as an event.
- Events are a «re-read» signal, not state to apply: the `download_updated`
  events arrive one per file every second, and they are collected for 300 ms
  before re-reading the list.
- Reconnection with `Last-Event-ID`. The ids are per process and restart from
  1: after an amuleapi restart, or a hole in the buffer, the daemon sends
  `resync`, and then everything is re-read. The same on every successful
  reopening.
- The daemon sends `: keepalive` after 15 s of silence: 45 s with nothing means
  a dead connection without a close. The headers have a 20 s ceiling.
- Backoff 1, 2, 4, 8, 16, then 30 s; it resets only after 10 s of the stream
  being up, or a daemon that accepts and closes again would be hammered.
- Safety polling: every 30 s with the stream open, every 3 s with the stream
  down.
- The UTF-8 decoder sits on the stream, not on the TCP chunk: a multibyte
  character straddling two chunks garbled names with accents.

## Search

- `type`: `all` (eD2k and Kad together) only if `/status` says
  `search_all_supported`, otherwise `global`.
- Right after being created, a search may read as `idle` and empty until the
  daemon has done its round: for 5 s it is not declared finished.
- Kad has a fixed lifetime of 45 s and a percentage that is a time ramp, not
  progress (upstream); the global one goes server by server. The app stops
  waiting after 2 minutes and re-reads every 2 s even with no events.
- amuled keeps the last 20 searches: older ones give `404`. The app closes the
  one it abandons with `DELETE`; if that fails, the daemon recycles them. Each
  client closes only its own: the app and the MCP server each have a
  `SearchService`, and neither deletes the other's search. Whether two
  searches running at once (the app's and the MCP server's) interfere inside
  amuled has **not been tried yet**.
- The results are requested sorted by `sources.total`, in a window of 200.
- **Bridge rows from emule-qt.org's servers cannot be downloaded.** Seen on
  2026-11-27 (Galaxy A15 behind a hotspot, Low ID, server «emule-qt.org -
  eNode», `176.125.242.230:5555`): results named «[torrent emule-qt.org] …»
  ranked first with 99/99 or 297/297 sources, and every hash started with
  `ed2b01` (`ed2b0111ffff…`, `ed2b0112…`). Queued, they stayed at 0 sources
  for 5+ minutes. They are not MD4s: `ED 2B` is the magic and `01` the
  version of the `metahash` pseudo-hash of emule-qt's `enodemeta` library
  (next byte: kind, BitTorrent/NZB, and flags; then a file index and 10
  bytes of the release's digest), «a catalogue row rather than a file»,
  with the advertised count capped at 99 (`MaxSources`) — only eMule-Qt,
  which fetches the torrent/usenet/web content itself, can turn them into a
  file ([enodemeta](https://github.com/ModderMule/enodemeta),
  `docs/enodemeta.md`). JEmuleServer bans the same prefix for the same
  reason: invented counts, «no eD2K client can download them», and
  eMule-Qt clients republish them with `OP_OFFERFILES`
  ([PR #145](https://github.com/dagga/JEmuleServer/pull/145), 2026-11-23).
  The anti-fake filter hides any result whose hash starts with `ed2b01`
  (`suspicious_search_results.dart`); a real MD4 does once in 2^24. The
  «[kad emule-qt.org] …» rows carry ordinary hashes and stay: they look
  like real files under a rewritten name, and nothing structural tells them
  apart.

## Lists and downloads

- Without `limit` a list is the first 100 rows, not everything: the app asks
  for `limit=1000000000`. `GET /downloads` without `status=all` excludes the
  completed ones.
- The completed entries of `/downloads` live in memory and disappear on
  restart; `/shared` does not. The list merges the two.
- `POST /downloads_clear_completed` without a `hash` in the body clears **all**
  the completed ones.
- `DELETE /shared/{hash}` wants `confirmed_target` back as it was when read,
  and answers `409 selection_changed` if it has changed.
- A shared file deleted from the disk by hand stays in `/shared` until amuled
  notices: it checks its shared files once a minute and logs `Stopped sharing
  removed file: <path>` (tried on 3.2.0, macOS: gone 7 s and 17 s after the
  `rm`, both times at the same second of the minute). No event reaches the
  channels the app listens to (`status,downloads,search`), and the downloads
  list does not change, so `EngineSyncService` re-reads `/shared` at least once
  a minute (`sharedRecheckInterval`).
- `DELETE /shared/{hash}` on a file already gone from the disk answers `204`
  and drops it from the list: amuled logs the failed unlink (`error 2: No such
  file or directory`) and goes on. `POST /shared_reload` (`202`) re-walks the
  shared folders too, but the app does not need it.
- Every list takes `sort` and `order` (`GET /downloads` sorts by `hash`,
  `name`, `size_bytes`, `progress.percent`, `speed_bytes_per_second`,
  `status`; upstream, *List pagination and sorting*). The app does not use it
  for downloads: the order is a presentation choice
  (`downloadsInProgressOrder`, whole percent, paused last).
- An added download shows up in the list after 1-2 ticks of the daemon.
- Kad switched off reads `disabled`, not `disconnected`: comparing the string,
  the network never reconnected.
- `MinFreeDiskSpace` in `amule.conf` is in MiB; below the threshold amuled
  stops the downloads. Some keys under `[eMule]` are not read by the binary
  (verified with `strings`): obfuscation lives under `[Obfuscation]`.

## eD2k servers

- With `Autoconnect=1` amuled picks the server on its own, trying them by
  priority if `servers.server_priority_system_enabled` is on: the upstream
  default is on, and neither `amule.conf` (Android and desktop) nor the app
  touches it. The app never connects to a server on its own initiative: it only
  writes their priorities (`ServerPriorityService`), and amuled does the rest.
- `user_count` and `file_count` are `0` until the server has reported them
  (upstream); the app treats a `ping_ms` of `0` the same way, as not measured
  (upstream does not say so). At first start they are all expected to be
  unknown, and amuled to learn them over time by querying the servers: still to
  be verified on a phone, so far it is inferred from the documentation.
- The priority has three levels (`low`, `normal`, `high`), with no `auto`.
- The message of an `amuled_rejected` is amuled's own sentence (for example, a
  server you are connected to cannot be removed): it is in the envelope, not in
  dio's message.
