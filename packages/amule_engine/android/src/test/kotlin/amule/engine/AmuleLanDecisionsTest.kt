package amule.engine

import amule.engine.ProtocolFixtures.objects
import amule.engine.ProtocolFixtures.optString
import amule.engine.ProtocolFixtures.strings
import java.io.ByteArrayOutputStream
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AmuleLanDecisionsTest {
    // --- Wi-Fi network -------------------------------------------------------------------------

    @Test
    fun `bind address, prefix and network id come from link properties as the fixture says`() {
        val cases = objects(ProtocolFixtures.json("network/id_vectors.json").getJSONArray("cases"))
        assertTrue(cases.isNotEmpty())
        for (case in cases) {
            val facts = case.getJSONObject("facts")
            val network = wifiNetworkOf(
                WifiLinkFacts(
                    apiLevel = facts.getInt("apiLevel"),
                    linkAddresses = strings(facts.getJSONArray("linkAddresses")),
                    routes = objects(facts.getJSONArray("routes")).map {
                        RouteFact(it.getBoolean("isDefaultRoute"), optString(it, "gateway"))
                    },
                    dhcpServer = optString(facts, "dhcpServer"),
                    dnsServers = strings(facts.getJSONArray("dnsServers")),
                    domains = optString(facts, "domains"),
                ),
            )
            val label = case.getString("description")
            if (case.isNull("expected")) {
                assertNull(label, network)
                continue
            }
            val expected = case.getJSONObject("expected")
            assertEquals(
                label,
                WifiNetwork(
                    bindAddress = expected.getString("bindAddress"),
                    wifiPrefix = expected.getString("wifiPrefix"),
                    canonical = expected.getString("canonical"),
                    networkId = expected.getString("networkId"),
                ),
                network,
            )
        }
    }

    // --- Listening -----------------------------------------------------------------------------

    private val home = WifiNetwork("192.168.1.37", "192.168.1.0/24", "", "a".repeat(64))

    private fun listener(
        configured: Boolean = true,
        sharingWanted: Boolean = true,
        foreground: Boolean = true,
        wifiUp: Boolean = true,
        network: WifiNetwork? = home,
        known: Boolean = true,
        pairingPending: Boolean = false,
        bindFailed: Boolean = false,
    ) = decideLanListener(LanListenerFacts(configured, sharingWanted, foreground, wifiUp, network, known, pairingPending, bindFailed))

    @Test
    fun `on a known wifi the phone listens on its address and announces itself`() {
        assertEquals(LanListenerDecision.Listen("192.168.1.37", registerNsd = true), listener())
    }

    @Test
    fun `on an unknown network it listens only for a pending pairing, and without mdns`() {
        assertEquals(LanListenerDecision.Off(LanPauseReason.UNKNOWN_NETWORK), listener(known = false))
        assertEquals(
            LanListenerDecision.Listen("192.168.1.37", registerNsd = false),
            listener(known = false, pairingPending = true),
        )
    }

    @Test
    fun `every missing condition has its reason, in order`() {
        assertEquals(LanListenerDecision.Off(LanPauseReason.OFF), listener(configured = false, foreground = false))
        assertEquals(LanListenerDecision.Off(LanPauseReason.OFF), listener(sharingWanted = false, wifiUp = false))
        assertEquals(LanListenerDecision.Off(LanPauseReason.SERVICE_STOPPED), listener(foreground = false, wifiUp = false))
        assertEquals(LanListenerDecision.Off(LanPauseReason.NO_WIFI), listener(wifiUp = false, network = null))
        assertEquals(LanListenerDecision.Off(LanPauseReason.NO_IPV4), listener(network = null, known = false))
        assertEquals(LanListenerDecision.Off(LanPauseReason.UNKNOWN_NETWORK), listener(known = false, bindFailed = true))
        assertEquals(LanListenerDecision.Off(LanPauseReason.BIND_FAILED), listener(bindFailed = true))
    }

    @Test
    fun `not listening always has a reason, a failed open included`() {
        assertNull(lanReasonOf(listening = true, decision = LanListenerDecision.Listen("192.168.1.37", true)))
        assertEquals(
            LanPauseReason.UNKNOWN_NETWORK,
            lanReasonOf(listening = false, decision = LanListenerDecision.Off(LanPauseReason.UNKNOWN_NETWORK)),
        )
        // A keystore key that did not load left reason null and sharing silent.
        assertEquals(
            LanPauseReason.BIND_FAILED,
            lanReasonOf(listening = false, decision = LanListenerDecision.Listen("192.168.1.37", true)),
        )
    }

    @Test
    fun `only an authenticated connection is kept alive`() {
        // A stranger with keep-alive after a 401 held one of the four slots forever.
        assertFalse(lanKeepsConnection(requestWantsClose = false, authenticated = false))
        assertTrue(lanKeepsConnection(requestWantsClose = false, authenticated = true))
        assertFalse(lanKeepsConnection(requestWantsClose = true, authenticated = true))
    }

    // --- Pairing -------------------------------------------------------------------------------

    private fun precondition(
        configured: Boolean = true,
        sharingWanted: Boolean = true,
        foreground: Boolean = true,
        wifiUp: Boolean = true,
        network: WifiNetwork? = home,
        host: String = "192.168.1.20",
    ) = pairingPreconditionFailure(configured, sharingWanted, foreground, wifiUp, network, host)

    @Test
    fun `a pairing starts only with sharing on, the service up and the client on the same wifi`() {
        assertNull(precondition())
        assertEquals(PairingOutcome.UNAVAILABLE, precondition(configured = false, sharingWanted = false))
        assertEquals(PairingOutcome.SHARING_OFF, precondition(sharingWanted = false, foreground = false))
        assertEquals(PairingOutcome.SERVICE_STOPPED, precondition(foreground = false, wifiUp = false))
        assertEquals(PairingOutcome.NO_WIFI, precondition(wifiUp = false, network = null))
        assertEquals(PairingOutcome.NO_IPV4, precondition(network = null))
        assertEquals(PairingOutcome.NOT_SAME_NETWORK, precondition(host = "192.168.2.20"))
    }

    @Test
    fun `after an accepted announce at most 30 seconds remain`() {
        assertEquals(40_000L, pairingExpiryAfterAnnounce(expiresAtMs = 120_000L, announcedAtMs = 10_000L))
        assertEquals(100_000L, pairingExpiryAfterAnnounce(expiresAtMs = 100_000L, announcedAtMs = 95_000L))
    }

    // --- Limits --------------------------------------------------------------------------------

    @Test
    fun `strangers get four connections, two per address`() {
        assertTrue(admitUnauthenticated(total = 3, fromSameAddress = 1))
        assertFalse(admitUnauthenticated(total = 3, fromSameAddress = 2))
        assertFalse(admitUnauthenticated(total = 4, fromSameAddress = 0))
        assertTrue(admitAuthenticated(7))
        assertFalse(admitAuthenticated(8))
    }

    @Test
    fun `an unexpected exception gets internal_error only before its response began`() {
        // It used to close with nothing: the client could not tell a bug from a dropped network.
        assertTrue(lanInternalErrorWanted(requestRead = true, responseStarted = false))
        // Half a response followed by a 500 would read as the rest of the first one.
        assertFalse(lanInternalErrorWanted(requestRead = true, responseStarted = true))
        assertFalse(lanInternalErrorWanted(requestRead = false, responseStarted = false))
    }

    @Test
    fun `the response output knows when a response has begun`() {
        val output = LanResponseOutput(ByteArrayOutputStream())
        assertFalse(output.started)
        output.write("HTTP/1.1".toByteArray())
        assertTrue(output.started)
        output.started = false
        output.write('x'.code)
        assertTrue(output.started)
    }

    @Test
    fun `a third stream of a client replaces its oldest instead of being refused`() {
        // mpv reloads at every seek, and its earlier connection may still be open.
        assertEquals(StreamAdmission.ADMIT_CLOSING_OLDEST, admitStream(ofClient = 2, total = 4))
        assertEquals(StreamAdmission.TOO_MANY, admitStream(ofClient = 1, total = 4))
        assertEquals(StreamAdmission.ADMIT, admitStream(ofClient = 1, total = 3))
    }

    @Test
    fun `only a stalled write is cut, never a long stream`() {
        assertFalse(writeStalled(null, 10_000_000L))
        assertFalse(writeStalled(1_000L, 1_000L + LAN_WRITE_STALL_MS - 1))
        assertTrue(writeStalled(1_000L, 1_000L + LAN_WRITE_STALL_MS))
    }

    // --- Service -------------------------------------------------------------------------------

    @Test
    fun `the service stays up for the engine or for sharing`() {
        assertTrue(serviceNeeded(engineWanted = false, sharingWanted = true))
        assertTrue(serviceNeeded(engineWanted = true, sharingWanted = false))
        assertFalse(serviceNeeded(engineWanted = false, sharingWanted = false))
    }

    @Test
    fun `a stream keeps the locks even with the engine suspended or stopped`() {
        assertTrue(locksWanted(engineRunning = true, suspended = false, activeStreams = 0))
        assertFalse(locksWanted(engineRunning = true, suspended = true, activeStreams = 0))
        assertTrue(locksWanted(engineRunning = true, suspended = true, activeStreams = 1))
        assertTrue(locksWanted(engineRunning = false, suspended = false, activeStreams = 1))
        assertFalse(locksWanted(engineRunning = false, suspended = false, activeStreams = 0))
    }

    @Test
    fun `the sharing line follows the switch and the listener`() {
        assertEquals(SharingShown.NONE, sharingShownOf(configured = true, sharingWanted = false, listening = false))
        assertEquals(SharingShown.PAUSED, sharingShownOf(configured = true, sharingWanted = true, listening = false))
        assertEquals(SharingShown.ON, sharingShownOf(configured = true, sharingWanted = true, listening = true))
    }

    // --- Bandwidth -----------------------------------------------------------------------------

    private fun limits(json: JSONObject?) = json?.let { BandwidthLimits(it.getInt("down"), it.getInt("up")) }

    private fun record(json: JSONObject?) =
        json?.let { UploadRecord(it.getInt("previousUp"), checkNotNull(limits(it.getJSONObject("applied")))) }

    @Test
    fun `the upload policy matches every vector`() {
        val fixture = ProtocolFixtures.json("upload/policy_vectors.json")
        val cap = fixture.getInt("capKibps")
        val cases = objects(fixture.getJSONArray("cases"))
        assertTrue(cases.isNotEmpty())
        for (case in cases) {
            val trigger = when (case.getString("trigger")) {
                "streamStarted" -> UploadTrigger.STREAM_STARTED
                "idle60s" -> UploadTrigger.IDLE_60S
                else -> UploadTrigger.ENGINE_READY
            }
            val activeStreams = case.getInt("activeStreams")
            val engineActive = case.getBoolean("engineActive")
            val prefs = limits(case.optJSONObject("prefs"))
            val stored = record(case.optJSONObject("record"))
            val expected = case.getJSONObject("expected")
            val action = decideUpload(trigger, activeStreams, engineActive, prefs, stored, cap)
            val label = case.getString("description")
            val wanted = when (expected.getString("type")) {
                "none" -> UploadAction.None
                "lower" -> UploadAction.Lower(checkNotNull(record(expected.getJSONObject("record"))), expected.getInt("patchUp"))
                "restore" -> UploadAction.Restore(expected.getInt("patchUp"))
                else -> UploadAction.Forget
            }
            assertEquals(label, wanted, action)
            // Reading the limits is worth it only if the decision can say something.
            if (action != UploadAction.None) {
                assertTrue(label, uploadNeedsPrefs(trigger, activeStreams, engineActive, stored, loginRefused = false))
            }
        }
    }

    @Test
    fun `no login when the decision could only be none, nor after a refused one`() {
        val stored = UploadRecord(256, BandwidthLimits(2048, 100))
        assertFalse(uploadNeedsPrefs(UploadTrigger.STREAM_STARTED, 1, engineActive = true, record = stored, loginRefused = false))
        assertFalse(uploadNeedsPrefs(UploadTrigger.STREAM_STARTED, 1, engineActive = false, record = null, loginRefused = false))
        assertFalse(uploadNeedsPrefs(UploadTrigger.IDLE_60S, 0, engineActive = true, record = null, loginRefused = false))
        assertFalse(uploadNeedsPrefs(UploadTrigger.IDLE_60S, 1, engineActive = true, record = stored, loginRefused = false))
        assertFalse(uploadNeedsPrefs(UploadTrigger.ENGINE_READY, 0, engineActive = false, record = stored, loginRefused = false))
        // mpv reopens at every seek: with amuleapi refusing, every opening was one more login,
        // and five in a minute block the app too for 5 minutes.
        assertTrue(uploadNeedsPrefs(UploadTrigger.STREAM_STARTED, 1, engineActive = true, record = null, loginRefused = false))
        assertFalse(uploadNeedsPrefs(UploadTrigger.STREAM_STARTED, 1, engineActive = true, record = null, loginRefused = true))
        assertFalse(uploadNeedsPrefs(UploadTrigger.IDLE_60S, 0, engineActive = true, record = stored, loginRefused = true))
    }

    @Test
    fun `a stream restarting while a record exists never lowers again`() {
        // The fixtures do not tell this apart (their limits are already under the cap): with the
        // record there, the person may have picked another speed profile meanwhile, and a new record would lose
        // the earlier value.
        val stored = UploadRecord(256, BandwidthLimits(2048, 100))
        assertEquals(
            UploadAction.None,
            decideUpload(UploadTrigger.STREAM_STARTED, 1, true, BandwidthLimits(0, 0), stored, 100),
        )
    }

    private fun retryDelay(
        trigger: UploadTrigger = UploadTrigger.IDLE_60S,
        alreadyRetried: Boolean = false,
        recordLeft: Boolean = true,
        activeStreams: Int = 0,
        engineActive: Boolean = true,
        loginRefused: Boolean = false,
        blockedUntilMs: Long? = null,
        nowMs: Long = 1_000_000L,
    ) = uploadRestoreRetryDelayMs(trigger, alreadyRetried, recordLeft, activeStreams, engineActive, loginRefused, blockedUntilMs, nowMs)

    @Test
    fun `a failed restore is tried once more, after the login block if there is one`() {
        // Before this, a restore that met the limiter's 429 left the phone at the stream cap
        // until amuled's next start.
        assertEquals(UPLOAD_IDLE_RESTORE_MS, retryDelay())
        assertEquals(UPLOAD_IDLE_RESTORE_MS, retryDelay(trigger = UploadTrigger.ENGINE_READY))
        assertEquals(300_000L, retryDelay(blockedUntilMs = 1_300_000L))
        // A block about to end does not make the retry sooner than the idle wait.
        assertEquals(UPLOAD_IDLE_RESTORE_MS, retryDelay(blockedUntilMs = 1_010_000L))
    }

    @Test
    fun `a restore is not retried when someone else will restore it, or twice`() {
        assertNull(retryDelay(alreadyRetried = true))
        assertNull(retryDelay(recordLeft = false))
        assertNull(retryDelay(activeStreams = 1))
        assertNull(retryDelay(engineActive = false))
        assertNull(retryDelay(loginRefused = true))
        assertNull(retryDelay(trigger = UploadTrigger.STREAM_STARTED))
    }

    @Test
    fun `preferences, patch and record speak amuleapi's and the spec's json`() {
        assertEquals(
            BandwidthLimits(2048, 256),
            parseBandwidthLimits(
                """{"connection":{"tcp_port":1,"udp_port":2,"max_download_kibibytes_per_second":2048,"max_upload_kibibytes_per_second":256}}""",
            ),
        )
        assertNull(parseBandwidthLimits("{}"))
        assertEquals(
            ProtocolFixtures.structureOf("""{"connection":{"max_upload_kibibytes_per_second":100}}"""),
            ProtocolFixtures.structureOf(uploadPatchJson(100)),
        )
        val stored = UploadRecord(256, BandwidthLimits(2048, 100))
        assertEquals(
            ProtocolFixtures.structureOf("""{"previousUp":256,"applied":{"down":2048,"up":100}}"""),
            ProtocolFixtures.structureOf(serializeUploadRecord(stored)),
        )
        assertEquals(stored, parseUploadRecord(serializeUploadRecord(stored)))
        assertNull(parseUploadRecord("not json"))
        assertEquals("abc", parseLoginToken("""{"token":"abc"}"""))
        assertNull(parseLoginToken("""{"token":""}"""))
    }

    @Test
    fun `only a wrong password stops the logins, a busy or failing amuleapi is retried`() {
        assertEquals(LoginOutcome.ACCEPTED, loginOutcomeOf(200))
        assertEquals(LoginOutcome.REFUSED, loginOutcomeOf(401))
        assertEquals(LoginOutcome.REFUSED, loginOutcomeOf(403))
        // The limiter (429) and an amuleapi not yet ready (503) pass: stopping on them turned off
        // the speeds and the bandwidth restore until amuled's next start.
        for (status in listOf(429, 500, 502, 503, 404, 400)) {
            assertEquals("$status", LoginOutcome.RETRY_LATER, loginOutcomeOf(status))
        }
    }

    @Test
    fun `a 429 blocks the logins until its Retry-After, or the upstream block without one`() {
        // Retried every 5 s, the speeds made some sixty logins inside one 300 s block.
        assertEquals(1_000L + 42_000L, loginBlockedUntilMs(429, "42", nowMs = 1_000))
        assertEquals(1_000L + 42_000L, loginBlockedUntilMs(429, " 42 ", nowMs = 1_000))
        for (retryAfter in listOf(null, "", "-1", "soon", "Wed, 21 Oct 2026 07:28:00 GMT")) {
            assertEquals("$retryAfter", 1_000L + LOGIN_BLOCK_FALLBACK_MS, loginBlockedUntilMs(429, retryAfter, nowMs = 1_000))
        }
        // Anything else blocks nothing: a 503 is an amuleapi not ready yet, retried at the next read.
        for (status in listOf(200, 401, 500, 503)) {
            assertNull("$status", loginBlockedUntilMs(status, "42", nowMs = 1_000))
        }
    }

    @Test
    fun `the Retry-After header reaches the reply`() {
        val raw = "HTTP/1.1 429 Too Many Requests\r\nRetry-After: 300\r\nContent-Length: 0\r\n\r\n"
        assertEquals(HttpReply(429, "", "300"), parseHttpReply(raw.toByteArray()))
    }

    // --- Stored files --------------------------------------------------------------------------

    @Test
    fun `clients and networks are read back as written`() {
        val clients = listOf(LanClientRecord("0".repeat(32), "Desktop", "f".repeat(64), 1_763_251_200_000L))
        assertEquals(clients, parseLanClients(serializeLanClients(clients)))
        val networks = listOf(KnownNetwork("8".repeat(64), 1_763_251_200_000L))
        assertEquals(networks, parseKnownNetworks(serializeKnownNetworks(networks)))
        assertEquals(
            ProtocolFixtures.structureOf("""{"networks":[{"id":"${"8".repeat(64)}","addedAtMs":1763251200000}]}"""),
            ProtocolFixtures.structureOf(serializeKnownNetworks(networks)),
        )
    }

    @Test
    fun `an unreadable clients file accepts no token`() {
        assertEquals(emptyList<LanClientRecord>(), parseLanClients("garbage"))
        // A truncated hash must not become a token that matches something.
        assertEquals(
            emptyList<LanClientRecord>(),
            parseLanClients("""{"clients":[{"id":"x","name":"y","tokenSha256":"abc","pairedAtMs":1}]}"""),
        )
    }

    @Test
    fun `a network is added once, keeping its first date`() {
        val first = withKnownNetwork(emptyList(), "n", 1L)
        assertEquals(first, withKnownNetwork(first, "n", 2L))
        assertEquals(2, withKnownNetwork(first, "m", 3L).size)
    }
}
