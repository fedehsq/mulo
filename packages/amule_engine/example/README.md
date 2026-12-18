# amule_engine example

Starts the aMule engine with `AmuleEngine.start` and shows its lifecycle phase
and the eD2k/Kad state read from `amuleapi`.

```sh
flutter run -d macos    # or an arm64 Android device
```

What a host app needs, and this example already has:

- **macOS**: no App Sandbox (`macos/Runner/*.entitlements`), and a Run Script
  build phase «Bundle aMule engine», after the app is assembled and before
  signing, with the one line
  `cd "$FLUTTER_APPLICATION_PATH" && "$FLUTTER_ROOT/bin/dart" run amule_engine:bundle_macos`.
- **Android**: `minSdk 29`, `abiFilters += "arm64-v8a"` and
  `jniLibs.useLegacyPackaging = true` in `android/app/build.gradle.kts`.

Inside the repository the example is a member of the root pub workspace
(`resolution: workspace`); copied elsewhere, drop that line from its
`pubspec.yaml`.
