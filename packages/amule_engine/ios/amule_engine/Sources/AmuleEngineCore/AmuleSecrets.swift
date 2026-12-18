import CryptoKit
import Foundation

/// The per-install secrets, in Android's format (`AmuleSecrets` in
/// AmuleDaemonDecisions.kt). Generated on the device, never written into the
/// app: on the loopback any app talks to the EC and amuleapi ports, and a
/// secret shared by every install protects nothing.
///
/// - `apiPassword`: amuleapi's admin password, which Dart logs in with.
/// - `ecPasswordDigest`: what amuled wants as `ECPassword`, the hex MD5 of a
///   password nobody uses; 16 random bytes have the same shape.
/// - `apiApplied`: the password has been written into `amuleapi-passwords`.
/// - `pcpNonceSeed`: the random half of the PCP mapping nonce
///   ([pcpNonce]): not a secret, but per install, and stable across starts.
public struct AmuleSecrets: Equatable, Sendable {
    public let apiPassword: String
    public let ecPasswordDigest: String
    public let apiApplied: Bool
    public let pcpNonceSeed: String

    public init(apiPassword: String, ecPasswordDigest: String, apiApplied: Bool, pcpNonceSeed: String) {
        self.apiPassword = apiPassword
        self.ecPasswordDigest = ecPasswordDigest
        self.apiApplied = apiApplied
        self.pcpNonceSeed = pcpNonceSeed
    }

    public func applied() -> AmuleSecrets {
        AmuleSecrets(
            apiPassword: apiPassword, ecPasswordDigest: ecPasswordDigest, apiApplied: true,
            pcpNonceSeed: pcpNonceSeed)
    }
}

public let pcpNonceSeedBytes = 8

public func newSecrets(randomBytes: (Int) -> [UInt8]) -> AmuleSecrets {
    AmuleSecrets(
        apiPassword: hex(randomBytes(32)),
        ecPasswordDigest: hex(randomBytes(16)),
        apiApplied: false,
        pcpNonceSeed: hex(randomBytes(pcpNonceSeedBytes)))
}

public func serializeSecrets(_ secrets: AmuleSecrets) -> String {
    "api=\(secrets.apiPassword)\nec=\(secrets.ecPasswordDigest)\napplied=\(secrets.apiApplied)\n"
        + "pcp=\(secrets.pcpNonceSeed)\n"
}

/// Nil if the text is truncated or malformed: the secrets are then generated
/// again, and the passwords file rewritten ([adminPasswordNeedsApplying]).
public func parseSecrets(_ text: String) -> AmuleSecrets? {
    var fields: [String: String] = [:]
    for line in text.split(separator: "\n") {
        guard let equals = line.firstIndex(of: "=") else { continue }
        fields[String(line[..<equals])] = String(line[line.index(after: equals)...])
    }
    guard let api = fields["api"], !api.isEmpty,
        let ec = fields["ec"], isLowerHex(ec, length: 32),
        let pcp = fields["pcp"], isLowerHex(pcp, length: pcpNonceSeedBytes * 2)
    else { return nil }
    return AmuleSecrets(
        apiPassword: api, ecPasswordDigest: ec, apiApplied: fields["applied"] == "true",
        pcpNonceSeed: pcp)
}

/// A non-empty file is not enough: secrets generated again (a keychain that
/// lost its item) leave the previous password in it, and Dart's login would
/// be refused for good. And the other way round: the keychain survives the
/// app's removal, its container does not, so a reinstall finds the secrets
/// applied and the file gone.
public func adminPasswordNeedsApplying(passwordsFileHasContent: Bool, apiApplied: Bool) -> Bool {
    !passwordsFileHasContent || !apiApplied
}

/// `amuleapi-passwords`, as the host writes it. On Android and the desktop
/// `amuleapi --set-admin-pass-stdin` writes it; in-process there is no stdin
/// to give it, but amuleapi accepts a bare MD5 record
/// (`libwebcommon/Credentials.h`) and rewrites it as PBKDF2 at the first
/// login (docs/vendor/ios.md, *The harness*).
public func amuleApiPasswordsFile(apiPassword: String) -> String {
    let digest = Insecure.MD5.hash(data: Data(apiPassword.utf8))
    return "admin=\(hex(Array(digest)))\n"
}

func hex(_ bytes: [UInt8]) -> String {
    bytes.map { String(format: "%02x", $0) }.joined()
}

private func isLowerHex(_ text: String, length: Int) -> Bool {
    text.count == length && text.allSatisfy { ("0"..."9").contains($0) || ("a"..."f").contains($0) }
}
