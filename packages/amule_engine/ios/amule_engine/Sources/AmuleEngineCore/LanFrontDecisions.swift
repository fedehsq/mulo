import CryptoKit
import Foundation

/*
 * The iPhone's home sharing front (docs/plans/ios.md, phase 6): the native
 * side holds the TLS key and terminates TLS 1.3 on the Wi-Fi, and relays
 * every connection to the Dart server on the loopback, which decides
 * everything else (docs/plans/home_streaming_protocol.md). Here what the
 * native side decides on its own: the certificate it writes, the Wi-Fi
 * address it binds, the first line of every relayed connection.
 */

// --- The certificate (protocol §2) -------------------------------------------------------

/// The self-signed certificate of the phone's key: iOS has no API to make one,
/// so its DER is written here, as phase 0 did. `CN=amule-lan` (no app
/// identity in a certificate anyone can read), valid from 2000-01-01 to
/// 2100-01-01 — the client ignores the dates, but a TLS stack that refuses an
/// expired self-signed certificate before asking would end every pairing on
/// that day — signed ECDSA with SHA-256.
///
/// - Parameters:
///   - publicPoint: the P-256 public key, X9.63 uncompressed (65 bytes), as
///     `SecKeyCopyExternalRepresentation` gives it for a public key.
///   - serial: the serial number's 8 random bytes; a `0x01` goes before them,
///     so the integer is positive and never starts with a redundant zero.
///   - sign: an ECDSA-SHA256 signature of the bytes it is given (DER, X9.62),
///     made with the private key: on the device, in the Secure Enclave.
public func lanSelfSignedCertificate(
    publicPoint: [UInt8], serial: [UInt8], sign: ([UInt8]) throws -> [UInt8]
) rethrows -> [UInt8] {
    let ecdsaWithSha256: [UInt8] = [0x2a, 0x86, 0x48, 0xce, 0x3d, 0x04, 0x03, 0x02]
    let ecPublicKey: [UInt8] = [0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01]
    let prime256v1: [UInt8] = [0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07]
    let commonName: [UInt8] = [0x55, 0x04, 0x03]
    let algorithm = der(0x30, der(0x06, ecdsaWithSha256))
    let name = der(0x30, der(0x31, der(0x30, der(0x06, commonName) + der(0x0c, Array("amule-lan".utf8)))))
    let validity = der(0x30, der(0x17, Array("000101000000Z".utf8)) + der(0x18, Array("21000101000000Z".utf8)))
    let publicKeyInfo = der(
        0x30, der(0x30, der(0x06, ecPublicKey) + der(0x06, prime256v1)) + der(0x03, [0x00] + publicPoint))
    let version = der(0xa0, der(0x02, [0x02]))
    let toBeSigned = der(
        0x30,
        version + der(0x02, [0x01] + serial) + algorithm + name + validity + name + publicKeyInfo)
    let signature = try sign(toBeSigned)
    return der(0x30, toBeSigned + algorithm + der(0x03, [0x00] + signature))
}

/// The to-be-signed part of a certificate [lanSelfSignedCertificate] wrote:
/// what its signature covers. Nil if [certificate] is not that shape.
public func lanCertificateToBeSigned(_ certificate: [UInt8]) -> [UInt8]? {
    guard let outer = derElement(certificate, at: 0), let inner = derElement(certificate, at: outer.start)
    else { return nil }
    return Array(certificate[outer.start..<inner.end])
}

/// Protocol §2: the SHA-256 of the leaf certificate's DER, 64 lowercase hex.
public func lanCertificateFingerprint(_ der: [UInt8]) -> String {
    SHA256.hash(data: der).map { String(format: "%02x", $0) }.joined()
}

/// A DER element: tag, definite length (short or long form), content.
private func der(_ tag: UInt8, _ content: [UInt8]) -> [UInt8] {
    let count = content.count
    var length: [UInt8]
    if count < 0x80 {
        length = [UInt8(count)]
    } else {
        var bytes: [UInt8] = []
        var rest = count
        while rest > 0 {
            bytes.insert(UInt8(rest & 0xff), at: 0)
            rest >>= 8
        }
        length = [0x80 | UInt8(bytes.count)] + bytes
    }
    return [tag] + length + content
}

/// Where the element at [offset] starts its content and where it ends.
private func derElement(_ bytes: [UInt8], at offset: Int) -> (start: Int, end: Int)? {
    guard offset + 2 <= bytes.count else { return nil }
    let first = Int(bytes[offset + 1])
    var start = offset + 2
    var length = first
    if first & 0x80 != 0 {
        let size = first & 0x7f
        guard size > 0, size <= 4, start + size <= bytes.count else { return nil }
        length = bytes[start..<(start + size)].reduce(0) { $0 << 8 | Int($1) }
        start += size
    }
    guard start + length <= bytes.count else { return nil }
    return (start, start + length)
}

// --- The Wi-Fi address (protocol §4.1) ---------------------------------------------------

/// One IPv4 address of an interface, as `getifaddrs` lists it.
public struct InterfaceAddress: Equatable, Sendable {
    public let interface: String
    public let up: Bool
    public let loopback: Bool
    /// Dotted IPv4.
    public let address: String
    public let netmask: String

    public init(interface: String, up: Bool, loopback: Bool, address: String, netmask: String) {
        self.interface = interface
        self.up = up
        self.loopback = loopback
        self.address = address
        self.netmask = netmask
    }
}

/// The interface iOS names Wi-Fi on every iPhone; the front also binds with
/// `requiredInterfaceType = .wifi`, so a wrong guess opens nothing.
public let wifiInterfaceName = "en0"

/// The Wi-Fi's IPv4 and its prefix length: on the Wi-Fi interface, up, not
/// loopback, not link-local; of several, the numerically lowest (§4.1: the
/// order is not guaranteed). Nil without one (`noIpv4`).
public func wifiIpv4Of(_ addresses: [InterfaceAddress]) -> (address: String, prefixLength: Int)? {
    let candidates: [(value: UInt32, address: String, prefix: Int)] = addresses.compactMap { entry in
        guard entry.interface == wifiInterfaceName, entry.up, !entry.loopback,
            let value = ipv4Value(entry.address), let mask = ipv4Value(entry.netmask),
            value >> 16 != 0xa9fe  // 169.254/16
        else { return nil }
        // A netmask is ones then zeros; anything else is not one.
        let prefix = mask.nonzeroBitCount
        guard mask == (prefix == 0 ? 0 : UInt32.max << (32 - prefix)) else { return nil }
        return (value, entry.address, prefix)
    }
    guard let lowest = candidates.min(by: { $0.value < $1.value }) else { return nil }
    return (lowest.address, lowest.prefix)
}

private func ipv4Value(_ text: String) -> UInt32? {
    let parts = text.split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count == 4 else { return nil }
    var value: UInt32 = 0
    for part in parts {
        guard let octet = UInt8(part) else { return nil }
        value = value << 8 | UInt32(octet)
    }
    return value
}

// --- Whether the app can serve ------------------------------------------------------------

/// The app can serve now: in the foreground, or held by the background
/// keep-alive's audio. Otherwise iOS suspends it within seconds, and a
/// suspended app's sockets may be reclaimed (TN2277): the Dart server closes
/// the front rather than leave a listener that stops answering.
public func lanFrontHeld(inBackground: Bool, keepAlivePlaying: Bool) -> Bool {
    !inBackground || keepAlivePlaying
}

// --- The relay --------------------------------------------------------------------------

/// The first line of every connection relayed to the Dart server on the
/// loopback: the secret the server chose, so that no other app on the phone
/// can talk to it in clear text, and the peer's address, which the loopback
/// hides and the server's per-address limits need (protocol §10).
public func lanRelayPreamble(secret: String, peer: String) -> [UInt8] {
    Array("AMULE-LAN-RELAY \(secret) \(peer)\r\n".utf8)
}

// --- The identity in the keychain -------------------------------------------------------

/// `errSecItemNotFound`, written out: this target is Foundation only.
public let keychainItemNotFound: Int32 = -25300

public enum LanIdentityAction: Equatable, Sendable {
    /// The key and its certificate are there.
    case use
    /// Nothing there, or a key without its certificate: a new identity, and
    /// the clients paired with the old one scan a new QR.
    case create
    /// The keychain did not answer (locked before the first unlock, or any
    /// other error): sharing is unavailable this time, and nothing is thrown
    /// away — wiping the key on a transient error would unpair every device.
    case unavailable
}

/// What to do after looking the identity up, by the lookup's status.
public func lanIdentityAction(lookupStatus: Int32) -> LanIdentityAction {
    switch lookupStatus {
    case 0: .use
    case keychainItemNotFound: .create
    default: .unavailable
    }
}

// --- Handshakes ---------------------------------------------------------------------------

public let lanMaxHandshaking = 8
public let lanMaxHandshakingPerPeer = 2

/// A connection just accepted may start its handshake: eight at a time, two
/// from one address (the Kotlin server's unauthenticated limits, §10). The
/// Dart server's limits start only once it is relayed, and a host opening
/// handshakes it never ends would otherwise hold every slot.
public func lanAdmitsHandshake(total: Int, fromPeer: Int) -> Bool {
    total < lanMaxHandshaking && fromPeer < lanMaxHandshakingPerPeer
}
