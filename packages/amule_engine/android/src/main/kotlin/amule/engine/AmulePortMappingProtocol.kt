package amule.engine

import java.io.ByteArrayOutputStream
import java.io.IOException
import java.net.Inet4Address
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.Socket
import java.net.SocketTimeoutException
import java.net.URI
import java.nio.ByteBuffer

/*
 * The port mapping's decisions: no Android type, no log. Their caller is
 * AmulePortMapper, which only does I/O: everything here is tested on the host, without a router.
 */

internal enum class Transport(val natPmpOpcode: Int, val pcpProtocol: Int, val upnpName: String) {
    UDP(natPmpOpcode = 1, pcpProtocol = 17, upnpName = "UDP"),
    TCP(natPmpOpcode = 2, pcpProtocol = 6, upnpName = "TCP"),
}

internal data class MappedPort(val transport: Transport, val port: Int)

/**
 * The ports to open: eD2k/Kad's TCP and UDP, and the servers' UDP, which amule.conf does not
 * name: amuled derives it from the TCP one, plus 3. Opening only the two configured ones would
 * leave the servers' UDP replies shut out.
 */
internal fun mappedPortsOf(tcpPort: Int, udpPort: Int): List<MappedPort> = listOf(
    MappedPort(Transport.TCP, tcpPort),
    MappedPort(Transport.UDP, udpPort),
    MappedPort(Transport.UDP, tcpPort + 3),
)

internal data class MappingEndpoints(val localIp: Inet4Address, val gatewayIp: Inet4Address) {
    // The key is the pair: the same router with a new local IP (DHCP renewal)
    // leaves the old mapping pointing at the wrong address.
    val key: String get() = "${localIp.hostAddress}|${gatewayIp.hostAddress}"
}

/**
 * [defaultGateways] are the gateways of the default routes only. An IPv6 route or the
 * `0.0.0.0` of an on-link route (typical on mobile data) do not point to an IPv4 router
 * to ask: eD2k and Kad are IPv4 only, so in those cases there is nothing to map.
 */
internal fun chooseEndpoints(
    addresses: List<InetAddress>,
    defaultGateways: List<InetAddress?>,
): MappingEndpoints? {
    val localIp = addresses
        .filterIsInstance<Inet4Address>()
        .firstOrNull { !it.isLoopbackAddress && !it.isLinkLocalAddress && !it.isAnyLocalAddress }
        ?: return null
    val gatewayIp = defaultGateways
        .filterIsInstance<Inet4Address>()
        .firstOrNull { !it.isLoopbackAddress && !it.isAnyLocalAddress }
        ?: return null
    return MappingEndpoints(localIp, gatewayIp)
}

internal fun shouldRemap(lastKey: String?, newKey: String?): Boolean =
    newKey != null && newKey != lastKey

/**
 * The network the last mapping was requested for, with a counter of the requests.
 * The removal, queued behind other work, forgets the network only if nobody requested it
 * after the removal: a resume requesting the mapping between queuing and execution
 * saw its key cleared, and the next network callback mapped a second
 * time. The counter and not the key: the same network requested again is a new request.
 */
internal data class RequestedNetwork(val key: String? = null, val generation: Long = 0) {
    fun requesting(newKey: String?) = RequestedNetwork(newKey, generation + 1)

    fun afterRemovalSubmittedAt(submitted: RequestedNetwork): RequestedNetwork =
        if (generation == submitted.generation) copy(key = null) else this
}

/**
 * One port at a time, one attempt each. At stop and suspension
 * ([stopWhenGatewayGone]) it stops at the first port with no answer: the gateway is gone
 * (its network was left) and the other ports would cost a timeout each, on the
 * queue where the resume's mapping waits. A refusal (HTTP not 2xx) applies to that
 * port and it moves on to the next. The lease-0 cleanup during mapping instead tries
 * them all: a passing timeout would leave the others open forever.
 *
 * @param remove true if the gateway answered, with any status: see [gatewayAnswered]
 */
internal fun removePortsOneByOne(
    ports: List<MappedPort>,
    stopWhenGatewayGone: Boolean,
    remove: (MappedPort) -> Boolean,
) {
    for (port in ports) {
        if (!remove(port) && stopWhenGatewayGone) return
    }
}

/**
 * Only a transport error (connection, timeout, no route) says the gateway did not
 * answer. A reply that arrived but cannot be read is still an answer.
 */
internal fun gatewayAnswered(error: Exception): Boolean =
    error is UnreadableHttpReplyException || error !is IOException

/** The gateway answered, but not in HTTP: not a transport error, see [gatewayAnswered]. */
internal class UnreadableHttpReplyException(message: String) : IOException(message)

/**
 * @param shortestLease the shortest lease granted, or null if at least one port stayed closed
 * @param granted the ports the gateway opened, even when not all of them: see [mapAllPorts]
 * @param permanentGrants those among [granted] granted with lease 0, which never expire
 */
internal data class PortsMapping(
    val shortestLease: Int?,
    val granted: List<MappedPort>,
    val permanentGrants: List<MappedPort>,
)

/**
 * All the ports or none: with only one of the three open the mapper declared
 * success and did not try the next protocol, and Kad stayed firewalled.
 * It stops at the first refused port, so a silent router costs a single timeout.
 *
 * The ports already granted before the refused one come back in [PortsMapping.granted]; those with
 * lease 0 (UPnP, after a 725) in [PortsMapping.permanentGrants] too: they would never expire,
 * so the caller removes them. The others expire on their own.
 */
internal fun mapAllPorts(ports: List<MappedPort>, mapPort: (MappedPort) -> Int?): PortsMapping {
    var shortestLease = Int.MAX_VALUE
    val granted = mutableListOf<MappedPort>()
    val permanentGrants = mutableListOf<MappedPort>()
    for (port in ports) {
        val lease = mapPort(port) ?: return PortsMapping(null, granted, permanentGrants)
        granted += port
        if (lease == 0) permanentGrants += port
        shortestLease = minOf(shortestLease, lease)
    }
    return PortsMapping(shortestLease, granted, permanentGrants)
}

private const val RENEWAL_AFTER_FAILURE_SECONDS = 600L
private const val MINIMUM_RENEWAL_SECONDS = 60L
private const val PERMANENT_LEASE_RENEWAL_SECONDS = 3600L

/**
 * About half the lease, of the lease actually granted: a gateway may shorten it. After a
 * failure it retries sooner, otherwise a single hiccup would let the mapping expire.
 * Lease 0 (UPnP, permanent) is reaffirmed all the same: the router may have rebooted.
 */
internal fun renewalDelaySeconds(grantedLeaseSeconds: Int?): Long = when {
    grantedLeaseSeconds == null -> RENEWAL_AFTER_FAILURE_SECONDS
    grantedLeaseSeconds == 0 -> PERMANENT_LEASE_RENEWAL_SECONDS
    else -> (grantedLeaseSeconds / 2L).coerceAtLeast(MINIMUM_RENEWAL_SECONDS)
}

// --- NAT-PMP (RFC 6886) and PCP (RFC 6887) -------------------------------------------

internal data class GatewayReply(
    val resultCode: Int,
    val externalPort: Int,
    val leaseSeconds: Int,
) {
    /**
     * The external port must be read: the gateway may assign another one, and amuled
     * announces the configured one, so a different port is of no use to anyone.
     */
    fun grantedLeaseFor(port: Int): Int? =
        leaseSeconds.takeIf { resultCode == 0 && externalPort == port && it > 0 }
}

internal fun buildNatPmpRequest(mapped: MappedPort, leaseSeconds: Int): ByteArray =
    ByteBuffer.allocate(12).apply {
        put(0) // version 0
        put(mapped.transport.natPmpOpcode.toByte())
        putShort(0) // reserved
        putShort(mapped.port.toShort()) // internal port
        putShort(mapped.port.toShort()) // suggested external port
        putInt(leaseSeconds)
    }.array()

/** @return null if the packet is not the reply to this request. */
internal fun parseNatPmpReply(bytes: ByteArray, length: Int, mapped: MappedPort): GatewayReply? {
    if (length < 16) return null
    val buffer = ByteBuffer.wrap(bytes, 0, length)
    val version = buffer.get().toInt() and 0xFF
    val opcode = buffer.get().toInt() and 0xFF
    val resultCode = buffer.short.toInt() and 0xFFFF
    buffer.int // seconds since the gateway started
    val internalPort = buffer.short.toInt() and 0xFFFF
    val externalPort = buffer.short.toInt() and 0xFFFF
    val lease = buffer.int
    if (version != 0 || opcode != 128 + mapped.transport.natPmpOpcode) return null
    if (internalPort != mapped.port) return null
    return GatewayReply(resultCode, externalPort, lease)
}

/**
 * The MAP nonce (RFC 6887 §11.1): the per-install random [seedHex] (8 bytes, from
 * [AmuleSecrets.pcpNonceSeed]) followed by the port. Random, as the RFC asks, so that two
 * installs never share it; stable across restarts on purpose, because a PCP server renews or
 * deletes a mapping only for the nonce that created it, and a mapping made before a restart
 * must still be ours to refresh or remove.
 */
internal fun pcpNonce(seedHex: String, port: Int): ByteArray {
    require(seedHex.length == PCP_NONCE_SEED_BYTES * 2) { "PCP nonce seed of the wrong length" }
    return ByteBuffer.allocate(12).apply {
        for (i in seedHex.indices step 2) put(seedHex.substring(i, i + 2).toInt(16).toByte())
        putInt(port)
    }.array()
}

internal fun buildPcpRequest(
    localIp: ByteArray,
    mapped: MappedPort,
    leaseSeconds: Int,
    nonceSeed: String,
): ByteArray =
    ByteBuffer.allocate(60).apply {
        put(2) // PCP version
        put(1) // opcode MAP
        putShort(0) // reserved
        putInt(leaseSeconds)
        // Client address: IPv4-mapped IPv6 (16 bytes)
        put(ByteArray(10))
        putShort(0xFFFF.toShort())
        put(localIp)
        // MAP payload (36 bytes): nonce, protocol, reserved, ports, suggested external IP
        put(pcpNonce(nonceSeed, mapped.port))
        put(mapped.transport.pcpProtocol.toByte())
        put(ByteArray(3))
        putShort(mapped.port.toShort())
        putShort(mapped.port.toShort())
        put(ByteArray(10))
        putShort(0xFFFF.toShort())
        put(ByteArray(4))
    }.array()

/** @return null if the packet is not the reply to this request. */
internal fun parsePcpReply(bytes: ByteArray, length: Int, mapped: MappedPort, nonceSeed: String): GatewayReply? {
    if (length < 24) return null
    val version = bytes[0].toInt() and 0xFF
    val opcode = bytes[1].toInt() and 0xFF
    val resultCode = bytes[3].toInt() and 0xFF
    if (version != 2 || opcode != 0x81) return null
    // An error reply may stop at the header: the code must be returned all the same.
    if (resultCode != 0) return GatewayReply(resultCode, externalPort = 0, leaseSeconds = 0)
    if (length < 60) return null
    val buffer = ByteBuffer.wrap(bytes, 0, length)
    val lease = buffer.getInt(4)
    val nonceMatches = bytes.copyOfRange(24, 36).contentEquals(pcpNonce(nonceSeed, mapped.port))
    val protocol = bytes[36].toInt() and 0xFF
    val internalPort = buffer.getShort(40).toInt() and 0xFFFF
    val externalPort = buffer.getShort(42).toInt() and 0xFFFF
    if (!nonceMatches || protocol != mapped.transport.pcpProtocol || internalPort != mapped.port) {
        return null
    }
    return GatewayReply(resultCode, externalPort, lease)
}

// --- UPnP IGD ------------------------------------------------------------------------

private val SSDP_LOCATION = Regex("""(?im)^location:\s*(\S+)\s*$""")
private val IGD_SERVICE = Regex(
    """<service>.*?<serviceType>(urn:schemas-upnp-org:service:WAN(?:IP|PPP)Connection:[12])</serviceType>.*?<controlURL>([^<]+)</controlURL>.*?</service>""",
    setOf(RegexOption.DOT_MATCHES_ALL, RegexOption.IGNORE_CASE),
)
private val SOAP_ERROR_CODE = Regex("""<(?:\w+:)?errorCode>\s*(\d+)\s*</(?:\w+:)?errorCode>""")
private val MAPPING_DESCRIPTION =
    Regex("""<NewPortMappingDescription>([^<]*)</NewPortMappingDescription>""")
private val MAPPING_INTERNAL_CLIENT =
    Regex("""<NewInternalClient>\s*([^<\s]*)\s*</NewInternalClient>""")

internal const val SOAP_FAULT_ONLY_PERMANENT_LEASES = 725
internal const val SOAP_FAULT_CONFLICT = 718

private fun isHttpUrlOnHost(url: String, host: String): Boolean = try {
    val uri = URI(url)
    uri.scheme.equals("http", ignoreCase = true) && uri.host == host
} catch (_: Exception) {
    false
}

/**
 * The first SSDP answer is not necessarily the router: TVs, NASes and repeaters
 * answer too. Only one speaking from the gateway and pointing at itself counts, otherwise
 * another host on the local network would decide where we send our requests.
 */
internal fun parseSsdpLocation(response: String, sourceIp: String, gatewayIp: String): String? {
    if (sourceIp != gatewayIp) return null
    val location = SSDP_LOCATION.find(response)?.groupValues?.get(1) ?: return null
    return location.takeIf { isHttpUrlOnHost(it, gatewayIp) }
}

internal data class IgdService(val controlUrl: String, val serviceType: String)

/**
 * Every WAN service, in order: a router may expose both WANIP and WANPPP and
 * refuse the mapping on the one that is not connected.
 */
internal fun parseIgdServices(xml: String, locationUrl: String, gatewayIp: String): List<IgdService> =
    IGD_SERVICE.findAll(xml).mapNotNull { match ->
        val resolved = try {
            URI(locationUrl).resolve(match.groupValues[2].trim()).toString()
        } catch (_: IllegalArgumentException) {
            return@mapNotNull null
        }
        IgdService(resolved, match.groupValues[1].trim()).takeIf { isHttpUrlOnHost(resolved, gatewayIp) }
    }.toList()

/** @return the lease of the first service that opens every port; the others are not touched. */
internal fun <S> firstGrantedLease(services: List<S>, mapOnService: (S) -> Int?): Int? =
    services.firstNotNullOfOrNull(mapOnService)

internal fun soapEnvelope(serviceType: String, action: String, arguments: String): String =
    """
    <?xml version="1.0"?>
    <s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">
      <s:Body>
        <u:$action xmlns:u="$serviceType">
          $arguments
        </u:$action>
      </s:Body>
    </s:Envelope>
    """.trimIndent()

/** @param description the start of the description, chosen by the app: see [isOurPortMapping]. */
internal fun addPortMappingArguments(
    mapped: MappedPort,
    internalClient: String,
    lease: Int,
    description: String,
): String =
    portMappingKeyArguments(mapped) +
        "<NewInternalPort>${mapped.port}</NewInternalPort>" +
        "<NewInternalClient>$internalClient</NewInternalClient>" +
        "<NewEnabled>1</NewEnabled>" +
        "<NewPortMappingDescription>${xmlEscaped(description)} " +
        "${mapped.transport.upnpName} ${mapped.port}</NewPortMappingDescription>" +
        "<NewLeaseDuration>$lease</NewLeaseDuration>"

/**
 * The app chooses the description, and an `&` or a `<` in it broke the XML of the
 * SOAP request: the router refused it and the port stayed closed.
 */
internal fun xmlEscaped(text: String): String = buildString {
    for (char in text) {
        when (char) {
            '&' -> append("&amp;")
            '<' -> append("&lt;")
            '>' -> append("&gt;")
            '"' -> append("&quot;")
            '\'' -> append("&apos;")
            else -> append(char)
        }
    }
}

internal fun portMappingKeyArguments(mapped: MappedPort): String =
    "<NewRemoteHost></NewRemoteHost>" +
        "<NewExternalPort>${mapped.port}</NewExternalPort>" +
        "<NewProtocol>${mapped.transport.upnpName}</NewProtocol>"

internal fun parseSoapFaultCode(body: String): Int? =
    SOAP_ERROR_CODE.find(body)?.groupValues?.get(1)?.toIntOrNull()

/**
 * A 718 only says the port is taken, and the owner must be recognised by
 * description and client together. The description alone is not enough: it is the same on every
 * phone with this app, and two phones on the same LAN would delete each other's
 * mapping. The price: the mapping of our old IP after a DHCP renewal
 * is not recognised and stays until its lease expires.
 */
internal fun isOurPortMapping(
    getSpecificEntryResponse: String,
    ourInternalClient: String,
    ourDescription: String,
): Boolean {
    val description = MAPPING_DESCRIPTION.find(getSpecificEntryResponse)?.groupValues?.get(1)
    val client = MAPPING_INTERNAL_CLIENT.find(getSpecificEntryResponse)?.groupValues?.get(1)
    // With the space [addPortMappingArguments] writes after the description: without it,
    // another app whose name starts like ours would pass for us.
    // The router sends it back as it received it, that is escaped: compare in that form.
    return description?.startsWith("${xmlEscaped(ourDescription)} ") == true && client == ourInternalClient
}

/**
 * Three attempts cover the worst case: 725 (permanent leases only), then 718
 * (conflict with an old mapping of ours), then the successful insertion.
 *
 * @param addMapping returns null on success, otherwise the fault code (or -1)
 * @return the lease granted, or null if the mapping was not obtained
 */
internal fun addMappingWithRecovery(
    initialLease: Int,
    addMapping: (leaseSeconds: Int) -> Int?,
    removeOurStaleMapping: () -> Boolean,
): Int? {
    var lease = initialLease
    var removedStale = false
    repeat(3) {
        val fault = addMapping(lease) ?: return lease
        when (fault) {
            SOAP_FAULT_ONLY_PERMANENT_LEASES -> {
                if (lease == 0) return null
                lease = 0
            }
            SOAP_FAULT_CONFLICT -> {
                if (removedStale || !removeOurStaleMapping()) return null
                removedStale = true
            }
            else -> return null
        }
    }
    return null
}

// --- Minimal HTTP over a socket ------------------------------------------------------

/** @param retryAfter the `Retry-After` header as sent, read only by [loginBlockedUntilMs] */
internal data class HttpReply(val status: Int, val body: String, val retryAfter: String? = null)

private const val MAX_HTTP_RESPONSE_BYTES = 256 * 1024

/**
 * targetSdk 36 forbids cleartext to HttpURLConnection, and the only exemption
 * (`networkSecurityConfig`) cannot be limited to private IPs: it would open the whole
 * app just to talk to the router. The ban applies to the HTTP stacks, not to
 * sockets: these few lines are enough for an IGD and the rest of the app stays as it is.
 * Callers limit it to hosts already verified equal to the gateway, to amuleapi on the loopback
 * (the bandwidth during a stream, [AmuleLanUpload]) and to the client of a pairing confirmed
 * by the person (the announce, [AmuleLanSharing]).
 */
internal fun rawHttpExchange(
    url: String,
    method: String,
    extraHeaders: Map<String, String> = emptyMap(),
    body: String = "",
    connectTimeoutMs: Int = 1500,
    readTimeoutMs: Int = 1500,
    totalDeadlineMs: Long = 4000L,
): HttpReply {
    val uri = URI(url)
    val port = if (uri.port > 0) uri.port else 80
    val path = uri.rawPath.orEmpty().ifEmpty { "/" } +
        (uri.rawQuery?.let { "?$it" } ?: "")
    val payload = body.toByteArray(Charsets.UTF_8)
    val head = buildString {
        append("$method $path HTTP/1.1\r\n")
        append("Host: ${uri.host}:$port\r\n")
        append("Connection: close\r\n")
        for ((name, value) in extraHeaders) append("$name: $value\r\n")
        if (method == "POST" || method == "PATCH") append("Content-Length: ${payload.size}\r\n")
        append("\r\n")
    }.toByteArray(Charsets.ISO_8859_1)

    val deadline = System.nanoTime() + totalDeadlineMs * 1_000_000L
    Socket().use { socket ->
        socket.connect(InetSocketAddress(uri.host, port), connectTimeoutMs)
        socket.soTimeout = readTimeoutMs
        // In a single write: some routers read only one TCP segment.
        socket.getOutputStream().apply {
            write(head + payload)
            flush()
        }
        val received = ByteArrayOutputStream()
        val chunk = ByteArray(4096)
        val input = socket.getInputStream()
        try {
            while (System.nanoTime() < deadline && received.size() < MAX_HTTP_RESPONSE_BYTES) {
                val read = input.read(chunk)
                if (read < 0) break
                received.write(chunk, 0, read)
            }
        } catch (e: SocketTimeoutException) {
            // A router ignoring `Connection: close` keeps the connection open: what arrived counts.
            if (received.size() == 0) throw e
        }
        return parseHttpReply(received.toByteArray())
            ?: throw UnreadableHttpReplyException("Invalid HTTP reply from ${uri.host}")
    }
}

internal fun parseHttpReply(raw: ByteArray): HttpReply? {
    val text = String(raw, Charsets.ISO_8859_1)
    val separator = text.indexOf("\r\n\r\n")
    if (separator < 0) return null
    val lines = text.substring(0, separator).split("\r\n")
    val status = Regex("""^HTTP/\d(?:\.\d)? (\d{3})""").find(lines.first())
        ?.groupValues?.get(1)?.toIntOrNull()
        ?: return null
    val headers = lines.drop(1).associate {
        it.substringBefore(':').trim().lowercase() to it.substringAfter(':', "").trim()
    }
    var body = raw.copyOfRange(separator + 4, raw.size)
    if (headers["transfer-encoding"]?.contains("chunked", ignoreCase = true) == true) {
        body = dechunk(body)
    } else {
        val declared = headers["content-length"]?.toIntOrNull()
        if (declared != null && declared in 0 until body.size) body = body.copyOf(declared)
    }
    return HttpReply(status, String(body, Charsets.UTF_8), headers["retry-after"])
}

/** Tolerates a truncated body: returns the chunks that arrived, whole or in part. */
internal fun dechunk(body: ByteArray): ByteArray {
    val out = ByteArrayOutputStream()
    var position = 0
    while (position < body.size) {
        var lineEnd = position
        while (lineEnd + 1 < body.size &&
            !(body[lineEnd] == '\r'.code.toByte() && body[lineEnd + 1] == '\n'.code.toByte())
        ) {
            lineEnd++
        }
        if (lineEnd + 1 >= body.size) break
        val sizeLine = String(body, position, lineEnd - position, Charsets.ISO_8859_1)
        val size = sizeLine.substringBefore(';').trim().toIntOrNull(16) ?: break
        if (size == 0) break
        val start = lineEnd + 2
        val end = minOf(start + size, body.size)
        out.write(body, start, end - start)
        position = end + 2
    }
    return out.toByteArray()
}
