# flutter_secure_storage on Windows: where the engine secrets really are

The desktop engine's secrets are written by the app through
`flutter_secure_storage` (`EngineSecretRepository`, in the engine plugin) and
read by the MCP server (`packages/amule_mcp`) from outside the app. On Windows
the plugin's README and older versions speak of the Credential Manager; the
version we resolve does not use it. Established on 2026-11-15, by reading the
plugin's source and looking at the PC.

## What the plugin does

`flutter_secure_storage_windows` **4.2.2** (`pubspec.lock`):

- Every key of the app lives in **one file**, `flutter_secure_storage.dat`,
  in `getApplicationSupportDirectory()` — with `path_provider_windows` 2.3.0
  that is `%APPDATA%\<CompanyName>\<ProductName>`, both from the exe's
  `VERSIONINFO` (`windows/runner/Runner.rc`), sanitized: trailing dots are
  dropped. For this app: `%APPDATA%\com.fedeveloper\Mulo\flutter_secure_storage.dat`
  (390 bytes on the PC).
- The file is the whole map as UTF-8 JSON, encrypted with DPAPI:
  `CryptProtectData` with no entropy and no flags, so bound to the Windows
  user (any process of that user can decrypt it), not to the app. Decrypted
  it reads `{"mule.desktop_engine_secrets": "{\"api\":\"<64 hex>\",\"ec\":\"<32 hex>\",\"applied\":true}"}`:
  the value under `AmuleEngineConfig.secretsKey` is `EngineSecretRepository`'s
  JSON, as a string.
- The **Credential Manager is empty** (`cmdkey /list`: nothing). It is only
  read for backward compatibility (`useBackwardCompatibility`, on by default):
  an old entry found there is copied into the file and deleted.
- A file that fails to decrypt or to parse is **deleted** by the plugin on
  the next read; the app then generates new secrets and rewrites `amuleapi`'s
  password at the next start.

Consequence for the app: the folder name is part of the storage key. Changing
`CompanyName` or `ProductName` in `Runner.rc` moves the file, and the app
starts with new secrets — like changing `secretsKey` — while an MCP server
configured with the old path finds nothing. Both are guarded (see
`CLAUDE.md`, *Persistence*).

## Reading it from outside

- The MCP server runs `powershell.exe` (absolute path, Windows PowerShell 5.1)
  with `[System.Security.Cryptography.ProtectedData]::Unprotect(bytes, $null,
  'CurrentUser')` and prints the plaintext in base64 (the console's code page
  stays out of it); Dart decodes it and reads the key. The script goes in
  clear, with `-Command`: `-EncodedCommand` would hide nothing from the
  person and would look, to an EDR or an ASR rule, exactly like a
  credential stealer. Read-only: it never
  writes, and unlike the plugin it never deletes a file it cannot read.
- It works from an **OpenSSH session** of the same user (key authentication),
  not only from the desktop session — tried on 2026-11-15, with the app's
  file written in the interactive session.
- A missing file is the app never started; a decryption failure is another
  user (or a profile whose DPAPI master key is not available). Both are
  `keychain_unavailable`.
- No prompt, unlike the macOS keychain: what protects the secrets is the
  Windows account, as for every other program the user runs.

## The launcher, tried at the same time

- `Start-Process -WindowStyle Minimized` and `WScript.Shell.Run(cmd, 7)`
  (`SW_SHOWMINNOACTIVE`) both start the Flutter runner minimized: the style
  travels in `STARTUPINFO` and the runner's first `ShowWindow(SW_SHOWNORMAL)`
  takes it. With both, the window was still the foreground window right
  after. The likely cause, not proven: the runner template calls `SetFocus`
  on its content when it creates the window, and `SetFocus` activates the
  top-level window. Not fixed: that is the runner's code, not the server's.
