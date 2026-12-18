import AmuleEngineCore
import Darwin
import Foundation

/// Opens the P2P ports on the router with NAT-PMP, then PCP: only the I/O is
/// here, the decisions are in AmuleEngineCore's PortMappingProtocol.swift (the
/// Kotlin `AmulePortMapper`'s, without UPnP). The first packet to the router
/// raises iOS's Local Network prompt; declined, the sends fail and the engine
/// stays at Low ID, which still works (docs/plans/ios.md, section 4).
///
/// NAT-PMP and PCP grants expire on their own, so nothing removes them at a
/// stop: the lease ends, as on Android.
final class AmulePortMapper {
    private let queue = DispatchQueue(label: "amule.engine.port-mapping")
    private let ports: [MappedPort]
    private let nonceSeed: String
    // On [queue] only.
    private var lastKey: String?
    private var generation = 0

    private static let gatewayPort: UInt16 = 5351

    init(tcpPort: Int, udpPort: Int, nonceSeed: String) {
        ports = mappedPortsOf(tcpPort: tcpPort, udpPort: udpPort)
        self.nonceSeed = nonceSeed
    }

    /// The network may have changed: maps again if its address pair did.
    func networkChanged() {
        queue.async { self.mapIfNeeded(renewal: false) }
    }

    /// A network that is not ours to map (cellular, a stop): the next one
    /// maps from scratch.
    func forgetNetwork() {
        queue.async {
            self.lastKey = nil
            self.generation += 1
        }
    }

    private func mapIfNeeded(renewal: Bool) {
        let endpoints = currentEndpoints()
        guard renewal || shouldRemap(lastKey: lastKey, newKey: endpoints?.key) else { return }
        lastKey = endpoints?.key
        generation += 1
        guard let endpoints else { return }
        let lease =
            mapAllPorts(ports) { natPmp(gateway: endpoints.gatewayIp, $0) }
            ?? mapAllPorts(ports) { pcp(endpoints, $0) }
        if let lease {
            engineLog.info("P2P ports opened on the router (lease \(lease) s)")
        } else {
            engineLog.info("The router opens no port by NAT-PMP or PCP: the engine stays at Low ID here")
        }
        let scheduled = generation
        queue.asyncAfter(deadline: .now() + .seconds(renewalDelaySeconds(grantedLeaseSeconds: lease))) {
            // A newer network or a stop since then: that one decides.
            guard self.generation == scheduled else { return }
            self.mapIfNeeded(renewal: true)
        }
    }

    private func natPmp(gateway: [UInt8], _ mapped: MappedPort) -> Int? {
        exchange(gateway: gateway, buildNatPmpRequest(mapped, leaseSeconds: portMappingLeaseSeconds))
            .flatMap { parseNatPmpReply($0, mapped) }?.grantedLease(for: mapped.port)
    }

    private func pcp(_ endpoints: MappingEndpoints, _ mapped: MappedPort) -> Int? {
        let request = buildPcpRequest(
            localIp: endpoints.localIp, mapped, leaseSeconds: portMappingLeaseSeconds, nonceSeed: nonceSeed)
        return exchange(gateway: endpoints.gatewayIp, request)
            .flatMap { parsePcpReply($0, mapped, nonceSeed: nonceSeed) }?.grantedLease(for: mapped.port)
    }

    /// One request, one second for the answer. A connected socket: packets
    /// from anyone but the gateway are discarded.
    private func exchange(gateway: [UInt8], _ request: [UInt8]) -> [UInt8]? {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = Self.gatewayPort.bigEndian
        address.sin_addr.s_addr = gateway.withUnsafeBytes { $0.load(as: UInt32.self) }
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard connected == 0 else { return nil }
        var timeout = timeval(tv_sec: 1, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        guard send(fd, request, request.count, 0) == request.count else { return nil }
        var buffer = [UInt8](repeating: 0, count: 1100)
        let received = recv(fd, &buffer, buffer.count, 0)
        return received > 0 ? Array(buffer.prefix(received)) : nil
    }

    /// The default IPv4 gateway from the routing table, and the address of
    /// the interface that reaches it.
    private func currentEndpoints() -> MappingEndpoints? {
        guard let dump = ipv4GatewayRouteDump(), let route = defaultGatewayIPv4(routeDump: dump) else { return nil }
        var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
        guard if_indextoname(UInt32(route.interfaceIndex), &name) != nil else { return nil }
        let interface = String(cString: name)
        guard let local = mappingLocalAddress(ipv4Addresses(of: interface)) else { return nil }
        return MappingEndpoints(localIp: local, gatewayIp: route.gateway)
    }

    private func ipv4Addresses(of interface: String) -> [[UInt8]] {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return [] }
        defer { freeifaddrs(first) }
        var result: [[UInt8]] = []
        var cursor = first
        while let entry = cursor?.pointee {
            if let address = entry.ifa_addr, address.pointee.sa_family == sa_family_t(AF_INET),
                String(cString: entry.ifa_name) == interface
            {
                address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                    result.append(withUnsafeBytes(of: $0.pointee.sin_addr.s_addr) { Array($0) })
                }
            }
            cursor = entry.ifa_next
        }
        return result
    }
}

/// The IPv4 routes with a gateway, as the `PF_ROUTE` sysctl dumps them: read
/// by `defaultGatewayIPv4`, for port mapping and for home sharing's network
/// id. NET_RT_FLAGS and RTF_GATEWAY by value: the iOS SDK has no
/// net/route.h, though the sysctl answers in the sandbox.
func ipv4GatewayRouteDump() -> [UInt8]? {
    var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, AF_INET, 2, 0x2]
    var length = 0
    guard sysctl(&mib, 6, nil, &length, nil, 0) == 0, length > 0 else { return nil }
    var dump = [UInt8](repeating: 0, count: length)
    guard sysctl(&mib, 6, &dump, &length, nil, 0) == 0 else { return nil }
    return Array(dump.prefix(length))
}
