import Testing

@testable import AmuleEngineCore

private let ports = EnginePorts(apiPort: 4713, ecPort: 4712, tcpPort: 4662, udpPort: 4672)
private let digest = String(repeating: "a", count: 32)

@Suite struct AmuleConfTests {
    @Test func theFirstConfKeepsTheApiOffAndEcOnTheLoopback() {
        let conf = amuleConfAtStart(
            existing: nil, tempDir: "/c/Temp", incomingDir: "/c/Incoming", ports: ports,
            ecPasswordDigest: digest)
        #expect(conf.contains("[AmuleApi]\nEnabled=0\n"))
        #expect(conf.contains("ECAddress=127.0.0.1\n"))
        #expect(conf.contains("ECPassword=\(digest)\n"))
        #expect(conf.contains("TempDir=/c/Temp\n"))
        #expect(conf.contains("IncomingDir=/c/Incoming\n"))
        #expect(conf.contains("PreviewPrio=1\n"))
        #expect(conf.contains("UPnPEnabled=0\n"))
        // amuled writes its own version: the plugin carries none.
        #expect(!conf.contains("AppVersion"))
    }

    // An install over the app moves the data container (6067A283… → 43BB2E79…
    // on the iPhone, 2026-12-06): amuled, given the old TempDir, failed to
    // create it and aborted the app.
    @Test func everyStartRewritesThePathsOfThisContainer() {
        let old = initialAmuleConf(
            tempDir: "/old/Temp", incomingDir: "/old/Incoming", ports: ports, ecPasswordDigest: digest)
        let conf = amuleConfAtStart(
            existing: old, tempDir: "/new/Temp", incomingDir: "/new/Incoming", ports: ports,
            ecPasswordDigest: digest)
        #expect(conf.contains("TempDir=/new/Temp\n"))
        #expect(conf.contains("IncomingDir=/new/Incoming\n"))
        #expect(!conf.contains("/old/"))
    }

    @Test func everyStartPutsBackPortsLoopbackPasswordAndNoSpawnedApi() {
        let changed = """
            [eMule]
            Port=1
            UDPPort=2
            UPnPEnabled=1
            [WebServer]
            Port=9999
            [ExternalConnect]
            ECAddress=0.0.0.0
            ECPort=3
            ECPassword=old
            [AmuleApi]
            Enabled=1

            """
        let conf = amuleConfAtStart(
            existing: changed, tempDir: "/t", incomingDir: "/i", ports: ports, ecPasswordDigest: digest)
        #expect(conf.contains("Port=4662\nUDPPort=4672\nUPnPEnabled=0\n"))
        // Another section's `Port=` is not amuled's.
        #expect(conf.contains("[WebServer]\nPort=9999\n"))
        #expect(conf.contains("ECAddress=127.0.0.1\nECPort=4712\nECPassword=\(digest)\n"))
        #expect(conf.contains("[AmuleApi]\nEnabled=0\n"))
    }

    @Test func aMissingSectionIsAddedNotIgnored() {
        let conf = amuleConfAtStart(
            existing: "[eMule]\nPort=1\n", tempDir: "/t", incomingDir: "/i", ports: ports,
            ecPasswordDigest: digest)
        #expect(conf.contains("[AmuleApi]\nEnabled=0\n"))
        #expect(conf.contains("[ExternalConnect]\n"))
        #expect(conf.contains("ECAddress=127.0.0.1"))
    }

    @Test func theApiBindsToTheLoopbackAtEveryStart() {
        let first = amuleApiConfAtStart(existing: nil, ports: ports, ecPasswordDigest: digest)
        #expect(first.contains("[Server]\nBindAddress=127.0.0.1\nPort=4713\n"))
        #expect(first.contains("[EC]\nHost=127.0.0.1\nPort=4712\nPasswordMD5=\(digest)\n"))

        let exposed = first.replacingOccurrences(of: "BindAddress=127.0.0.1", with: "BindAddress=0.0.0.0")
            .replacingOccurrences(of: "Port=4713", with: "Port=8080")
        let conf = amuleApiConfAtStart(existing: exposed, ports: ports, ecPasswordDigest: digest)
        #expect(conf.contains("BindAddress=127.0.0.1\n"))
        #expect(!conf.contains("0.0.0.0"))
        #expect(conf.contains("Port=4713\n"))
    }

    @Test func aKeyIsRewrittenInItsSectionOnly() {
        let text = "[A]\nk=1\n[B]\nk=2\n"
        #expect(withKeyInSection(text, section: "[B]", key: "k", value: "3") == "[A]\nk=1\n[B]\nk=3\n")
        #expect(withKeyInSection(text, section: "[A]", key: "x", value: "9") == "[A]\nx=9\nk=1\n[B]\nk=2\n")
    }
}

@Suite struct AmuleSecretsTests {
    @Test func secretsSurviveTheirFormat() {
        var counter: UInt8 = 0
        let secrets = newSecrets { count in
            (0..<count).map { _ in
                counter &+= 1
                return counter
            }
        }
        #expect(secrets.apiPassword.count == 64)
        #expect(secrets.ecPasswordDigest.count == 32)
        #expect(secrets.pcpNonceSeed.count == 16)
        #expect(!secrets.apiApplied)
        #expect(parseSecrets(serializeSecrets(secrets)) == secrets)
        #expect(parseSecrets(serializeSecrets(secrets.applied()))?.apiApplied == true)
    }

    // Android writes the same text: one format, read by the same rules.
    @Test func androidsFormatIsReadAsIs() {
        let text = "api=pw\nec=\(digest)\napplied=true\npcp=0011223344556677\n"
        #expect(
            parseSecrets(text)
                == AmuleSecrets(
                    apiPassword: "pw", ecPasswordDigest: digest, apiApplied: true,
                    pcpNonceSeed: "0011223344556677"))
    }

    @Test func aTruncatedItemIsNotTrusted() {
        #expect(parseSecrets("api=pw\nec=") == nil)
        #expect(parseSecrets("api=\nec=\(digest)\npcp=0011223344556677\n") == nil)
        #expect(parseSecrets("") == nil)
    }

    // The keychain outlives the app's container: a reinstall finds the secrets
    // applied and no passwords file, and must write it again.
    @Test func thePasswordIsWrittenAgainWhenTheFileIsGone() {
        #expect(adminPasswordNeedsApplying(passwordsFileHasContent: false, apiApplied: true))
        #expect(adminPasswordNeedsApplying(passwordsFileHasContent: true, apiApplied: false))
        #expect(!adminPasswordNeedsApplying(passwordsFileHasContent: true, apiApplied: true))
    }

    @Test func thePasswordsFileHoldsTheMd5OfThePassword() {
        // md5("password"), as amuleapi's legacy record wants it.
        #expect(amuleApiPasswordsFile(apiPassword: "password") == "admin=5f4dcc3b5aa765d61d8327deb882cf99\n")
    }
}
