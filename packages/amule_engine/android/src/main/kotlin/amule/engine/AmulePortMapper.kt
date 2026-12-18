package amule.engine

import android.content.Context
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.util.Log
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.Inet4Address
import java.net.InetAddress
import java.util.concurrent.Callable
import java.util.concurrent.Executors
import java.util.concurrent.Future

internal data class PortMappingOutcome(val method: String, val leaseSeconds: Int)

/**
 * Automatic, silent opening of the P2P ports (those of [EngineConfig], see
 * [mappedPortsOf]) through NAT-PMP (RFC 6886), PCP (RFC 6887) and UPnP IGDv1/v2.
 *
 * It does not use `getifaddrs()` (blocked by SELinux on Android 11+), but reads the local IP
 * and the gateway straight from [ConnectivityManager.getLinkProperties].
 *
 * Only the I/O is here: the decisions are in AmulePortMappingProtocol.kt.
 */
internal object AmulePortMapper {
    private const val TAG = "AmulePortMapper"
    private const val LEASE_SECONDS = 7200
    private const val GATEWAY_PORT = 5351
    private const val GATEWAY_REPLY_TIMEOUT_MS = 1000
    private const val SSDP_WAIT_MS = 1500L

    // Start, network change and renewal arrive from different threads: queued, never overlapping.
    private val mappingExecutor = Executors.newSingleThreadExecutor { runnable ->
        Thread(runnable, "amule-port-mapper").apply { isDaemon = true }
    }

    /** Receives the outcome of every mapping, whoever requested it: it is what drives the renewal. */
    @Volatile
    var outcomeListener: ((PortMappingOutcome?) -> Unit)? = null

    // Written under the lock: the removal compares it with the one from when it was queued.
    @Volatile
    private var requested = RequestedNetwork()

    val lastRequestedKey: String?
        get() = requested.key

    @Volatile
    private var debuggable = false

    /** The UPnP service that opened the ports, with the ports it opened: the stop closes them. */
    @Volatile
    private var activeUpnp: Pair<IgdService, List<MappedPort>>? = null

    private var latestMapping: Future<PortMappingOutcome?>? = null

    fun submitMapping(context: Context): Future<PortMappingOutcome?> {
        val appContext = context.applicationContext
        debuggable = appContext.isDebuggable()
        // At request time, not at execution: the network callback arriving right
        // after the start must already see that this network is being worked on.
        val key = currentEndpoints(appContext)?.key
        return synchronized(this) {
            requested = requested.requesting(key)
            mappingExecutor.submit(Callable { mapAndNotify(appContext) }).also { latestMapping = it }
        }
    }

    /** For the start: if a mapping is already queued, wait for that one instead of redoing it. */
    fun currentOrNewMapping(context: Context): Future<PortMappingOutcome?> =
        synchronized(this) { latestMapping?.takeUnless { it.isDone } } ?: submitMapping(context)

    fun forgetNetwork() {
        synchronized(this) { requested = requested.requesting(null) }
    }

    /**
     * Best effort, at every exit (see [removesPortMappings]): UPnP only, where a lease 0
     * would stay on the router forever. NAT-PMP and PCP always have a lease, and expire on their own.
     */
    fun submitMappingRemoval(): Future<*> = synchronized(this) {
        // A mapping already queued finishes before the removal, which deletes it: the next
        // start must not wait for that one, but ask for a new one.
        latestMapping = null
        val submitted = requested
        mappingExecutor.submit {
            synchronized(this@AmulePortMapper) { requested = requested.afterRemovalSubmittedAt(submitted) }
            val (service, ports) = activeUpnp ?: return@submit
            activeUpnp = null
            removeGrantedMappings(service, ports, stopWhenGatewayGone = true)
        }
    }

    private fun safe(value: String) = redactUnlessDebug(value, debuggable)

    private fun error(e: Exception) = describeErrorForLog(e, debuggable)

    private fun mapAndNotify(context: Context): PortMappingOutcome? {
        val outcome = mapPorts(context)
        outcomeListener?.invoke(outcome)
        return outcome
    }

    fun endpointsOf(props: LinkProperties): MappingEndpoints? = chooseEndpoints(
        addresses = props.linkAddresses.map { it.address },
        defaultGateways = props.routes.filter { it.isDefaultRoute }.map { it.gateway },
    )

    private fun mapPorts(context: Context): PortMappingOutcome? {
        return try {
            val endpoints = currentEndpoints(context)
            if (endpoints == null) {
                Log.i(TAG, "No IPv4 gateway on the active network: no port to map")
                return null
            }
            val (localIp, gatewayIp) = endpoints
            val config = AmuleEngineConfigStore.load(context)
            if (config == null) {
                Log.w(TAG, "No engine configuration: no port to map")
                return null
            }
            val ports = mappedPortsOf(config.tcpPort, config.udpPort)

            // Ports partially granted by NAT-PMP and PCP have a lease, and expire on their own.
            mapAllPorts(ports) { natPmpMapping(gatewayIp, it) }.shortestLease
                ?.let { return mapped("NAT-PMP", it) }
            val nonceSeed = AmuleSecretStore.loadOrCreate(context).pcpNonceSeed
            mapAllPorts(ports) { pcpMapping(localIp, gatewayIp, it, nonceSeed) }.shortestLease
                ?.let { return mapped("PCP", it) }
            upnpMapping(localIp, gatewayIp, ports, config.portMappingDescription)
                ?.let { return mapped("UPnP IGD", it) }

            Log.i(
                TAG,
                "Router ${safe(gatewayIp.toString())} without UPnP/NAT-PMP/PCP enabled: going on in transparent mode",
            )
            null
        } catch (e: Exception) {
            Log.w(TAG, "Automatic port mapping failed: ${error(e)}")
            null
        }
    }

    private fun mapped(method: String, leaseSeconds: Int): PortMappingOutcome {
        Log.i(TAG, "P2P ports opened automatically via $method (lease $leaseSeconds s)")
        return PortMappingOutcome(method, leaseSeconds)
    }

    private fun currentEndpoints(context: Context): MappingEndpoints? {
        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            ?: return null
        val network = cm.activeNetwork ?: return null
        val props = cm.getLinkProperties(network) ?: return null
        return endpointsOf(props)
    }

    private fun natPmpMapping(gateway: Inet4Address, mapped: MappedPort): Int? =
        gatewayExchange(
            protocolName = "NAT-PMP",
            gateway = gateway,
            mapped = mapped,
            request = buildNatPmpRequest(mapped, LEASE_SECONDS),
            parse = { bytes, length -> parseNatPmpReply(bytes, length, mapped) },
        )

    private fun pcpMapping(localIp: Inet4Address, gateway: Inet4Address, mapped: MappedPort, nonceSeed: String): Int? =
        gatewayExchange(
            protocolName = "PCP",
            gateway = gateway,
            mapped = mapped,
            request = buildPcpRequest(localIp.address, mapped, LEASE_SECONDS, nonceSeed),
            parse = { bytes, length -> parsePcpReply(bytes, length, mapped, nonceSeed) },
        )

    private fun gatewayExchange(
        protocolName: String,
        gateway: Inet4Address,
        mapped: MappedPort,
        request: ByteArray,
        parse: (ByteArray, Int) -> GatewayReply?,
    ): Int? {
        return try {
            DatagramSocket().use { socket ->
                // Connected socket: it discards packets that do not come from the gateway.
                socket.connect(gateway, GATEWAY_PORT)
                socket.soTimeout = GATEWAY_REPLY_TIMEOUT_MS
                socket.send(DatagramPacket(request, request.size))
                val buffer = ByteArray(1100)
                val packet = DatagramPacket(buffer, buffer.size)
                socket.receive(packet)
                val reply = parse(buffer, packet.length)
                val lease = reply?.grantedLeaseFor(mapped.port)
                if (lease == null) {
                    Log.i(TAG, "$protocolName refused ${describe(mapped)}: $reply")
                }
                lease
            }
        } catch (e: Exception) {
            Log.i(TAG, "$protocolName not available for ${describe(mapped)}: ${error(e)}")
            null
        }
    }

    private fun describe(mapped: MappedPort) = "${mapped.transport.upnpName} ${mapped.port}"

    private fun upnpMapping(
        localIp: Inet4Address,
        gateway: Inet4Address,
        ports: List<MappedPort>,
        description: String,
    ): Int? {
        val gatewayHost = gateway.hostAddress ?: return null
        val internalClient = localIp.hostAddress ?: return null
        val location = discoverUpnpLocation(gateway, gatewayHost) ?: return null
        val services = fetchIgdServices(location, gatewayHost)
        return firstGrantedLease(services) { service ->
            val mapping = mapAllPorts(ports) { mapped ->
                addMappingWithRecovery(
                    initialLease = LEASE_SECONDS,
                    addMapping = { lease -> soapAddPortMapping(service, mapped, internalClient, lease, description) },
                    removeOurStaleMapping = { removeOurStaleMapping(service, mapped, internalClient, description) },
                )
            }
            if (mapping.shortestLease == null) {
                // Lease 0 only: timed ones expire on their own, and on a renewal they are ports
                // just reconfirmed, which removing would close for no reason.
                removeGrantedMappings(service, mapping.permanentGrants, stopWhenGatewayGone = false)
                // The ports left open with a lease are removed by the stop, if nobody knows them already.
                val leased = mapping.granted - mapping.permanentGrants.toSet()
                if (activeUpnp == null && leased.isNotEmpty()) activeUpnp = service to leased
            } else {
                activeUpnp = service to ports
            }
            mapping.shortestLease
        }
    }

    /**
     * A service that opens two ports and refuses the third: with lease 0, after a 725, the two
     * would stay on the router forever. One port at a time: see [removePortsOneByOne].
     * Best effort, like the removal at stop.
     */
    private fun removeGrantedMappings(service: IgdService, granted: List<MappedPort>, stopWhenGatewayGone: Boolean) {
        removePortsOneByOne(granted, stopWhenGatewayGone) { mapped ->
            try {
                soapCall(service, "DeletePortMapping", portMappingKeyArguments(mapped))
                true
            } catch (e: Exception) {
                Log.i(TAG, "UPnP: removal of ${describe(mapped)} failed: ${error(e)}")
                gatewayAnswered(e)
            }
        }
    }

    private fun discoverUpnpLocation(gateway: Inet4Address, gatewayHost: String): String? {
        val searchTargets = listOf(
            "urn:schemas-upnp-org:service:WANIPConnection:1",
            "urn:schemas-upnp-org:service:WANIPConnection:2",
            "urn:schemas-upnp-org:service:WANPPPConnection:1",
        )
        return try {
            DatagramSocket().use { socket ->
                val multicast = InetAddress.getByName("239.255.255.250")
                for (st in searchTargets) {
                    val query = (
                        "M-SEARCH * HTTP/1.1\r\n" +
                            "HOST: 239.255.255.250:1900\r\n" +
                            "MAN: \"ssdp:discover\"\r\n" +
                            "MX: 1\r\n" +
                            "ST: $st\r\n\r\n"
                        ).toByteArray(Charsets.UTF_8)
                    socket.send(DatagramPacket(query, query.size, multicast, 1900))
                    socket.send(DatagramPacket(query, query.size, gateway, 1900))
                }
                val deadline = System.nanoTime() + SSDP_WAIT_MS * 1_000_000L
                while (true) {
                    val remainingMs = (deadline - System.nanoTime()) / 1_000_000L
                    if (remainingMs <= 0) break
                    socket.soTimeout = remainingMs.toInt()
                    val buffer = ByteArray(2048)
                    val packet = DatagramPacket(buffer, buffer.size)
                    socket.receive(packet)
                    val location = parseSsdpLocation(
                        response = String(buffer, 0, packet.length, Charsets.UTF_8),
                        sourceIp = packet.address.hostAddress.orEmpty(),
                        gatewayIp = gatewayHost,
                    )
                    if (location != null) return location
                }
                Log.i(TAG, "No SSDP answer from the gateway ${safe(gatewayHost)}")
                null
            }
        } catch (e: Exception) {
            Log.i(TAG, "UPnP: no SSDP answer from the gateway ${safe(gatewayHost)}: ${error(e)}")
            null
        }
    }

    private fun fetchIgdServices(locationUrl: String, gatewayHost: String): List<IgdService> {
        return try {
            val reply = rawHttpExchange(locationUrl, "GET")
            val services = parseIgdServices(reply.body, locationUrl, gatewayHost)
            if (services.isEmpty()) {
                Log.w(TAG, "UPnP: unusable IGD description (HTTP ${reply.status})")
            }
            services
        } catch (e: Exception) {
            Log.w(TAG, "UPnP: reading the IGD description failed: ${error(e)}")
            emptyList()
        }
    }

    /** @return null on success, otherwise the SOAP fault code (-1 if there is none). */
    private fun soapAddPortMapping(
        service: IgdService,
        mapped: MappedPort,
        internalClient: String,
        leaseSeconds: Int,
        description: String,
    ): Int? {
        return try {
            val reply = soapCall(
                service,
                "AddPortMapping",
                addPortMappingArguments(mapped, internalClient, leaseSeconds, description),
            )
            if (reply.status in 200..299) {
                null
            } else {
                val fault = parseSoapFaultCode(reply.body) ?: -1
                Log.w(
                    TAG,
                    "UPnP: AddPortMapping ${describe(mapped)} with lease $leaseSeconds " +
                        "failed: HTTP ${reply.status}, fault $fault",
                )
                fault
            }
        } catch (e: Exception) {
            Log.w(TAG, "UPnP: AddPortMapping ${describe(mapped)} failed: ${error(e)}")
            -1
        }
    }

    private fun removeOurStaleMapping(
        service: IgdService,
        mapped: MappedPort,
        internalClient: String,
        description: String,
    ): Boolean {
        return try {
            val keyArguments = portMappingKeyArguments(mapped)
            val entry = soapCall(service, "GetSpecificPortMappingEntry", keyArguments)
            if (entry.status !in 200..299 || !isOurPortMapping(entry.body, internalClient, description)) {
                Log.w(TAG, "UPnP: ${describe(mapped)} is taken by another device: leaving it")
                return false
            }
            val removal = soapCall(service, "DeletePortMapping", keyArguments)
            Log.i(TAG, "UPnP: removed the old mapping ${describe(mapped)}: HTTP ${removal.status}")
            removal.status in 200..299
        } catch (e: Exception) {
            Log.w(TAG, "UPnP: removal of the old mapping ${describe(mapped)} failed: ${error(e)}")
            false
        }
    }

    private fun soapCall(service: IgdService, action: String, arguments: String): HttpReply =
        rawHttpExchange(
            url = service.controlUrl,
            method = "POST",
            extraHeaders = mapOf(
                "Content-Type" to "text/xml; charset=\"utf-8\"",
                "SOAPAction" to "\"${service.serviceType}#$action\"",
            ),
            body = soapEnvelope(service.serviceType, action, arguments),
        )
}
