# Changelog

## 0.1.0

- First version: an MCP server over stdio for `amuleapi`, built on
  `amule_api` and installed with `dart install amule_mcp`, with
  thirteen tools (status, search, search results, download a
  result or a link, list, pause, resume and remove downloads, preferences,
  speed profile, stop on low disk space, reconnect).
- Waits for the engine through the public `/health` probe and, when asked,
  opens the app that runs it (`open -g`).
- Reads the `amuleapi` password from `AMULE_API_PASSWORD` or, on macOS, from
  the app's login-keychain item, read-only; re-reads it once after a rejected
  login, then stops with `password_mismatch`.
- Tool results say what happened: `download_search_result` answers an
  `outcome` (`started`, `already_downloading`, `already_downloaded`: a file
  already in the list or just requested is not added again; if the list
  cannot be read the check is skipped), `remove_download` answers
  `status: removed` with `removal` and `partial_data_deleted`, and the two
  preference setters answer `changed`. Search results call their sources
  `network_sources`, downloads `known_sources`. The descriptions document the
  result statuses, availability thresholds, quality values and the 200-result
  window.
- Windows: reads the password from the app's `flutter_secure_storage.dat`
  (DPAPI, decrypted read-only with PowerShell; `--secure-storage-file`), and
  `--launch-app` starts the app's `.exe` minimized.
