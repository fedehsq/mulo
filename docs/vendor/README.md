# Third-party SDKs, how they really behave

One page for each native SDK or external service the project integrates.

It is not a summary of its documentation: it is what was found out by trying
it — which callback really arrives and in which order, what it does when the
device disconnects halfway through, which field is optional even though the PDF
says it is mandatory. What the documentation declares can be re-read in the
documentation; this, if it is not written here, gets rediscovered from scratch
every time.

- [aMule: amuled and amuleapi](amule.md) — the P2P engine.
- [media_kit: libmpv with FFmpeg inside](media_kit.md) — the preview player.
- [macOS keychain](macos_keychain.md) — the engine secrets, read by the MCP
  server.
- [flutter_secure_storage on Windows](flutter_secure_storage_windows.md) — the
  engine secrets in a DPAPI file, read by the MCP server.
- [Android: the home sharing server](android_lan_server.md) — TLS 1.3 on a
  keystore key, NSD, the camera's pairing link, the upload lowered while
  streaming, as seen on two phones.
- [macOS Local Network permission](macos_local_network.md) — what it blocks
  during the first pairing.
- [Fire TV](fire_tv.md) — the owner's Fire TV Stick 4K: ABI, API level,
  decoding, launcher art, the remote.
- [Android TV](android_tv.md) — a TCL Google TV: ABI, rendering, launcher,
  remote, decoders.
- [iOS](ios.md) — phase 0 on the owner's iPhone: aMule 3.2.0 inside one app,
  the keep-alive, a kill, reinstalls, the Secure Enclave TLS identity.
