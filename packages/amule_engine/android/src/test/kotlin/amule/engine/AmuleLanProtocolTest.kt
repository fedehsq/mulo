package amule.engine

import amule.engine.ProtocolFixtures.objects
import amule.engine.ProtocolFixtures.optString
import amule.engine.ProtocolFixtures.strings
import amule.engine.ProtocolFixtures.structure
import amule.engine.ProtocolFixtures.structureOf
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayInputStream

/** The phone's side of the protocol, against the fixtures shared with the Dart suite. */
class AmuleLanProtocolTest {
    private val vectors = ProtocolFixtures.json("pairing/vectors.json")
    private val secret = checkNotNull(lanBytesOfHex(vectors.getString("secretHex")))
    private val fingerprint = vectors.getString("fingerprint")

    // --- Pairing ---------------------------------------------------------------------------

    @Test
    fun `the fingerprint is the sha-256 of the certificate der`() {
        val der = checkNotNull(lanBytesOfHex(vectors.getString("certificateDerHex")))
        assertEquals(fingerprint, certificateFingerprint(der))
    }

    @Test
    fun `the announce mac matches both worked examples, non-ascii name included`() {
        for (key in listOf("announce", "announceNonAscii")) {
            val announce = vectors.getJSONObject(key)
            assertEquals(
                key,
                announce.getString("mac"),
                announceMac(
                    secret,
                    announce.getString("host"),
                    announce.getInt("port"),
                    announce.getString("fingerprint"),
                    announce.getString("name"),
                ),
            )
        }
    }

    @Test
    fun `the claim proof and the token hash match the worked example`() {
        assertEquals(vectors.getJSONObject("claim").getString("proof"), claimProof(secret, fingerprint))
        assertEquals(vectors.getString("tokenSha256"), tokenSha256(vectors.getString("token")))
    }

    @Test
    fun `the announce the phone sends is the body the client accepts`() {
        val fixture = ProtocolFixtures.json("pairing/announce_vectors.json")
        val bodies = objects(fixture.getJSONArray("cases"))
            .filter { it.getString("description").startsWith("valid") && it.getInt("status") == 204 }
            .associate { it.getString("description") to it.getString("body") }
        assertTrue(bodies.isNotEmpty())
        for ((key, description) in listOf("announce" to "valid", "announceNonAscii" to "valid non-ASCII name")) {
            val announce = vectors.getJSONObject(key)
            val host = announce.getString("host")
            val port = announce.getInt("port")
            val name = announce.getString("name")
            val encoded = announceJson(host, port, fingerprint, name, announceMac(secret, host, port, fingerprint, name))
            assertEquals(description, structureOf(checkNotNull(bodies[description])), structureOf(encoded))
        }
    }

    @Test
    fun `device names are sanitized exactly like the client does`() {
        val cases = objects(ProtocolFixtures.json("pairing/name_vectors.json").getJSONArray("cases"))
        assertTrue(cases.isNotEmpty())
        for (case in cases) {
            assertEquals(case.getString("raw"), case.getString("sanitized"), sanitizeDeviceName(case.getString("raw")))
        }
    }

    @Test
    fun `the announced name falls back to the model, then to Android`() {
        assertEquals("Pixel", phoneAnnounceName(null, "Pixel"))
        assertEquals("Pixel", phoneAnnounceName("  ", "Pixel"))
        assertEquals("Salotto", phoneAnnounceName(" Salotto ", "Pixel"))
        assertEquals("Android", phoneAnnounceName("\u0001", null))
    }

    @Test
    fun `the claim request decodes and the response encodes as the fixtures say`() {
        val proof = ProtocolFixtures.json("pairing/claim_request.json").getString("proof")
        assertEquals(ClaimDecision.Accept, decideClaim(claimProof(secret, fingerprint), ProtocolFixtures.text("pairing/claim_request.json")))
        assertEquals(vectors.getJSONObject("claim").getString("proof"), proof)

        val response = ProtocolFixtures.json("pairing/claim_response.json")
        assertEquals(
            structure(response),
            structureOf(lanClaimResponseJson(response.getString("token"), response.getString("clientId"))),
        )
    }

    // --- Authentication --------------------------------------------------------------------------

    @Test
    fun `authorization headers are accepted or refused as the fixture says`() {
        val fixture = ProtocolFixtures.json("auth/header_vectors.json")
        val cases = objects(fixture.getJSONArray("cases"))
        assertTrue(cases.isNotEmpty())
        for (case in cases) {
            val valid = bearerTokenOf(strings(case.getJSONArray("headers"))) != null
            assertEquals(case.getString("description"), case.getBoolean("valid"), valid)
        }
        val hashes = objects(fixture.getJSONArray("tokenHashes"))
        assertTrue(hashes.isNotEmpty())
        for (hash in hashes) assertEquals(hash.getString("tokenSha256"), tokenSha256(hash.getString("token")))
    }

    @Test
    fun `a token matches its client among several, and an unknown one matches none`() {
        val token = vectors.getString("token")
        val other = LanClientRecord("a".repeat(32), "Other", tokenSha256("0".repeat(64)), 1)
        val desktop = LanClientRecord("b".repeat(32), "Desktop", tokenSha256(token), 2)
        assertEquals(desktop, clientOfToken(token, listOf(other, desktop)))
        assertNull(clientOfToken("1".repeat(64), listOf(other, desktop)))
    }

    // --- Routing -------------------------------------------------------------------------------

    @Test
    fun `requests are handled in the order of section 8`() {
        val token = vectors.getString("token")
        val client = LanClientRecord("0123456789abcdef0123456789abcdef", "Desktop", tokenSha256(token), 0)
        val cases = objects(ProtocolFixtures.json("routing/order_vectors.json").getJSONArray("cases"))
        assertTrue(cases.isNotEmpty())
        for (case in cases) {
            val authorization = when (case.getString("auth")) {
                "none" -> emptyList()
                "invalid" -> listOf("Bearer ${"0".repeat(64)}")
                else -> listOf("Bearer $token")
            }
            val expectedProof = if (case.getBoolean("pendingPairing")) claimProof(secret, fingerprint) else null
            val route = routeLanRequest(case.getString("method"), case.getString("target"), authorization, listOf(client))
            // The shell takes these steps after routing: the file index is empty here.
            val (status, code, allow) = when (route) {
                is LanRoute.Fail -> Triple(lanErrorStatus(route.code), route.code, route.allow)
                LanRoute.Claim -> when (val claim = decideClaim(expectedProof, optString(case, "body"))) {
                    is ClaimDecision.Fail -> Triple(lanErrorStatus(claim.code), claim.code, null)
                    ClaimDecision.Accept -> Triple(200, null, null)
                }
                is LanRoute.Info, is LanRoute.ListFiles -> Triple(200, null, null)
                is LanRoute.DeleteSelf -> Triple(204, null, null)
                is LanRoute.Content -> Triple(lanErrorStatus("file_not_found"), "file_not_found", null)
            }
            val label = "${case.getString("method")} ${case.getString("target")} ${case.getString("auth")}"
            assertEquals(label, case.getInt("status"), status)
            assertEquals(label, optString(case, "code"), code)
            assertEquals(label, optString(case, "allow"), allow)
        }
    }

    // --- Content ---------------------------------------------------------------------------------

    @Test
    fun `byte ranges are decided exactly like the fixture`() {
        val fixture = ProtocolFixtures.json("content/range_vectors.json")
        val size = fixture.getLong("sizeBytes")
        val cases = objects(fixture.getJSONArray("cases"))
        assertTrue(cases.isNotEmpty())
        for (case in cases) {
            val range = optString(case, "range")
            val label = range.toString()
            when (val decision = decideLanRange(listOfNotNull(range), size)) {
                LanRangeDecision.Reject -> {
                    assertEquals(label, 416, case.getInt("status"))
                    assertEquals(label, case.getString("contentRange"), "bytes */$size")
                }
                is LanRangeDecision.Serve -> {
                    assertEquals(label, case.getInt("status"), if (decision.partial) 206 else 200)
                    assertEquals(label, case.getLong("contentLength"), decision.end - decision.start + 1)
                    val contentRange = if (decision.partial) "bytes ${decision.start}-${decision.end}/$size" else null
                    assertEquals(label, optString(case, "contentRange"), contentRange)
                }
            }
        }
    }

    @Test
    fun `two range header lines are a 416`() {
        assertEquals(LanRangeDecision.Reject, decideLanRange(listOf("bytes=0-1", "bytes=2-3"), 1000))
    }

    // --- File ------------------------------------------------------------------------------------

    @Test
    fun `file ids are the hash of the export signature`() {
        val cases = objects(ProtocolFixtures.json("files/id_vectors.json").getJSONArray("cases"))
        assertTrue(cases.isNotEmpty())
        for (case in cases) assertEquals(case.getString("signature"), case.getString("id"), lanFileId(case.getString("signature")))
    }

    @Test
    fun `only audio and video are listed, with their kind and type`() {
        val fixture = ProtocolFixtures.json("files/media_vectors.json")
        val table = fixture.getJSONObject("table")
        assertTrue(table.length() > 0)
        for (extension in table.keys()) {
            val expected = table.getJSONObject(extension)
            assertEquals(extension, LanMedia(expected.getString("kind"), expected.getString("mimeType")), lanMediaOf("x.$extension"))
        }
        val cases = objects(fixture.getJSONArray("cases"))
        assertTrue(cases.isNotEmpty())
        for (case in cases) {
            val name = case.getString("name")
            assertEquals(name, case.getString("extension"), fileExtensionOf(name))
            val media = lanMediaOf(name)
            if (!case.getBoolean("listed")) {
                assertNull(name, media)
                continue
            }
            assertEquals(name, LanMedia(case.getString("kind"), case.getString("mimeType")), media)
            assertEquals(name, case.getString("displayName"), exportDisplayName(name))
        }
    }

    @Test
    fun `the phone encodes exactly the entries the client expects, newest first`() {
        val fixture = ProtocolFixtures.json("files/list_expectations.json")
        val files = objects(fixture.getJSONArray("phoneFiles")).map {
            IncomingFile(it.getString("name"), it.getLong("sizeBytes"), it.getLong("lastModified"))
        }
        assertTrue(files.isNotEmpty())
        val encoded = JSONObject(lanFilesJson(lanFileEntries(files)))
        assertEquals(structure(fixture.getJSONArray("encodedFiles")), structure(encoded.getJSONArray("files")))
    }

    // --- JSON and errors -------------------------------------------------------------------------

    @Test
    fun `info is encoded as the fixture`() {
        val fixture = ProtocolFixtures.json("info_response.json")
        val client = LanClientRecord(fixture.getString("clientId"), fixture.getString("clientName"), "0".repeat(64), 0)
        assertEquals(structure(fixture), structureOf(lanInfoJson(client)))
    }

    @Test
    fun `every error code has its fixture, its status and a message`() {
        val files = ProtocolFixtures.list("errors")
        assertTrue(files.isNotEmpty())
        for (file in files) {
            val fixture = ProtocolFixtures.json("errors/$file")
            val code = fixture.getJSONObject("body").getJSONObject("error").getString("code")
            assertEquals(file, fixture.getInt("status"), lanErrorStatus(code))
            val encoded = JSONObject(lanErrorJson(code)).getJSONObject("error")
            assertEquals(file, code, encoded.getString("code"))
            assertTrue(file, encoded.getString("message").isNotEmpty())
        }
    }

    // --- HTTP request ----------------------------------------------------------------------------

    private fun head(raw: String) = readLanRequestHead(ByteArrayInputStream(raw.toByteArray(Charsets.ISO_8859_1)))

    @Test
    fun `a request head is read up to the empty line, the body left in the stream`() {
        val input = ByteArrayInputStream("POST /api/v1/pairing/claim HTTP/1.1\r\nContent-Length: 2\r\nauthorization: x\r\n\r\n{}".toByteArray())
        val read = readLanRequestHead(input) as LanHeadRead.Ok
        assertEquals("POST", read.head.method)
        assertEquals("/api/v1/pairing/claim", read.head.target)
        assertEquals(listOf(" x"), read.head.values("Authorization"))
        assertEquals(LanBodyLength.Exactly(2), lanBodyLengthOf(read.head))
        assertEquals("{}", input.readBytes().toString(Charsets.UTF_8))
    }

    @Test
    fun `a closed connection is not a malformed request`() {
        assertEquals(LanHeadRead.Closed, head(""))
        assertEquals(LanHeadRead.Malformed, head("GET / HTTP/1.1\r\n"))
    }

    @Test
    fun `oversized or broken heads are malformed`() {
        assertEquals(LanHeadRead.Malformed, head("GET /${"a".repeat(MAX_REQUEST_LINE_BYTES)} HTTP/1.1\r\n\r\n"))
        assertEquals(LanHeadRead.Malformed, head("GET / HTTP/1.1\r\nX: ${"a".repeat(MAX_HEADER_BYTES)}\r\n\r\n"))
        assertEquals(LanHeadRead.Malformed, head("GET / HTTP/1.1\r\n" + "X: y\r\n".repeat(MAX_HEADER_LINES + 1) + "\r\n"))
        assertEquals(LanHeadRead.Malformed, head("GET / HTTP/2\r\n\r\n"))
        assertEquals(LanHeadRead.Malformed, head("GET  / HTTP/1.1\r\n\r\n"))
        assertEquals(LanHeadRead.Malformed, head("GET / HTTP/1.1\r\nno colon\r\n\r\n"))
        assertTrue(head("GET / HTTP/1.1\r\n" + "X: y\r\n".repeat(MAX_HEADER_LINES) + "\r\n") is LanHeadRead.Ok)
    }

    @Test
    fun `request bodies need one content length of at most 4 KiB, never chunks`() {
        fun lengthOf(vararg headers: Pair<String, String>) =
            lanBodyLengthOf(LanRequestHead("POST", "/", "HTTP/1.1", headers.toList()))
        assertEquals(LanBodyLength.None, lengthOf())
        assertEquals(LanBodyLength.Exactly(MAX_REQUEST_BODY_BYTES), lengthOf("Content-Length" to " 4096"))
        assertEquals(LanBodyLength.Invalid, lengthOf("Content-Length" to "4097"))
        assertEquals(LanBodyLength.Invalid, lengthOf("Content-Length" to "-1"))
        assertEquals(LanBodyLength.Invalid, lengthOf("Content-Length" to "2", "Content-Length" to "2"))
        assertEquals(LanBodyLength.Invalid, lengthOf("Transfer-Encoding" to "chunked"))
    }

    @Test
    fun `json responses keep the connection unless asked to close`() {
        assertFalse(lanRequestWantsClose(LanRequestHead("GET", "/", "HTTP/1.1", emptyList())))
        assertTrue(lanRequestWantsClose(LanRequestHead("GET", "/", "HTTP/1.1", listOf("Connection" to " Close"))))
        assertTrue(lanRequestWantsClose(LanRequestHead("GET", "/", "HTTP/1.0", emptyList())))
    }

    @Test
    fun `an address is in a prefix only by its network bits`() {
        assertTrue(ipv4InPrefix("192.168.1.20", "192.168.1.0/24"))
        assertFalse(ipv4InPrefix("192.168.2.20", "192.168.1.0/24"))
        assertTrue(ipv4InPrefix("10.200.0.1", "10.0.0.0/8"))
        assertFalse(ipv4InPrefix("192.168.1.020", "192.168.1.0/24"))
    }
}
