# macOS keychain: the engine secrets, read from outside the app

The desktop engine's secrets are written by the app, through
`flutter_secure_storage` (`EngineSecretRepository`, in the engine plugin), and
read by the MCP server (`packages/amule_mcp`) with `/usr/bin/security`. What
was established, and what is still open.

## The item

- `flutter_secure_storage_darwin` 0.4.1 with `usesDataProtectionKeychain:
  false` writes a **generic password** in the **login** keychain: service
  `flutter_secure_storage_service` (the plugin's default), account = the key,
  here `AmuleEngineConfig.secretsKey` = `mule.desktop_engine_secrets`.
- The value is JSON: `{"api": "<64 hex>", "ec": "<32 hex>", "applied": true}`
  (`_serializeEngineSecrets`). The MCP server reads `api` only
  (`apiPasswordFromSecrets`); a guard test holds the two sides together.
- Read: `security find-generic-password -s <service> -a <account> -w`, which
  prints the value on stdout. Exit `44` means the item does not exist (the
  app has never started the engine).

## The prompt

- The item's access list holds the app that created it, and an ad-hoc
  signature changes on every rebuild: after a rebuild macOS asks the app too.
- `security` is not on the list, so macOS asks the person before giving it
  the value. «Always Allow» would add `security` to the list for good, and
  then any program of the user could read the password through it without a
  prompt: the server's docs say «Allow», every time.
- **Not yet observed**: which dialog `security … -w` raises on this item
  (allow/deny, or the login password as well), and how long it waits. The
  server gives it two minutes (`keychainReadTimeout`), then kills `security`
  and reports `keychain_unavailable`; the login waits as long
  (`passwordTimeout`). A `security` still running when the server exits is
  killed too.
