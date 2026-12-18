import Foundation

/*
 * The engine's configuration files on iOS: no Apple type, no I/O. Their caller
 * is the plugin's runner, which only reads and writes the files; everything
 * here runs under `swift test` on the Mac. The Kotlin twin is in
 * AmuleDaemonDecisions.kt (`initialAmuleConf`, `withPorts`, …).
 */

/// The ports the app chose (`AmuleEngineConfig`): the plugin has no defaults.
public struct EnginePorts: Equatable, Sendable {
    public let apiPort: Int
    public let ecPort: Int
    public let tcpPort: Int
    public let udpPort: Int

    public init(apiPort: Int, ecPort: Int, tcpPort: Int, udpPort: Int) {
        self.apiPort = apiPort
        self.ecPort = ecPort
        self.tcpPort = tcpPort
        self.udpPort = udpPort
    }
}

/// Where amuled and amuleapi listen for each other and for the app: the
/// loopback, never a choice. The API is reachable by every app on the device
/// through it, so the password is its defence there; beyond it there would be
/// none (CLAUDE.md, *The engine plugin*).
public let engineLoopbackHost = "127.0.0.1"

/// In MiB, as `MinFreeDiskSpace` wants it: the Android and desktop value.
public let minFreeDiskSpaceMiB = 5120

/// The first `amule.conf`. Android's template, with three differences:
/// - no `AppVersion`: amuled writes its own (`Preferences.cpp`), and the
///   version lives in amule_release.properties alone;
/// - `[AmuleApi] Enabled=0`: on iOS nobody may start a process, and amuleapi
///   runs on a thread of the app's instead (its own configuration is
///   [initialAmuleApiConf]);
/// - `TempDir`/`IncomingDir` are rewritten at every start anyway
///   ([amuleConfAtStart]).
///
/// `PreviewPrio=1` as on the other platforms: a starting choice, not a `PATCH`
/// at every start.
public func initialAmuleConf(
    tempDir: String,
    incomingDir: String,
    ports: EnginePorts,
    ecPasswordDigest: String
) -> String {
    """
    [eMule]
    Nick=http://www.amule.org
    Port=\(ports.tcpPort)
    UDPPort=\(ports.udpPort)
    UDPEnable=1
    Autoconnect=1
    ConnectToED2K=1
    ConnectToKad=1
    TempDir=\(tempDir)
    IncomingDir=\(incomingDir)
    ICH=1
    AICHTrust=0
    PreviewPrio=1
    CheckDiskspace=1
    MinFreeDiskSpace=\(minFreeDiskSpaceMiB)
    UPnPEnabled=0
    GeoIPEnabled=0
    GeoIPAutoUpdate=0

    [Obfuscation]
    IsClientCryptLayerSupported=1
    IsCryptLayerRequested=1
    IsClientCryptLayerRequired=0

    [ExternalConnect]
    AcceptExternalConnections=1
    ECAddress=\(engineLoopbackHost)
    ECPort=\(ports.ecPort)
    ECPassword=\(ecPasswordDigest)

    [AmuleApi]
    Enabled=0

    """
}

/// `amule.conf` for this start: the first one, or the existing one with what
/// must hold at every start put back.
///
/// - `TempDir` and `IncomingDir`: the data container's absolute path changes
///   at every install over the app (seen on the iPhone, 2026-12-06), and an old
///   path made amuled fail at start (docs/vendor/ios.md). No absolute
///   container path is kept anywhere else either.
/// - The ports, section by section, as on Android and the desktop: a change of
///   ports in the app's configuration must reach amuled.
/// - `ECAddress` on the loopback and today's `ECPassword`, as Android's
///   `withEcCredentials`.
/// - `[AmuleApi] Enabled=0`: with 1 amuled would try to start amuleapi as a
///   process, which iOS refuses.
/// - UPnP off: it needs multicast, which a free team cannot sign for
///   (docs/plans/ios.md, section 4); GeoIP off, as on Android.
public func amuleConfAtStart(
    existing: String?,
    tempDir: String,
    incomingDir: String,
    ports: EnginePorts,
    ecPasswordDigest: String
) -> String {
    guard let existing else {
        return initialAmuleConf(
            tempDir: tempDir, incomingDir: incomingDir, ports: ports,
            ecPasswordDigest: ecPasswordDigest)
    }
    var text = existing
    for (key, value) in [
        ("TempDir", tempDir),
        ("IncomingDir", incomingDir),
        ("Port", "\(ports.tcpPort)"),
        ("UDPPort", "\(ports.udpPort)"),
        ("UPnPEnabled", "0"),
        ("GeoIPEnabled", "0"),
        ("GeoIPAutoUpdate", "0"),
    ] {
        text = withKeyInSection(text, section: "[eMule]", key: key, value: value)
    }
    for (key, value) in [
        ("ECAddress", engineLoopbackHost),
        ("ECPort", "\(ports.ecPort)"),
        ("ECPassword", ecPasswordDigest),
    ] {
        text = withKeyInSection(text, section: "[ExternalConnect]", key: key, value: value)
    }
    return withKeyInSection(text, section: "[AmuleApi]", key: "Enabled", value: "0")
}

/// The first `amuleapi.conf`: amuleapi's own defaults (`AmuleApiConfig.cpp`),
/// with the app's ports and the EC password amuled expects. On Android and
/// the desktop amuled writes it when it starts amuleapi; here nobody does.
public func initialAmuleApiConf(ports: EnginePorts, ecPasswordDigest: String) -> String {
    """
    [Server]
    BindAddress=\(engineLoopbackHost)
    Port=\(ports.apiPort)
    AllowCORS=0
    CorsOriginAllowlist=
    StaticRoot=
    BasePath=

    [EC]
    Host=\(engineLoopbackHost)
    Port=\(ports.ecPort)
    PasswordMD5=\(ecPasswordDigest)
    Encryption=1

    """
}

/// `amuleapi.conf` for this start. `[Server] BindAddress` goes back on the
/// loopback at every start, as `[AmuleApi] BindAddress` does on Android and
/// the desktop: a file changed later could expose the API beyond the
/// loopback, where the password is its only defence. The ports and the EC
/// password are today's, like `amule.conf`'s.
public func amuleApiConfAtStart(
    existing: String?,
    ports: EnginePorts,
    ecPasswordDigest: String
) -> String {
    guard let existing else {
        return initialAmuleApiConf(ports: ports, ecPasswordDigest: ecPasswordDigest)
    }
    var text = withKeyInSection(
        existing, section: "[Server]", key: "BindAddress", value: engineLoopbackHost)
    text = withKeyInSection(text, section: "[Server]", key: "Port", value: "\(ports.apiPort)")
    text = withKeyInSection(text, section: "[EC]", key: "Host", value: engineLoopbackHost)
    text = withKeyInSection(text, section: "[EC]", key: "Port", value: "\(ports.ecPort)")
    return withKeyInSection(text, section: "[EC]", key: "PasswordMD5", value: ecPasswordDigest)
}

/// [key] in the first [section]: rewritten if present, otherwise added under
/// the header. Unlike Android's, a missing section is appended at the end:
/// here the keys it holds are not preferences but what keeps the engine on
/// the loopback and off `posix_spawn`, so they must exist.
public func withKeyInSection(_ text: String, section: String, key: String, value: String)
    -> String
{
    var lines = text.components(separatedBy: "\n")
    var inSection = false
    var header: Int?
    for (index, line) in lines.enumerated() {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("[") && trimmed.hasSuffix("]") {
            if inSection { break }
            inSection = trimmed == section
            if inSection { header = index }
            continue
        }
        if inSection && line.hasPrefix("\(key)=") {
            lines[index] = "\(key)=\(value)"
            return lines.joined(separator: "\n")
        }
    }
    guard let header else {
        let separator = text.isEmpty || text.hasSuffix("\n") ? "" : "\n"
        return text + separator + "\n\(section)\n\(key)=\(value)\n"
    }
    lines.insert("\(key)=\(value)", at: header + 1)
    return lines.joined(separator: "\n")
}
