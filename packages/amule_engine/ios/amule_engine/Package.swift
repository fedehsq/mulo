// swift-tools-version: 5.9
// The plugin's iOS side, as a Swift package (Flutter's SwiftPM plugin layout).
//
// Three targets:
// - `amule_engine`: the plugin itself (pigeon's `EngineHostApi` over the
//   engine), iOS only, on Flutter and on the two engine frameworks;
// - `AmuleEngineCore`: the decisions, pure Swift on Foundation, which also
//   builds for macOS so that `AMULE_ENGINE_HOST_TESTS=1 swift test` runs them
//   on the Mac with no Simulator — the Kotlin decisions' JUnit split, in
//   Swift;
// - `AmuleEngineEntryPoints`: the C declarations of the engine's entry points,
//   which the frameworks export without a header;
// - `AmuleLanResolver`: the resolver's DNS servers for home sharing's network
//   id, in C because Swift cannot reach libresolv's state.
//
// The engine is not in the plugin: SwiftPM downloads each XCFramework zip from
// this repository's release and checks it against its checksum, which must
// equal `ios-daemon.sha256` / `ios-api.sha256` in amule_release.properties
// (guarded by the repository's architecture test).
import Foundation
import PackageDescription

// `swift test` runs in the plugin's own folder, where Flutter's
// `FlutterFramework` package does not exist: with AMULE_ENGINE_HOST_TESTS=1
// the manifest declares the decisions and their tests only, for macOS too.
// Without it, the whole plugin, as an app's build wants it (Flutter puts this
// package next to `FlutterFramework`, in ios/Flutter/ephemeral/Packages/). An
// environment variable and not a look at the disk for `../FlutterFramework`:
// SwiftPM caches a manifest's answer by its content and its environment, so
// the answer `swift test` got in this folder was served to the app's build
// too, which then found no plugin (tried, 2026-12-06).
let hostTests = Context.environment["AMULE_ENGINE_HOST_TESTS"] != nil

// Before the first release of the iOS engine, or to try a patch:
// `tool/engine_ios.sh install-local <dist>` unzips the two XCFrameworks into
// LocalEngine/ (not committed), and AMULE_ENGINE_IOS_LOCAL=1 in the build's
// environment takes them from there. An environment variable and not the
// folder's presence: SwiftPM caches a manifest's answer by its content and its
// environment, and one that looks at the disk kept "local" after the folder
// was gone (docs/plans/ios.md, section 14).
func engine(_ name: String, checksum: String) -> Target {
    if Context.environment["AMULE_ENGINE_IOS_LOCAL"] != nil {
        return .binaryTarget(name: name, path: "LocalEngine/\(name).xcframework")
    }
    return .binaryTarget(
        name: name,
        url: "https://github.com/fedehsq/mulo/releases/download/amule-ios-3.2.0-1/\(name).xcframework.zip",
        checksum: checksum)
}

let core = Target.target(name: "AmuleEngineCore")
let coreTests = Target.testTarget(
    name: "AmuleEngineCoreTests", dependencies: ["AmuleEngineCore"])

let package: Package
if !hostTests {
    package = Package(
        name: "amule_engine",
        platforms: [.iOS("26.0")],
        products: [
            .library(name: "amule-engine", targets: ["amule_engine"])
        ],
        dependencies: [
            .package(name: "FlutterFramework", path: "../FlutterFramework")
        ],
        targets: [
            .target(
                name: "amule_engine",
                dependencies: [
                    .product(name: "FlutterFramework", package: "FlutterFramework"),
                    "AmuleEngineCore",
                    "AmuleEngineEntryPoints",
                    "AmuleLanResolver",
                    "AmuleDaemon",
                    "AmuleApi",
                ]),
            core,
            .target(name: "AmuleEngineEntryPoints"),
            .target(name: "AmuleLanResolver", linkerSettings: [.linkedLibrary("resolv")]),
            engine(
                "AmuleDaemon",
                checksum: "ba6089580c618d756f31eb694723032217395292e24f457659b41256e66bc4cf"),
            engine(
                "AmuleApi",
                checksum: "6ca5fca59bd9cadac452c5683cfe792a0ae920ef321f47e164fcf7c012aac782"),
        ]
    )
} else {
    package = Package(
        name: "amule_engine",
        platforms: [.iOS("26.0"), .macOS("14.0")],
        targets: [core, coreTests]
    )
}
