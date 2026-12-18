# Example

`amule_mcp` is an executable: an MCP client starts it and talks to it over
stdin/stdout. Install it, then register it with your client.

```sh
dart install 'amule_mcp@{git: {url: https://github.com/fedehsq/mulo, path: packages/amule_mcp}}'

# The engine (amuled + amuleapi) must be running on this computer.
claude mcp add amule --env AMULE_API_PASSWORD=<the amuleapi password> -- amule_mcp
```

Or, for a client that reads a JSON configuration and is not started from a
terminal, the installed executable by the absolute path `dart install`
printed (see the package's README):

```json
{
  "mcpServers": {
    "amule": {
      "command": "/Users/<you>/Library/Application Support/Dart/install/bin/amule_mcp",
      "env": { "AMULE_API_PASSWORD": "<the amuleapi password>" }
    }
  }
}
```

Then ask the agent, for example: «search for the Big Buck Bunny video and
show me the best results». It searches, lists what it found and asks which
one to download.

`amule_mcp --help` lists every option: reading the password from the app's
keychain item instead of the environment, opening the app when the engine is
not running, the wait, the log. See the package's README.
