import AmuleEngineCore
import AmuleLanResolver
import Darwin
import Foundation
import Network
import Security
import UIKit
import dnssd

/// Home sharing's TLS front on the iPhone (docs/plans/ios.md, phase 6): the
/// one listener of the plugin outside the loopback. TLS 1.3 only, with the
/// Secure Enclave key ([AmuleLanIdentity]), bound to the Wi-Fi's IPv4 address
/// and never the wildcard — which would put it on cellular and on VPNs too.
/// Every connection, once its handshake is done, is relayed byte for byte to
/// the Dart server on the loopback, which decides everything else: routes,
/// tokens, files, limits (docs/plans/home_streaming_protocol.md). Opened,
/// advertised and closed when Dart says so.
///
/// It also reports the facts Dart decides on ([facts]): the Wi-Fi's address,
/// gateway and DNS servers, and whether the app can serve now.
final class AmuleLanFront {
    /// The listener, the relays and the record, in order.
    private let queue = DispatchQueue(label: "amule.engine.lan-front")
    // On [queue].
    private var identity: AmuleLanIdentity?
    private var listener: NWListener?
    private var openKey: String?
    private var relays: [ObjectIdentifier: LanRelay] = [:]
    /// The connections still in their handshake, and from whom: cancelled
    /// with the listener, and never relayed after it.
    private var handshaking: [ObjectIdentifier: (connection: NWConnection, peer: String)] = [:]
    private var record: DNSServiceRef?

    // On main.
    private var inBackground: Bool
    private var lastFacts: NativeLanFrontFacts?
    private let monitor = NWPathMonitor()
    private let keepAlivePlaying: () -> Bool
    private let onFactsChanged: (NativeLanFrontFacts) -> Void

    private static let handshakeSeconds = 10.0
    private static let openSeconds = 5.0

    /// On the main thread.
    init(keepAlivePlaying: @escaping () -> Bool, onFactsChanged: @escaping (NativeLanFrontFacts) -> Void) {
        self.keepAlivePlaying = keepAlivePlaying
        self.onFactsChanged = onFactsChanged
        inBackground = UIApplication.shared.applicationState == .background
        let center = NotificationCenter.default
        center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) {
            [weak self] _ in
            self?.inBackground = true
            self?.refreshFacts()
        }
        center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) {
            [weak self] _ in
            self?.inBackground = false
            self?.refreshFacts()
        }
        monitor.pathUpdateHandler = { [weak self] _ in self?.refreshFacts() }
        monitor.start(queue: .main)
    }

    // --- Facts ---------------------------------------------------------------------------

    /// On main: the facts now.
    var facts: NativeLanFrontFacts {
        let held = lanFrontHeld(inBackground: inBackground, keepAlivePlaying: keepAlivePlaying())
        guard let wifi = wifiIpv4Of(Self.interfaceAddresses()) else {
            return NativeLanFrontFacts(held: held, wifiUp: false, dnsServers: [])
        }
        return NativeLanFrontFacts(
            held: held, wifiUp: true, address: wifi.address, prefixLength: Int64(wifi.prefixLength),
            gateway: Self.wifiGateway(), dnsServers: Self.dnsServers())
    }

    /// On main: whenever something they depend on may have changed. Dart is
    /// told only of a change.
    func refreshFacts() {
        let current = facts
        guard current != lastFacts else { return }
        lastFacts = current
        // Not held: closed here at once, not only when Dart hears of it — iOS
        // may suspend the app before Dart's answer comes back, leaving a
        // listener whose sockets it reclaims (TN2277).
        if !current.held { close() }
        onFactsChanged(current)
    }

    private static func interfaceAddresses() -> [InterfaceAddress] {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return [] }
        defer { freeifaddrs(first) }
        var result: [InterfaceAddress] = []
        var cursor = first
        while let entry = cursor?.pointee {
            if let address = entry.ifa_addr, address.pointee.sa_family == sa_family_t(AF_INET),
                let netmask = entry.ifa_netmask
            {
                result.append(
                    InterfaceAddress(
                        interface: String(cString: entry.ifa_name),
                        up: entry.ifa_flags & UInt32(IFF_UP) != 0,
                        loopback: entry.ifa_flags & UInt32(IFF_LOOPBACK) != 0,
                        address: dotted(address), netmask: dotted(netmask)))
            }
            cursor = entry.ifa_next
        }
        return result
    }

    private static func dotted(_ address: UnsafeMutablePointer<sockaddr>) -> String {
        address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
            withUnsafeBytes(of: $0.pointee.sin_addr.s_addr) { $0.map(String.init).joined(separator: ".") }
        }
    }

    /// The default route's gateway through the Wi-Fi, not cellular's.
    private static func wifiGateway() -> String? {
        let index = Int(if_nametoindex(wifiInterfaceName))
        guard index != 0, let dump = ipv4GatewayRouteDump(),
            let route = defaultGatewayIPv4(routeDump: dump, onInterface: index)
        else { return nil }
        return route.gateway.map(String.init).joined(separator: ".")
    }

    private static func dnsServers() -> [String] {
        var out = [(CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar)](
            repeating: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0), count: 8)
        let found = amule_lan_dns_servers_ipv4(&out, Int32(out.count))
        guard found > 0 else { return [] }
        return out.prefix(Int(found)).map { entry in
            withUnsafeBytes(of: entry) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
        }
    }

    // --- Identity ------------------------------------------------------------------------

    /// Off the main thread: the identity, made the first time.
    func prepareIdentity() -> AmuleLanIdentity? {
        queue.sync {
            if identity == nil { identity = AmuleLanIdentity.loadOrCreate() }
            return identity
        }
    }

    // --- Listening -------------------------------------------------------------------------

    /// Listens on [address] — the Wi-Fi's, never the wildcard — or keeps the
    /// listener already there, and adds or removes its Bonjour record.
    func open(
        address: String, port: Int, serviceType: String, relayPort: Int, relaySecret: String, advertise: Bool,
        completion: @escaping (NativeLanFrontOpen) -> Void
    ) {
        // Read here, on main, where the facts live: Dart may ask to open
        // after the app went to the background and before it heard so, and
        // a listener opened then is one iOS suspends with its sockets.
        let held = lanFrontHeld(inBackground: inBackground, keepAlivePlaying: keepAlivePlaying())
        queue.async {
            guard held else {
                self.closeOnQueue()
                return completion(.bindFailed)
            }
            let key = "\(address) \(port) \(relayPort) \(relaySecret)"
            if self.openKey == key, self.listener?.state == .ready {
                self.advertise(advertise ? serviceType : nil, port: port)
                return completion(.listening)
            }
            self.closeOnQueue()
            // The Wi-Fi's address and no other, whatever the caller says:
            // anything else could be cellular's or a VPN's.
            guard wifiIpv4Of(Self.interfaceAddresses())?.address == address else {
                return completion(.bindFailed)
            }
            if self.identity == nil { self.identity = AmuleLanIdentity.loadOrCreate() }
            guard let identity = self.identity, let parameters = Self.parameters(identity, address, port),
                let listener = try? NWListener(using: parameters)
            else { return completion(.bindFailed) }
            var answered = false
            // Once, and only while this listener is still the current one: a
            // late timeout must not close the one a newer call opened.
            let answer = { [weak listener] (result: NativeLanFrontOpen) in
                guard !answered, let listener, self.listener === listener else { return }
                answered = true
                if result == .listening {
                    self.advertise(advertise ? serviceType : nil, port: port)
                } else {
                    self.closeOnQueue()
                }
                engineLog.info("Home sharing front: \(result == .listening ? "listening" : "not listening", privacy: .public)")
                completion(result)
            }
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                guard let self, let listener, self.listener === listener else { return }
                switch state {
                case .ready: answer(.listening)
                case .failed:
                    if answered {
                        // A Wi-Fi gone: Dart learns it from the facts, and
                        // reopens if it should.
                        self.closeOnQueue()
                    } else {
                        answer(.bindFailed)
                    }
                default: break
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                self?.accept(connection, relayPort: relayPort, relaySecret: relaySecret)
            }
            self.listener = listener
            self.openKey = key
            listener.start(queue: self.queue)
            self.queue.asyncAfter(deadline: .now() + Self.openSeconds) { answer(.bindFailed) }
        }
    }

    func close() {
        queue.async { self.closeOnQueue() }
    }

    private func closeOnQueue() {
        // The record before the port: whoever found it afterwards would look
        // for a closed server.
        advertise(nil, port: 0)
        listener?.cancel()
        listener = nil
        openKey = nil
        for relay in relays.values { relay.cancel() }
        relays = [:]
        let pending = handshaking.values.map(\.connection)
        handshaking = [:]
        for connection in pending { connection.cancel() }
    }

    /// TLS 1.3 as both minimum and maximum, the Wi-Fi alone, on [address]'s
    /// port: never the wildcard.
    private static func parameters(_ identity: AmuleLanIdentity, _ address: String, _ port: Int) -> NWParameters? {
        guard let localPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)), port > 0,
            let secIdentity = sec_identity_create(identity.identity)
        else { return nil }
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_local_identity(tls.securityProtocolOptions, secIdentity)
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv13)
        sec_protocol_options_set_max_tls_protocol_version(tls.securityProtocolOptions, .TLSv13)
        let tcp = NWProtocolTCP.Options()
        tcp.enableKeepalive = true
        let parameters = NWParameters(tls: tls, tcp: tcp)
        parameters.requiredInterfaceType = .wifi
        parameters.requiredLocalEndpoint = .hostPort(host: NWEndpoint.Host(address), port: localPort)
        parameters.allowLocalEndpointReuse = true
        return parameters
    }

    // --- Bonjour (protocol §11) ----------------------------------------------------------

    /// A random name at every registration, and only the versions in the TXT:
    /// nothing that says whose phone it is. On the Wi-Fi interface alone.
    /// Through mDNSResponder, which needs no multicast entitlement.
    private func advertise(_ serviceType: String?, port: Int) {
        guard let serviceType else {
            if let record { DNSServiceRefDeallocate(record) }
            record = nil
            return
        }
        guard record == nil else { return }
        var name = [UInt8](repeating: 0, count: 4)
        _ = SecRandomCopyBytes(kSecRandomDefault, name.count, &name)
        let txt: [UInt8] = [3] + Array("v=1".utf8)
        var ref: DNSServiceRef?
        let status = DNSServiceRegister(
            &ref, 0, if_nametoindex(wifiInterfaceName), name.map { String(format: "%02x", $0) }.joined(),
            serviceType, nil, nil, UInt16(clamping: port).bigEndian, UInt16(txt.count), txt, nil, nil)
        guard status == kDNSServiceErr_NoError, let ref else {
            engineLog.error("Home sharing: Bonjour record refused (\(status))")
            return
        }
        DNSServiceSetDispatchQueue(ref, queue)
        record = ref
    }

    // --- Connections -----------------------------------------------------------------------

    private func accept(_ connection: NWConnection, relayPort: Int, relaySecret: String) {
        // A host that opens handshakes and never ends them would hold every
        // slot: the Dart server's limits start only once it is relayed.
        guard case .hostPort(let host, _) = connection.endpoint, case .ipv4(let address) = host else {
            return connection.cancel()
        }
        let peer = address.rawValue.map(String.init).joined(separator: ".")
        guard
            lanAdmitsHandshake(
                total: handshaking.count, fromPeer: handshaking.values.filter { $0.peer == peer }.count)
        else { return connection.cancel() }
        let id = ObjectIdentifier(connection)
        handshaking[id] = (connection, peer)
        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                // Gone from the list: the listener was closed meanwhile, and
                // nothing is relayed after a close.
                guard self.handshaking.removeValue(forKey: id) != nil else { return connection.cancel() }
                let relay = LanRelay(
                    outer: connection, relayPort: relayPort,
                    preamble: lanRelayPreamble(secret: relaySecret, peer: peer),
                    queue: self.queue
                ) { [weak self] in self?.relays[id] = nil }
                self.relays[id] = relay
                relay.start()
            case .failed, .cancelled:
                self.handshaking[id] = nil
                self.relays[id]?.cancel()
                self.relays[id] = nil
            default: break
            }
        }
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + Self.handshakeSeconds) {
            if self.handshaking.removeValue(forKey: id) != nil { connection.cancel() }
        }
    }
}

/// One relayed connection: the TLS one from the LAN and a plain one to the
/// Dart server on the loopback, after the first line with the secret and the
/// peer ([lanRelayPreamble]). Bytes go both ways with backpressure — the next
/// read only after the last write was taken — so a stalled client stalls the
/// Dart server's writes, which is how it sees a stall (protocol §10).
private final class LanRelay {
    private let outer: NWConnection
    private let inner: NWConnection
    private let preamble: [UInt8]
    private let queue: DispatchQueue
    private let onEnd: () -> Void
    private var ended = false

    private static let chunk = 64 * 1024

    init(outer: NWConnection, relayPort: Int, preamble: [UInt8], queue: DispatchQueue, onEnd: @escaping () -> Void) {
        self.outer = outer
        self.preamble = preamble
        self.queue = queue
        self.onEnd = onEnd
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback
        inner = NWConnection(
            host: NWEndpoint.Host(engineLoopbackHost), port: NWEndpoint.Port(rawValue: UInt16(clamping: relayPort))!,
            using: parameters)
    }

    func start() {
        inner.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.inner.send(
                    content: Data(self.preamble),
                    completion: .contentProcessed { error in
                        guard error == nil else { return self.cancel() }
                        // The client's side: its end half-closes the server's,
                        // which still answers what it read.
                        self.pump(from: self.outer, to: self.inner, toClient: false)
                        // The server's side: its end is the response's.
                        self.pump(from: self.inner, to: self.outer, toClient: true)
                    })
            case .failed:
                // Once relaying, the pumps see the failure themselves, after
                // the bytes already read went out: ending here would cut the
                // send in flight to the client (a stream lost its last
                // 8–58 KB, 2026-12-06).
                if !self.relaying { self.cancel() }
            case .cancelled: self.cancel()
            default: break
            }
        }
        inner.start(queue: queue)
    }

    private var relaying = false
    private var clientDone = false
    private var serverDone = false

    private static let lingerSeconds = 10.0

    private func pump(from source: NWConnection, to target: NWConnection, toClient: Bool) {
        relaying = true
        source.receive(minimumIncompleteLength: 1, maximumLength: Self.chunk) { [weak self] data, _, isComplete, error in
            guard let self, !self.ended else { return }
            let finish = {
                // What was read is delivered first, then the other side's
                // end. Not a cancel: the client reads the response to its
                // end and closes, and only then does the relay end — a
                // cancel right after the last send dropped the bytes still
                // on their way.
                target.send(
                    content: nil, contentContext: .finalMessage, isComplete: true,
                    completion: .contentProcessed { _ in self.directionEnded(toClient: toClient) })
            }
            if let data, !data.isEmpty {
                target.send(
                    content: data,
                    completion: .contentProcessed { sendError in
                        if sendError != nil { return self.cancel() }
                        if isComplete || error != nil {
                            finish()
                        } else {
                            self.pump(from: source, to: target, toClient: toClient)
                        }
                    })
            } else if isComplete || error != nil {
                finish()
            } else {
                self.pump(from: source, to: target, toClient: toClient)
            }
        }
    }

    // Both directions ended: the relay is done. The response alone ended: a
    // client that never closes is let go after [lingerSeconds].
    private func directionEnded(toClient: Bool) {
        if toClient { serverDone = true } else { clientDone = true }
        if serverDone && clientDone { return cancel() }
        if toClient {
            queue.asyncAfter(deadline: .now() + Self.lingerSeconds) { [weak self] in self?.cancel() }
        }
    }

    func cancel() {
        guard !ended else { return }
        ended = true
        outer.cancel()
        inner.cancel()
        onEnd()
    }
}
