import Testing

@testable import AmuleEngineCore

private let seed = "0011223344556677"

@Suite struct PortMappingProtocolTests {
    @Test func theServersUdpPortIsMappedToo() {
        #expect(
            mappedPortsOf(tcpPort: 4662, udpPort: 4672)
                == [MappedPort(.tcp, 4662), MappedPort(.udp, 4672), MappedPort(.udp, 4665)])
    }

    @Test func natPmpRequestAndReply() {
        let request = buildNatPmpRequest(MappedPort(.tcp, 4662), leaseSeconds: 7200)
        #expect(request == [0, 2, 0, 0, 0x12, 0x36, 0x12, 0x36, 0, 0, 0x1C, 0x20])

        let reply: [UInt8] = [0, 130, 0, 0, 0, 0, 0, 9, 0x12, 0x36, 0x12, 0x36, 0, 0, 0x0E, 0x10]
        let parsed = parseNatPmpReply(reply, MappedPort(.tcp, 4662))
        #expect(parsed == GatewayReply(resultCode: 0, externalPort: 4662, leaseSeconds: 3600))
        #expect(parsed?.grantedLease(for: 4662) == 3600)
        // The reply to another request is not this one's.
        #expect(parseNatPmpReply(reply, MappedPort(.udp, 4662)) == nil)
    }

    // The gateway may hand out another external port: amuled announces its
    // own, so that grant is no use.
    @Test func anotherExternalPortIsNotAGrant() {
        #expect(GatewayReply(resultCode: 0, externalPort: 5000, leaseSeconds: 3600).grantedLease(for: 4662) == nil)
        #expect(GatewayReply(resultCode: 2, externalPort: 4662, leaseSeconds: 3600).grantedLease(for: 4662) == nil)
    }

    @Test func pcpRequestCarriesTheStableNonce() {
        let mapped = MappedPort(.udp, 4672)
        let request = buildPcpRequest(localIp: [192, 168, 0, 10], mapped, leaseSeconds: 7200, nonceSeed: seed)
        #expect(request.count == 60)
        #expect(Array(request[0..<4]) == [2, 1, 0, 0])
        #expect(Array(request[18..<24]) == [0xFF, 0xFF, 192, 168, 0, 10])
        #expect(Array(request[24..<36]) == [0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0, 0, 0x12, 0x40])
        #expect(request[36] == 17)

        var reply = request
        reply[1] = 0x81
        reply[3] = 0
        #expect(parsePcpReply(reply, mapped, nonceSeed: seed)?.grantedLease(for: 4672) == 7200)
        // Another install's nonce: not our mapping.
        #expect(parsePcpReply(reply, mapped, nonceSeed: "ffffffffffffffff") == nil)
        // An error may stop at the header, and still says why.
        #expect(
            parsePcpReply([2, 0x81, 0, 8] + [UInt8](repeating: 0, count: 20), mapped, nonceSeed: seed)
                == GatewayReply(resultCode: 8, externalPort: 0, leaseSeconds: 0))
    }

    @Test func allPortsOrNone() {
        let ports = mappedPortsOf(tcpPort: 1, udpPort: 2)
        #expect(mapAllPorts(ports) { $0.port == 2 ? 600 : 7200 } == 600)
        var asked: [Int] = []
        #expect(
            mapAllPorts(ports) {
                asked.append($0.port)
                return $0.port == 2 ? nil : 7200
            } == nil)
        // A refused port ends it: a silent router costs one timeout.
        #expect(asked == [1, 2])
    }

    @Test func renewalAtHalfTheLeaseSoonerAfterAFailure() {
        #expect(renewalDelaySeconds(grantedLeaseSeconds: 7200) == 3600)
        #expect(renewalDelaySeconds(grantedLeaseSeconds: 30) == 60)
        #expect(renewalDelaySeconds(grantedLeaseSeconds: nil) == 600)
        #expect(!shouldRemap(lastKey: "a", newKey: "a"))
        #expect(shouldRemap(lastKey: "a", newKey: "b"))
        #expect(!shouldRemap(lastKey: "a", newKey: nil))
    }

    /// One `rt_msghdr` (92 bytes) with the addresses its bits announce.
    private func route(index: UInt8, destination: [UInt8], gateway: [UInt8]) -> [UInt8] {
        func sockaddrIn(_ address: [UInt8]) -> [UInt8] {
            [16, 2, 0, 0] + address + [UInt8](repeating: 0, count: 8)
        }
        let body = sockaddrIn(destination) + sockaddrIn(gateway)
        var header = [UInt8](repeating: 0, count: 92)
        let length = 92 + body.count
        header[0] = UInt8(length & 0xFF)
        header[1] = UInt8(length >> 8)
        header[4] = index
        header[12] = 0b11  // RTA_DST | RTA_GATEWAY
        return header + body
    }

    @Test func theDefaultGatewayIsReadFromTheRouteDump() {
        let dump =
            route(index: 3, destination: [10, 0, 0, 0], gateway: [10, 0, 0, 1])
            + route(index: 7, destination: [0, 0, 0, 0], gateway: [192, 168, 0, 1])
        let found = defaultGatewayIPv4(routeDump: dump)
        #expect(found?.gateway == [192, 168, 0, 1])
        #expect(found?.interfaceIndex == 7)
        #expect(defaultGatewayIPv4(routeDump: []) == nil)
        // A truncated message ends the reading instead of running past it.
        #expect(defaultGatewayIPv4(routeDump: Array(dump.prefix(100))) == nil)
    }

    // Home sharing wants the Wi-Fi's gateway, not cellular's default one.
    @Test func theDefaultGatewayOfOneInterface() {
        let dump =
            route(index: 2, destination: [0, 0, 0, 0], gateway: [10, 64, 0, 1])
            + route(index: 7, destination: [0, 0, 0, 0], gateway: [192, 168, 0, 1])
        #expect(defaultGatewayIPv4(routeDump: dump)?.gateway == [10, 64, 0, 1])
        #expect(defaultGatewayIPv4(routeDump: dump, onInterface: 7)?.gateway == [192, 168, 0, 1])
        #expect(defaultGatewayIPv4(routeDump: dump, onInterface: 9) == nil)
    }

    @Test func theLocalAddressIsNeitherLoopbackNorLinkLocal() {
        #expect(mappingLocalAddress([[127, 0, 0, 1], [169, 254, 3, 4], [192, 168, 0, 10]]) == [192, 168, 0, 10])
        #expect(mappingLocalAddress([[169, 254, 3, 4]]) == nil)
    }
}
