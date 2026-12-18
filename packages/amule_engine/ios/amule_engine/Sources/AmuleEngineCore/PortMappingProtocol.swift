import Foundation

/*
 * NAT-PMP (RFC 6886) and PCP (RFC 6887), ported from the Kotlin
 * AmulePortMappingProtocol.kt: no Apple type, no I/O. Their caller is the
 * plugin's port mapper, which only sends and receives. No UPnP: it needs SSDP
 * multicast, which on iOS needs an entitlement a free team cannot have
 * (docs/plans/ios.md, section 4).
 */

public enum MappedTransport: Equatable, Sendable {
    case udp, tcp

    var natPmpOpcode: UInt8 { self == .udp ? 1 : 2 }
    var pcpProtocol: UInt8 { self == .udp ? 17 : 6 }
}

public struct MappedPort: Equatable, Sendable {
    public let transport: MappedTransport
    public let port: Int

    public init(_ transport: MappedTransport, _ port: Int) {
        self.transport = transport
        self.port = port
    }
}

/// eD2k/Kad's TCP and UDP, and the servers' UDP, which `amule.conf` does not
/// name: amuled derives it from the TCP one, plus 3.
public func mappedPortsOf(tcpPort: Int, udpPort: Int) -> [MappedPort] {
    [MappedPort(.tcp, tcpPort), MappedPort(.udp, udpPort), MappedPort(.udp, tcpPort + 3)]
}

/// The pair a mapping is for: the same router with a new local address (a
/// DHCP renewal) leaves the old mapping pointing elsewhere.
public struct MappingEndpoints: Equatable, Sendable {
    public let localIp: [UInt8]
    public let gatewayIp: [UInt8]

    public init(localIp: [UInt8], gatewayIp: [UInt8]) {
        self.localIp = localIp
        self.gatewayIp = gatewayIp
    }

    public var key: String { "\(dotted(localIp))|\(dotted(gatewayIp))" }
}

public func dotted(_ address: [UInt8]) -> String {
    address.map(String.init).joined(separator: ".")
}

public func shouldRemap(lastKey: String?, newKey: String?) -> Bool {
    newKey != nil && newKey != lastKey
}

/// All the ports or none, as on Android: with only one of the three open Kad
/// stays firewalled. It stops at the first refused port, so a silent router
/// costs one timeout. NAT-PMP and PCP leases expire on their own, so ports
/// granted before a refusal are left to expire.
///
/// - Returns: the shortest lease granted, nil if a port stayed closed.
public func mapAllPorts(_ ports: [MappedPort], mapPort: (MappedPort) -> Int?) -> Int? {
    var shortest = Int.max
    for port in ports {
        guard let lease = mapPort(port) else { return nil }
        shortest = min(shortest, lease)
    }
    return shortest
}

/// About half the lease actually granted (a gateway may shorten it), retried
/// sooner after a failure. Android's values.
public func renewalDelaySeconds(grantedLeaseSeconds: Int?) -> Int {
    guard let lease = grantedLeaseSeconds else { return 600 }
    if lease == 0 { return 3600 }
    return max(lease / 2, 60)
}

public struct GatewayReply: Equatable, Sendable {
    public let resultCode: Int
    public let externalPort: Int
    public let leaseSeconds: Int

    /// The external port must be the internal one: amuled announces the
    /// configured port, so another one is of no use to anyone.
    public func grantedLease(for port: Int) -> Int? {
        resultCode == 0 && externalPort == port && leaseSeconds > 0 ? leaseSeconds : nil
    }
}

public let portMappingLeaseSeconds = 7200

public func buildNatPmpRequest(_ mapped: MappedPort, leaseSeconds: Int) -> [UInt8] {
    [0, mapped.transport.natPmpOpcode, 0, 0] + bigEndian16(mapped.port) + bigEndian16(mapped.port)
        + bigEndian32(leaseSeconds)
}

/// Nil if the packet is not the reply to this request.
public func parseNatPmpReply(_ bytes: [UInt8], _ mapped: MappedPort) -> GatewayReply? {
    guard bytes.count >= 16, bytes[0] == 0, bytes[1] == 128 + mapped.transport.natPmpOpcode,
        readBigEndian16(bytes, 8) == mapped.port
    else { return nil }
    return GatewayReply(
        resultCode: readBigEndian16(bytes, 2), externalPort: readBigEndian16(bytes, 10),
        leaseSeconds: Int(Int32(bitPattern: UInt32(readBigEndian32(bytes, 12)))))
}

/// The MAP nonce (RFC 6887 §11.1): the per-install random seed (8 bytes,
/// `AmuleSecrets.pcpNonceSeed`) and the port. Stable across starts on purpose:
/// a PCP server renews or deletes a mapping only for the nonce that made it.
public func pcpNonce(seedHex: String, port: Int) -> [UInt8] {
    precondition(seedHex.count == pcpNonceSeedBytes * 2, "PCP nonce seed of the wrong length")
    var seed: [UInt8] = []
    var index = seedHex.startIndex
    while index < seedHex.endIndex {
        let next = seedHex.index(index, offsetBy: 2)
        seed.append(UInt8(seedHex[index..<next], radix: 16) ?? 0)
        index = next
    }
    return seed + bigEndian32(port)
}

public func buildPcpRequest(
    localIp: [UInt8], _ mapped: MappedPort, leaseSeconds: Int, nonceSeed: String
) -> [UInt8] {
    let ipv4Mapped = [UInt8](repeating: 0, count: 10) + [0xFF, 0xFF]
    return [2, 1, 0, 0] + bigEndian32(leaseSeconds)
        // The client's address, IPv4-mapped IPv6.
        + ipv4Mapped + localIp
        // MAP: nonce, protocol, reserved, ports, suggested external address.
        + pcpNonce(seedHex: nonceSeed, port: mapped.port)
        + [mapped.transport.pcpProtocol, 0, 0, 0]
        + bigEndian16(mapped.port) + bigEndian16(mapped.port)
        + ipv4Mapped + [0, 0, 0, 0]
}

/// Nil if the packet is not the reply to this request.
public func parsePcpReply(_ bytes: [UInt8], _ mapped: MappedPort, nonceSeed: String) -> GatewayReply? {
    guard bytes.count >= 24, bytes[0] == 2, bytes[1] == 0x81 else { return nil }
    let resultCode = Int(bytes[3])
    // An error reply may stop at the header: its code counts all the same.
    if resultCode != 0 { return GatewayReply(resultCode: resultCode, externalPort: 0, leaseSeconds: 0) }
    guard bytes.count >= 60,
        Array(bytes[24..<36]) == pcpNonce(seedHex: nonceSeed, port: mapped.port),
        bytes[36] == mapped.transport.pcpProtocol,
        readBigEndian16(bytes, 40) == mapped.port
    else { return nil }
    return GatewayReply(
        resultCode: 0, externalPort: readBigEndian16(bytes, 42),
        leaseSeconds: Int(Int32(bitPattern: UInt32(readBigEndian32(bytes, 4)))))
}

// --- The gateway, from the routing table ------------------------------------------------

/// The IPv4 default gateway, from the dump of `sysctl` `CTL_NET`, `PF_ROUTE`,
/// `NET_RT_FLAGS`, `RTF_GATEWAY` (works in the device's sandbox,
/// docs/vendor/ios.md). The iOS SDK lacks `net/route.h`, so the messages are
/// read here by their layout, which is Darwin's ABI: `rt_msghdr` is 92 bytes
/// (its length at 0, `rtm_index` at 4, `rtm_addrs` at 12), followed by the
/// addresses its `rtm_addrs` bits announce, each padded to 4 bytes.
///
/// - Parameter onInterface: only a route through this interface index (home
///   sharing wants the Wi-Fi's, which is not the default one on cellular).
/// - Returns: the gateway of the first default route (destination 0.0.0.0)
///   with an IPv4 gateway, and the index of its interface.
public func defaultGatewayIPv4(
    routeDump bytes: [UInt8], onInterface: Int? = nil
) -> (gateway: [UInt8], interfaceIndex: Int)? {
    let headerLength = 92
    let destinationBit = 1 << 0
    let gatewayBit = 1 << 1
    var offset = 0
    while offset + headerLength <= bytes.count {
        let messageLength = Int(bytes[offset]) | Int(bytes[offset + 1]) << 8
        guard messageLength >= headerLength, offset + messageLength <= bytes.count else { return nil }
        let interfaceIndex = Int(bytes[offset + 4]) | Int(bytes[offset + 5]) << 8
        let addresses = Int(readLittleEndian32(bytes, offset + 12))
        var cursor = offset + headerLength
        var destination: [UInt8]?
        var gateway: [UInt8]?
        // RTAX_DST and RTAX_GATEWAY are the first two: nothing after them matters.
        for bit in [destinationBit, gatewayBit] where addresses & bit != 0 {
            guard cursor + 2 <= offset + messageLength else { break }
            let length = Int(bytes[cursor])
            let family = bytes[cursor + 1]
            // sockaddr_in: length 16, AF_INET (2), port at 2, address at 4.
            let address = family == 2 && length >= 8 ? Array(bytes[(cursor + 4)..<(cursor + 8)]) : nil
            if bit == destinationBit { destination = address } else { gateway = address }
            cursor += length > 0 ? (length + 3) & ~3 : 4
        }
        if destination == [0, 0, 0, 0], let gateway, gateway != [0, 0, 0, 0],
            onInterface == nil || onInterface == interfaceIndex
        {
            return (gateway, interfaceIndex)
        }
        offset += messageLength
    }
    return nil
}

/// The local address to map from: the interface's first IPv4 that is neither
/// loopback nor link-local.
public func mappingLocalAddress(_ candidates: [[UInt8]]) -> [UInt8]? {
    candidates.first { $0.count == 4 && $0[0] != 127 && !($0[0] == 169 && $0[1] == 254) && $0 != [0, 0, 0, 0] }
}

// --- Bytes ----------------------------------------------------------------------------

private func bigEndian16(_ value: Int) -> [UInt8] {
    [UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF)]
}

private func bigEndian32(_ value: Int) -> [UInt8] {
    [UInt8((value >> 24) & 0xFF), UInt8((value >> 16) & 0xFF), UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF)]
}

private func readBigEndian16(_ bytes: [UInt8], _ offset: Int) -> Int {
    Int(bytes[offset]) << 8 | Int(bytes[offset + 1])
}

private func readBigEndian32(_ bytes: [UInt8], _ offset: Int) -> Int {
    Int(bytes[offset]) << 24 | Int(bytes[offset + 1]) << 16 | Int(bytes[offset + 2]) << 8 | Int(bytes[offset + 3])
}

private func readLittleEndian32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
    UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8 | UInt32(bytes[offset + 2]) << 16
        | UInt32(bytes[offset + 3]) << 24
}
