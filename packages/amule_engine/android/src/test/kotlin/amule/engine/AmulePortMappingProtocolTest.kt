package amule.engine

import java.net.ConnectException
import java.net.InetAddress
import java.net.NoRouteToHostException
import java.net.ServerSocket
import java.net.SocketTimeoutException
import java.nio.ByteBuffer
import kotlin.concurrent.thread
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AmulePortMappingProtocolTest {
    private val tcp4662 = MappedPort(Transport.TCP, 4662)
    private val udp4672 = MappedPort(Transport.UDP, 4672)
    private val udp4665 = MappedPort(Transport.UDP, 4665)
    private val allPorts = listOf(tcp4662, udp4672, udp4665)

    @Test
    fun `the configured ports are mapped, plus the server UDP port three above the TCP one`() {
        assertEquals(allPorts, mappedPortsOf(tcpPort = 4662, udpPort = 4672))
        assertEquals(
            listOf(MappedPort(Transport.TCP, 5000), MappedPort(Transport.UDP, 5010), MappedPort(Transport.UDP, 5003)),
            mappedPortsOf(tcpPort = 5000, udpPort = 5010),
        )
    }

    private fun ip(text: String) = InetAddress.getByName(text)

    // --- Endpoints and key ----------------------------------------------------------

    @Test
    fun `a default route gateway and an IPv4 address make the endpoints`() {
        val endpoints = chooseEndpoints(
            addresses = listOf(ip("fe80::1"), ip("192.168.1.20")),
            defaultGateways = listOf(ip("192.168.1.1")),
        )
        assertEquals("192.168.1.20|192.168.1.1", endpoints?.key)
    }

    @Test
    fun `an IPv6 default route is skipped for the IPv4 one`() {
        val endpoints = chooseEndpoints(
            addresses = listOf(ip("192.168.1.20")),
            defaultGateways = listOf(ip("fe80::1"), ip("192.168.1.1")),
        )
        assertEquals("192.168.1.1", endpoints?.gatewayIp?.hostAddress)
    }

    @Test
    fun `an on-link route with gateway 0_0_0_0 has no router to ask`() {
        assertNull(chooseEndpoints(listOf(ip("10.0.0.2")), listOf(ip("0.0.0.0"), null)))
    }

    @Test
    fun `an IPv6-only network has nothing to map`() {
        assertNull(chooseEndpoints(listOf(ip("2001:db8::2")), listOf(ip("fe80::1"))))
    }

    @Test
    fun `a link-local address is not our LAN address`() {
        assertNull(chooseEndpoints(listOf(ip("169.254.1.1")), listOf(ip("192.168.1.1"))))
    }

    @Test
    fun `same gateway with a new local address must remap`() {
        val before = chooseEndpoints(listOf(ip("192.168.1.20")), listOf(ip("192.168.1.1")))!!.key
        val after = chooseEndpoints(listOf(ip("192.168.1.21")), listOf(ip("192.168.1.1")))!!.key
        assertTrue(shouldRemap(before, after))
    }

    @Test
    fun `same pair does not remap, a null key never does, a cleared key does`() {
        assertFalse(shouldRemap("a|b", "a|b"))
        assertFalse(shouldRemap("a|b", null))
        assertTrue(shouldRemap(null, "a|b"))
    }

    // --- Removal and requested network ----------------------------------------------

    @Test
    fun `a removal forgets the network requested before it was submitted`() {
        val beforeRemoval = RequestedNetwork().requesting("a|b")
        val afterRemoval = beforeRemoval.afterRemovalSubmittedAt(submitted = beforeRemoval)
        assertNull(afterRemoval.key)
        assertTrue(shouldRemap(afterRemoval.key, "a|b"))
    }

    @Test
    fun `a mapping requested after the removal was submitted keeps its key when the removal runs`() {
        val submitted = RequestedNetwork().requesting("a|b").requesting(null) // suspendNow: forgetNetwork
        val resumed = submitted.requesting("a|b") // the resume requests the mapping
        val afterRemoval = resumed.afterRemovalSubmittedAt(submitted)
        assertEquals("a|b", afterRemoval.key)
        assertFalse(shouldRemap(afterRemoval.key, "a|b"))
    }

    @Test
    fun `the same network requested again after the removal was submitted is a new request`() {
        val submitted = RequestedNetwork().requesting("a|b") // user's stop, without forgetNetwork
        val afterRemoval = submitted.requesting("a|b").afterRemovalSubmittedAt(submitted)
        assertEquals("a|b", afterRemoval.key)
    }

    @Test
    fun `removal moves on after a refusal and stops when the gateway does not answer`() {
        // A refusal returns true on purpose: the gateway answered, just not for this
        // port, and the others must be removed anyway.
        val refusedFirst = mutableListOf<MappedPort>()
        removePortsOneByOne(allPorts, stopWhenGatewayGone = true) { refusedFirst += it; true }
        assertEquals(allPorts, refusedFirst)

        val gatewayGone = mutableListOf<MappedPort>()
        removePortsOneByOne(allPorts, stopWhenGatewayGone = true) { gatewayGone += it; it != tcp4662 }
        assertEquals(listOf(tcp4662), gatewayGone)
    }

    @Test
    fun `the lease-0 cleanup during mapping tries every port even after a timeout`() {
        val tried = mutableListOf<MappedPort>()
        removePortsOneByOne(allPorts, stopWhenGatewayGone = false) {
            tried += it
            gatewayAnswered(SocketTimeoutException())
        }
        assertEquals(allPorts, tried)
    }

    @Test
    fun `only a transport failure means the gateway did not answer`() {
        assertFalse(gatewayAnswered(SocketTimeoutException()))
        assertFalse(gatewayAnswered(ConnectException()))
        assertFalse(gatewayAnswered(NoRouteToHostException()))
        assertTrue(gatewayAnswered(UnreadableHttpReplyException("x")))
        assertTrue(gatewayAnswered(IllegalStateException()))

        val stopped = mutableListOf<MappedPort>()
        removePortsOneByOne(allPorts, stopWhenGatewayGone = true) {
            stopped += it
            gatewayAnswered(ConnectException())
        }
        assertEquals(listOf(tcp4662), stopped)
    }

    @Test
    fun `an unreadable reply is an answer, and the removal moves on`() {
        val port = serveOnce("not http at all") { }
        val error = try {
            rawHttpExchange(url = "http://127.0.0.1:$port/", method = "POST")
            null
        } catch (e: Exception) {
            e
        }
        assertTrue("$error", error is UnreadableHttpReplyException)

        val tried = mutableListOf<MappedPort>()
        removePortsOneByOne(allPorts, stopWhenGatewayGone = true) { tried += it; gatewayAnswered(error!!) }
        assertEquals(allPorts, tried)
    }

    // --- All three ports ------------------------------------------------------------

    @Test
    fun `one port out of three is not success`() {
        assertNull(mapAllPorts(allPorts) { if (it == udp4665) null else 7200 }.shortestLease)
        assertNull(mapAllPorts(allPorts) { if (it == tcp4662) 7200 else null }.shortestLease)
    }

    @Test
    fun `ports granted before a refusal are reported, so they can be removed`() {
        // On UPnP, after a 725, those two have lease 0: unless they are known they stay open forever.
        assertEquals(
            listOf(tcp4662, udp4672),
            mapAllPorts(allPorts) { if (it == udp4665) null else 0 }.granted,
        )
        assertEquals(emptyList<MappedPort>(), mapAllPorts(allPorts) { null }.granted)
    }

    @Test
    fun `only the ports granted with lease 0 are reported as permanent`() {
        // On a renewal with one port refused every granted one was removed: those just
        // reconfirmed at 7200 s too, which expire on their own.
        val mapping = mapAllPorts(allPorts) {
            when (it) {
                tcp4662 -> 7200
                udp4672 -> 0
                else -> null
            }
        }
        assertEquals(listOf(tcp4662, udp4672), mapping.granted)
        assertEquals(listOf(udp4672), mapping.permanentGrants)
        assertEquals(emptyList<MappedPort>(), mapAllPorts(allPorts) { 7200 }.permanentGrants)
    }

    @Test
    fun `all ports mapped report the shortest lease`() {
        val mapping = mapAllPorts(allPorts) { if (it == udp4672) 3600 else 7200 }
        assertEquals(3600, mapping.shortestLease)
        assertEquals(allPorts, mapping.granted)
    }

    @Test
    fun `a silent router costs a single timeout`() {
        val asked = mutableListOf<MappedPort>()
        mapAllPorts(allPorts) {
            asked += it
            null
        }
        assertEquals(listOf(tcp4662), asked)
    }

    // --- Renewal ---------------------------------------------------------------------

    @Test
    fun `renewal happens at half of the granted lease`() {
        assertEquals(3600L, renewalDelaySeconds(7200))
        assertEquals(600L, renewalDelaySeconds(1200))
    }

    @Test
    fun `a tiny lease does not spin and a permanent one is still reaffirmed`() {
        assertEquals(60L, renewalDelaySeconds(30))
        assertEquals(3600L, renewalDelaySeconds(0))
    }

    @Test
    fun `a failed mapping retries well before a lease would expire`() {
        assertTrue(renewalDelaySeconds(null) < 3600L)
    }

    // --- NAT-PMP ---------------------------------------------------------------------

    private fun natPmpReply(
        version: Int = 0,
        opcode: Int = 130,
        result: Int = 0,
        internalPort: Int = 4662,
        externalPort: Int = 4662,
        lease: Int = 7200,
    ): ByteArray = ByteBuffer.allocate(16).apply {
        put(version.toByte())
        put(opcode.toByte())
        putShort(result.toShort())
        putInt(1234)
        putShort(internalPort.toShort())
        putShort(externalPort.toShort())
        putInt(lease)
    }.array()

    @Test
    fun `NAT-PMP request carries protocol, ports and lease`() {
        val request = ByteBuffer.wrap(buildNatPmpRequest(tcp4662, 7200))
        assertEquals(0, request.get().toInt())
        assertEquals(2, request.get().toInt())
        assertEquals(0, request.short.toInt())
        assertEquals(4662, request.short.toInt())
        assertEquals(4662, request.short.toInt())
        assertEquals(7200, request.int)
    }

    @Test
    fun `NAT-PMP success on the same port grants the lease from the reply`() {
        val raw = natPmpReply(lease = 3600)
        assertEquals(3600, parseNatPmpReply(raw, raw.size, tcp4662)?.grantedLeaseFor(4662))
    }

    @Test
    fun `NAT-PMP assigning another external port is a failure`() {
        val raw = natPmpReply(externalPort = 51234)
        val reply = parseNatPmpReply(raw, raw.size, tcp4662)
        assertNotNull(reply)
        assertNull(reply!!.grantedLeaseFor(4662))
    }

    @Test
    fun `NAT-PMP error result is a failure`() {
        val raw = natPmpReply(result = 3)
        assertNull(parseNatPmpReply(raw, raw.size, tcp4662)?.grantedLeaseFor(4662))
    }

    @Test
    fun `NAT-PMP reply for another request is ignored`() {
        val other = natPmpReply(opcode = 129)
        assertNull(parseNatPmpReply(other, other.size, tcp4662))
        val otherPort = natPmpReply(internalPort = 4672)
        assertNull(parseNatPmpReply(otherPort, otherPort.size, tcp4662))
        val short = natPmpReply()
        assertNull(parseNatPmpReply(short, 12, tcp4662))
    }

    // --- PCP -------------------------------------------------------------------------

    private val nonceSeed = "0123456789abcdef"

    /** Starts from the real request: the nonce must come back the same. */
    private fun pcpReply(
        mapped: MappedPort,
        result: Int = 0,
        externalPort: Int = mapped.port,
        lease: Int = 7200,
    ): ByteArray {
        val raw = buildPcpRequest(byteArrayOf(192.toByte(), 168.toByte(), 1, 20), mapped, 7200, nonceSeed)
        val buffer = ByteBuffer.wrap(raw)
        buffer.put(1, 0x81.toByte())
        buffer.put(3, result.toByte())
        buffer.putInt(4, lease)
        buffer.putShort(42, externalPort.toShort())
        return raw
    }

    @Test
    fun `PCP success on the same port grants the lease`() {
        val raw = pcpReply(udp4672, lease = 1800)
        assertEquals(1800, parsePcpReply(raw, raw.size, udp4672, nonceSeed)?.grantedLeaseFor(4672))
    }

    @Test
    fun `PCP assigning another external port is a failure`() {
        val raw = pcpReply(udp4672, externalPort = 50000)
        assertNull(parsePcpReply(raw, raw.size, udp4672, nonceSeed)?.grantedLeaseFor(4672))
    }

    @Test
    fun `PCP short error reply keeps its code`() {
        val raw = pcpReply(tcp4662, result = 8).copyOf(24)
        assertEquals(8, parsePcpReply(raw, raw.size, tcp4662, nonceSeed)?.resultCode)
    }

    @Test
    fun `a reply to another install's nonce is not ours`() {
        val raw = pcpReply(udp4672)
        assertNull(parsePcpReply(raw, raw.size, udp4672, "fedcba9876543210"))
    }

    @Test
    fun `PCP reply with another nonce, protocol or internal port is ignored`() {
        val otherNonce = pcpReply(udp4672).also { it[24] = (it[24] + 1).toByte() }
        assertNull(parsePcpReply(otherNonce, otherNonce.size, udp4672, nonceSeed))
        val otherProtocol = pcpReply(udp4672).also { it[36] = 6 }
        assertNull(parsePcpReply(otherProtocol, otherProtocol.size, udp4672, nonceSeed))
        val otherInternalPort = pcpReply(udp4672).also { it[41] = (it[41] + 1).toByte() }
        assertNull(parsePcpReply(otherInternalPort, otherInternalPort.size, udp4672, nonceSeed))
    }

    @Test
    fun `the PCP request matches the RFC 6887 layout byte by byte`() {
        // Written by hand from the RFC: the helpers above start from the request, and on their own
        // would not notice a wrong offset when it is built.
        val expected = intArrayOf(
            0x02, 0x01, 0x00, 0x00, // version, opcode MAP, reserved
            0x00, 0x00, 0x1C, 0x20, // lease 7200
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xFF, 0xFF, 192, 168, 1, 20, // client ::ffff:192.168.1.20
            0x01, 0x23, 0x45, 0x67, 0x89, 0xAB, 0xCD, 0xEF, 0x00, 0x00, 0x12, 0x40, // nonce: seed, port
            0x11, 0, 0, 0, // UDP, reserved
            0x12, 0x40, 0x12, 0x40, // internal and external port 4672
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xFF, 0xFF, 0, 0, 0, 0, // ::ffff:0.0.0.0
        ).map { it.toByte() }.toByteArray()
        assertEquals(60, expected.size)
        assertArrayEquals(
            expected,
            buildPcpRequest(byteArrayOf(192.toByte(), 168.toByte(), 1, 20), udp4672, 7200, nonceSeed),
        )
    }

    @Test
    fun `a NAT-PMP-only router answering PCP is not success`() {
        val raw = natPmpReply()
        assertNull(parsePcpReply(raw, raw.size, tcp4662, nonceSeed))
    }

    // --- SSDP and IGD description ---------------------------------------------------

    private val ssdp = "HTTP/1.1 200 OK\r\nST: x\r\nLOCATION: http://192.168.1.1:5000/desc.xml\r\n\r\n"

    @Test
    fun `the gateway answering about itself gives the location`() {
        assertEquals(
            "http://192.168.1.1:5000/desc.xml",
            parseSsdpLocation(ssdp, sourceIp = "192.168.1.1", gatewayIp = "192.168.1.1"),
        )
    }

    @Test
    fun `an answer from another host is ignored`() {
        assertNull(parseSsdpLocation(ssdp, sourceIp = "192.168.1.50", gatewayIp = "192.168.1.1"))
    }

    @Test
    fun `the gateway pointing elsewhere or over https is ignored`() {
        val elsewhere = "HTTP/1.1 200 OK\r\nLocation: http://192.168.1.50/d.xml\r\n\r\n"
        assertNull(parseSsdpLocation(elsewhere, "192.168.1.1", "192.168.1.1"))
        val https = "HTTP/1.1 200 OK\r\nLocation: https://192.168.1.1/d.xml\r\n\r\n"
        assertNull(parseSsdpLocation(https, "192.168.1.1", "192.168.1.1"))
    }

    private val igdXml = """
        <root><device><serviceList>
        <service><serviceType>urn:schemas-upnp-org:service:Layer3Forwarding:1</serviceType>
        <controlURL>/l3f</controlURL></service>
        <service><serviceType>urn:schemas-upnp-org:service:WANIPConnection:1</serviceType>
        <controlURL>/ctl/IPConn</controlURL></service>
        </serviceList></device></root>
    """.trimIndent()

    @Test
    fun `the WAN service control URL is resolved against the location`() {
        assertEquals(
            listOf(
                IgdService(
                    "http://192.168.1.1:5000/ctl/IPConn",
                    "urn:schemas-upnp-org:service:WANIPConnection:1",
                ),
            ),
            parseIgdServices(igdXml, "http://192.168.1.1:5000/desc.xml", "192.168.1.1"),
        )
    }

    private val twoWanServices = igdXml.replace(
        "</serviceList>",
        """<service><serviceType>urn:schemas-upnp-org:service:WANPPPConnection:1</serviceType>
        <controlURL>/ctl/PPPConn</controlURL></service></serviceList>""",
    )

    @Test
    fun `every WAN service is returned, in order`() {
        assertEquals(
            listOf("http://192.168.1.1:5000/ctl/IPConn", "http://192.168.1.1:5000/ctl/PPPConn"),
            parseIgdServices(twoWanServices, "http://192.168.1.1:5000/d.xml", "192.168.1.1")
                .map { it.controlUrl },
        )
    }

    @Test
    fun `a service on another host does not hide the good one`() {
        val xml = twoWanServices.replace("/ctl/IPConn", "http://203.0.113.9/ctl")
        assertEquals(
            listOf("http://192.168.1.1:5000/ctl/PPPConn"),
            parseIgdServices(xml, "http://192.168.1.1:5000/d.xml", "192.168.1.1")
                .map { it.controlUrl },
        )
    }

    @Test
    fun `the second service is tried when the first refuses, and the third is not`() {
        val tried = mutableListOf<String>()
        val lease = firstGrantedLease(listOf("ip", "ppp", "unused")) { service ->
            tried += service
            if (service == "ppp") 7200 else null
        }
        assertEquals(7200, lease)
        assertEquals(listOf("ip", "ppp"), tried)
    }

    @Test
    fun `no service granting means no lease`() {
        assertNull(firstGrantedLease(listOf("ip", "ppp")) { null })
    }

    @Test
    fun `a control URL on another host is refused`() {
        val xml = igdXml.replace("/ctl/IPConn", "http://203.0.113.9/ctl")
        assertTrue(parseIgdServices(xml, "http://192.168.1.1:5000/desc.xml", "192.168.1.1").isEmpty())
    }

    // --- SOAP ------------------------------------------------------------------------

    @Test
    fun `the fault code is read with or without a namespace`() {
        assertEquals(725, parseSoapFaultCode("<UPnPError><errorCode>725</errorCode></UPnPError>"))
        assertEquals(718, parseSoapFaultCode("<e:errorCode> 718 </e:errorCode>"))
        assertNull(parseSoapFaultCode("<html>500</html>"))
    }

    @Test
    fun `725 retries with lease 0`() {
        val leases = mutableListOf<Int>()
        val granted = addMappingWithRecovery(
            initialLease = 7200,
            addMapping = { lease ->
                leases += lease
                if (lease == 0) null else SOAP_FAULT_ONLY_PERMANENT_LEASES
            },
            removeOurStaleMapping = { error("not expected") },
        )
        assertEquals(listOf(7200, 0), leases)
        assertEquals(0, granted)
    }

    @Test
    fun `718 on our mapping removes it and retries`() {
        var removed = false
        val granted = addMappingWithRecovery(
            initialLease = 7200,
            addMapping = { if (removed) null else SOAP_FAULT_CONFLICT },
            removeOurStaleMapping = {
                removed = true
                true
            },
        )
        assertEquals(7200, granted)
    }

    @Test
    fun `718 on somebody else's mapping gives up without retrying`() {
        var attempts = 0
        val granted = addMappingWithRecovery(
            initialLease = 7200,
            addMapping = {
                attempts++
                SOAP_FAULT_CONFLICT
            },
            removeOurStaleMapping = { false },
        )
        assertNull(granted)
        assertEquals(1, attempts)
    }

    @Test
    fun `725 then 718 still ends mapped`() {
        var removed = false
        val granted = addMappingWithRecovery(
            initialLease = 7200,
            addMapping = { lease ->
                when {
                    lease != 0 -> SOAP_FAULT_ONLY_PERMANENT_LEASES
                    !removed -> SOAP_FAULT_CONFLICT
                    else -> null
                }
            },
            removeOurStaleMapping = {
                removed = true
                true
            },
        )
        assertEquals(0, granted)
    }

    @Test
    fun `other faults and a router that never gives up do not loop`() {
        var attempts = 0
        assertNull(
            addMappingWithRecovery(
                initialLease = 7200,
                addMapping = {
                    attempts++
                    402
                },
                removeOurStaleMapping = { true },
            ),
        )
        assertEquals(1, attempts)

        attempts = 0
        assertNull(
            addMappingWithRecovery(
                initialLease = 7200,
                addMapping = {
                    attempts++
                    SOAP_FAULT_CONFLICT
                },
                removeOurStaleMapping = { true },
            ),
        )
        assertEquals(2, attempts)
    }

    private val ourClient = "192.168.1.20"
    private val ourDescription = "SomeApp"

    @Test
    fun `our mapping is recognised by description and client together`() {
        assertTrue(
            isOurPortMapping(addPortMappingArguments(tcp4662, ourClient, 7200, ourDescription), ourClient, ourDescription),
        )
    }

    @Test
    fun `the description the app chose is the one written`() {
        assertTrue(
            addPortMappingArguments(tcp4662, ourClient, 7200, ourDescription)
                .contains("<NewPortMappingDescription>SomeApp TCP 4662</NewPortMappingDescription>"),
        )
    }

    @Test
    fun `the description is escaped in the SOAP body, and still recognised as ours`() {
        val description = "Tom & Jerry's <\"P2P\">"
        val arguments = addPortMappingArguments(tcp4662, ourClient, 7200, description)
        assertTrue(
            arguments.contains(
                "<NewPortMappingDescription>Tom &amp; Jerry&apos;s &lt;&quot;P2P&quot;&gt; TCP 4662" +
                    "</NewPortMappingDescription>",
            ),
        )
        assertTrue(isOurPortMapping(arguments, ourClient, description))
    }

    @Test
    fun `same description, other client is another phone and is left alone`() {
        val otherPhone = addPortMappingArguments(tcp4662, "192.168.1.21", 7200, ourDescription)
        assertFalse(isOurPortMapping(otherPhone, ourClient, ourDescription))
    }

    @Test
    fun `another app's description on our client is not ours`() {
        val otherApp = addPortMappingArguments(tcp4662, ourClient, 7200, "OtherApp")
        assertFalse(isOurPortMapping(otherApp, ourClient, ourDescription))
    }

    @Test
    fun `an app whose name starts like ours is not ours`() {
        val longerName = addPortMappingArguments(tcp4662, ourClient, 7200, "${ourDescription}Pro")
        assertFalse(isOurPortMapping(longerName, ourClient, ourDescription))
    }

    @Test
    fun `our client under a foreign description is not ours, nor is an empty answer`() {
        assertFalse(
            isOurPortMapping(
                "<NewInternalClient>$ourClient</NewInternalClient>" +
                    "<NewPortMappingDescription>aMule TCP 4662</NewPortMappingDescription>",
                ourClient,
                ourDescription,
            ),
        )
        assertFalse(isOurPortMapping("<nothing/>", ourClient, ourDescription))
    }

    // --- HTTP ------------------------------------------------------------------------

    @Test
    fun `a chunked body is reassembled, extensions included`() {
        val body = "4\r\nWiki\r\n5;ext=1\r\npedia\r\n0\r\n\r\n".toByteArray()
        assertEquals("Wikipedia", String(dechunk(body)))
    }

    @Test
    fun `a truncated chunked body keeps what arrived`() {
        assertEquals("Wikipe", String(dechunk("4\r\nWiki\r\n5\r\npe".toByteArray())))
    }

    @Test
    fun `a chunked reply is decoded by its header, case-insensitively`() {
        val raw = "HTTP/1.1 200 OK\r\nTRANSFER-ENCODING: Chunked\r\n\r\n3\r\nabc\r\n0\r\n\r\n"
        assertEquals(HttpReply(200, "abc"), parseHttpReply(raw.toByteArray()))
    }

    @Test
    fun `content length bounds the body`() {
        val raw = "HTTP/1.1 500 Internal\r\nContent-Length: 3\r\n\r\nabcdef"
        assertEquals(HttpReply(500, "abc"), parseHttpReply(raw.toByteArray()))
    }

    @Test
    fun `garbage is not a reply`() {
        assertNull(parseHttpReply("not http\r\n\r\n".toByteArray()))
        assertNull(parseHttpReply("HTTP/1.1 200 OK\r\nno end".toByteArray()))
    }

    /** A real server on localhost: the order of the bytes on the socket is part of the contract. */
    private fun serveOnce(response: String, keepOpen: Boolean = false, onRequest: (String) -> Unit): Int {
        val server = ServerSocket(0, 1, InetAddress.getLoopbackAddress())
        thread(isDaemon = true) {
            server.use {
                it.accept().use { client ->
                    val buffer = ByteArray(8192)
                    val read = client.getInputStream().read(buffer)
                    onRequest(String(buffer, 0, read))
                    client.getOutputStream().write(response.toByteArray())
                    client.getOutputStream().flush()
                    if (keepOpen) Thread.sleep(700L)
                }
            }
        }
        return server.localPort
    }

    @Test
    fun `a POST goes out whole in one write and its fault comes back`() {
        var request = ""
        val port = serveOnce(
            "HTTP/1.1 500 Internal\r\nConnection: close\r\n\r\n<errorCode>718</errorCode>",
        ) { request = it }
        val reply = rawHttpExchange(
            url = "http://127.0.0.1:$port/ctl?x=1",
            method = "POST",
            extraHeaders = mapOf("SOAPAction" to "\"a#b\""),
            body = "<body/>",
        )
        assertEquals(500, reply.status)
        assertEquals(718, parseSoapFaultCode(reply.body))
        assertTrue(request, request.startsWith("POST /ctl?x=1 HTTP/1.1\r\n"))
        assertTrue(request, request.contains("Content-Length: 7\r\n"))
        assertTrue(request, request.endsWith("\r\n\r\n<body/>"))
    }

    @Test
    fun `a router ignoring Connection close does not lose the reply`() {
        val port = serveOnce(
            "HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok",
            keepOpen = true,
        ) { }
        val reply = rawHttpExchange(
            url = "http://127.0.0.1:$port/",
            method = "GET",
            readTimeoutMs = 200,
        )
        assertEquals(HttpReply(200, "ok"), reply)
    }

    @Test
    fun `the NAT-PMP request matches the RFC 6886 layout byte by byte`() {
        assertArrayEquals(
            byteArrayOf(0, 1, 0, 0, 0x12, 0x40, 0x12, 0x40, 0, 0, 0x1C, 0x20),
            buildNatPmpRequest(udp4672, 7200),
        )
    }
}
