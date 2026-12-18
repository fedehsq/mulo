package amule.engine

import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AmuleDaemonDecisionsTest {

    // --- Respawn ---------------------------------------------------------------------

    @Test
    fun `respawn delay doubles from 2 seconds and is capped at 5 minutes`() {
        assertEquals(2_000L, respawnDelayMs(1))
        assertEquals(4_000L, respawnDelayMs(2))
        assertEquals(8_000L, respawnDelayMs(3))
        assertEquals(256_000L, respawnDelayMs(8))
        assertEquals(300_000L, respawnDelayMs(9))
        assertEquals(300_000L, respawnDelayMs(10))
    }

    @Test
    fun `after the limit nobody respawns`() {
        assertNull(respawnDelayMs(11))
    }

    @Test
    fun `a stable run closes the previous crash loop`() {
        assertEquals(4, failuresAfterExit(previousFailures = 3, uptimeMs = 5_000L))
        assertEquals(1, failuresAfterExit(previousFailures = 9, uptimeMs = 60_000L))
    }

    @Test
    fun `not wanted means no respawn, whatever the failures`() {
        assertEquals(RespawnPlan.None, planRespawn(false, 3, 0L))
    }

    @Test
    fun `an early exit backs off and counts`() {
        assertEquals(RespawnPlan.RetryAfter(failures = 3, delayMs = 8_000L), planRespawn(true, 2, 500L))
    }

    @Test
    fun `a failed start counts the same way, up to giving up`() {
        assertEquals(RespawnPlan.RetryAfter(1, 2_000L), planRespawn(true, 0, 0L))
        assertEquals(RespawnPlan.GiveUp(11), planRespawn(true, 10, 0L))
    }

    @Test
    fun `a stable run followed by a crash starts the backoff over`() {
        assertEquals(RespawnPlan.RetryAfter(1, 2_000L), planRespawn(true, 10, 120_000L))
    }

    // --- Start -----------------------------------------------------------------------

    private fun start(
        wanted: Boolean = true,
        alive: Boolean = false,
        binaries: Boolean = true,
        storage: Boolean = true,
    ) = decideStart(wanted, alive, binaries, storage)

    @Test
    fun `a healthy start proceeds`() {
        assertEquals(StartDecision.PROCEED, start())
    }

    @Test
    fun `not wanted or already alive is skipped before anything is judged broken`() {
        assertEquals(StartDecision.SKIP, start(wanted = false, binaries = false))
        assertEquals(StartDecision.SKIP, start(alive = true, storage = false))
    }

    @Test
    fun `missing binaries are permanent, missing storage can come back`() {
        assertEquals(StartDecision.GIVE_UP, start(binaries = false))
        assertEquals(StartDecision.RETRY_LATER, start(storage = false))
        assertEquals(StartDecision.GIVE_UP, start(binaries = false, storage = false))
    }

    // --- Log -------------------------------------------------------------------------

    @Test
    fun `names and addresses reach the log only when debuggable`() {
        assertEquals("film.mkv", redactUnlessDebug("film.mkv", debuggable = true))
        assertFalse(redactUnlessDebug("film.mkv", debuggable = false).contains("film"))
    }

    @Test
    fun `an error message with an address is reduced to its type in release`() {
        val error = java.net.ConnectException("failed to connect to /192.168.1.1")
        assertEquals("ConnectException", describeErrorForLog(error, debuggable = false))
        assertTrue(describeErrorForLog(error, debuggable = true).contains("192.168.1.1"))
    }

    // --- Leftovers -------------------------------------------------------------------

    private val binaries = setOf(
        "/data/app/~~x==/pkg-y==/lib/arm64/libamuled.so",
        "/data/app/~~x==/pkg-y==/lib/arm64/libamuleapi.so",
    )

    @Test
    fun `argv0 comes from a NUL separated cmdline`() {
        val cmdline = "/bin/a\u0000--flag\u0000".toByteArray()
        assertEquals("/bin/a", parseCmdlineArgv0(cmdline))
        assertEquals("/bin/a", parseCmdlineArgv0("/bin/a".toByteArray()))
    }

    @Test
    fun `a zombie has no argv0`() {
        assertNull(parseCmdlineArgv0(ByteArray(0)))
        assertNull(parseCmdlineArgv0(byteArrayOf(0)))
    }

    @Test
    fun `our binaries are recognised by exe or by argv0`() {
        val amuled = binaries.first()
        assertTrue(isOurDaemonProcess(amuled, null, binaries))
        assertTrue(isOurDaemonProcess(null, amuled, binaries))
    }

    @Test
    fun `the same name outside our nativeLibraryDir is left alone`() {
        val foreign = "/data/app/~~other==/other-z==/lib/arm64/libamuled.so"
        assertFalse(isOurDaemonProcess(foreign, foreign, binaries))
        assertFalse(isOurDaemonProcess(null, "libamuled.so", binaries))
        assertFalse(isOurDaemonProcess(null, null, binaries))
    }

    // --- Bootstrap files -------------------------------------------------------------

    @Test
    fun `a healthy file is never downloaded again, whatever its age`() {
        assertFalse(needsBootstrapDownload(true, 6574L, NODES_DAT_MIN_BYTES))
        assertFalse(needsBootstrapDownload(true, 2343L, SERVER_MET_MIN_BYTES))
    }

    @Test
    fun `a missing or too small file is downloaded`() {
        assertTrue(needsBootstrapDownload(false, 0L, NODES_DAT_MIN_BYTES))
        assertTrue(needsBootstrapDownload(true, 64L, NODES_DAT_MIN_BYTES))
        assertTrue(needsBootstrapDownload(true, 32L, SERVER_MET_MIN_BYTES))
    }

    private fun serverMet(header: Int, count: Int): ByteArray =
        ByteBuffer.allocate(64).order(ByteOrder.LITTLE_ENDIAN).apply {
            put(header.toByte())
            putInt(count)
        }.array()

    @Test
    fun `server met is validated by header and count`() {
        assertTrue(isValidServerMet(serverMet(0xE0, 12)))
        assertTrue(isValidServerMet(serverMet(0x0E, 12)))
        assertFalse(isValidServerMet(serverMet(0x3C, 12))) // an HTML page: `<`
        assertFalse(isValidServerMet(serverMet(0xE0, 0)))
        assertFalse(isValidServerMet(ByteArray(8)))
    }

    private fun nodesDat(legacy: Int, version: Int, contacts: Int): ByteArray =
        ByteBuffer.allocate(128).order(ByteOrder.LITTLE_ENDIAN).apply {
            putInt(legacy)
            putInt(version)
            putInt(contacts)
        }.array()

    @Test
    fun `nodes dat is validated in both formats`() {
        assertTrue(isValidNodesDat(nodesDat(0, 2, 200)))
        assertTrue(isValidNodesDat(nodesDat(200, 0, 0)))
        assertFalse(isValidNodesDat(nodesDat(0, 9, 200)))
        assertFalse(isValidNodesDat(ByteArray(16)))
    }

    @Test
    fun `a whole stream within the deadline is returned`() {
        val data = ByteArray(40_000) { it.toByte() }
        assertArrayEquals(
            data,
            readAllWithDeadline(ByteArrayInputStream(data), deadlineNanos = 100L, nanoTime = { 0L }),
        )
    }

    @Test
    fun `a stream trickling past the deadline is abandoned`() {
        var now = 0L
        val trickle = object : InputStream() {
            override fun read(): Int = 1
            override fun read(b: ByteArray, off: Int, len: Int): Int {
                now += 10L
                b[off] = 1
                return 1
            }
        }
        assertNull(readAllWithDeadline(trickle, deadlineNanos = 100L, nanoTime = { now }))
    }

    @Test
    fun `a response over the byte cap is abandoned, one at the cap is not`() {
        val data = ByteArray(1000)
        assertNull(
            readAllWithDeadline(ByteArrayInputStream(data), 100L, maxBytes = 999L, nanoTime = { 0L }),
        )
        assertArrayEquals(
            data,
            readAllWithDeadline(ByteArrayInputStream(data), 100L, maxBytes = 1000L, nanoTime = { 0L }),
        )
    }

    // --- Base folder -----------------------------------------------------------------

    @Test
    fun `only a real choice is pinned, not the internal fallback`() {
        assertTrue(shouldPersistBaseDir(persistedPath = null, externalPath = "/ext"))
        assertFalse(shouldPersistBaseDir(persistedPath = null, externalPath = null))
        assertFalse(shouldPersistBaseDir(persistedPath = "/ext", externalPath = "/ext"))
    }

    private fun baseDir(
        persisted: String? = null,
        available: Boolean = true,
        external: String? = "/ext",
        internalHasData: Boolean = false,
        externalHasData: Boolean = false,
    ) = resolveBaseDirPath(persisted, available, external, "/int", internalHasData, externalHasData)

    @Test
    fun `the persisted choice wins over whatever is available now`() {
        assertEquals("/int", baseDir(persisted = "/int"))
        assertEquals("/ext", baseDir(persisted = "/ext", external = null))
    }

    @Test
    fun `persisted storage gone means no daemon, not an empty fallback`() {
        assertNull(baseDir(persisted = "/ext", available = false))
    }

    @Test
    fun `first run prefers external, internal without it`() {
        assertEquals("/ext", baseDir())
        assertEquals("/int", baseDir(external = null))
    }

    @Test
    fun `data written internally while external was missing stays there`() {
        assertEquals("/int", baseDir(internalHasData = true))
        assertEquals("/ext", baseDir(internalHasData = true, externalHasData = true))
    }

    // --- amule.conf ------------------------------------------------------------------

    private val deadLines = listOf(
        "ICHEnabled=",
        "IsClientCryptLayerRequested=",
        "IsServerCryptLayerTCPRequested=",
        "IsServerCryptLayerUDPRequested=",
    )

    private val ecDigest = "0123456789abcdef0123456789abcdef"

    private fun freshConf() = initialAmuleConf(
        tempDirPath = "/t",
        incomingDirPath = "/i",
        amuleapiPath = "/lib/libamuleapi.so",
        apiHost = "127.0.0.1",
        apiPort = 4713,
        ecPort = 4712,
        tcpPort = 4662,
        udpPort = 4672,
        ecPasswordDigest = ecDigest,
    )

    @Test
    fun `a fresh conf takes its ports from the configuration`() {
        val conf = initialAmuleConf("/t", "/i", "/lib/libamuleapi.so", "127.0.0.1", 6001, 6002, 6003, 6004, ecDigest)
        listOf("\nHttpPort=6001\n", "\nECPort=6002\n", "\nPort=6003\n", "\nUDPPort=6004\n")
            .forEach { assertTrue(it, conf.contains(it)) }
    }

    @Test
    fun `a fresh conf uses only keys the binary reads`() {
        val conf = freshConf()
        deadLines.forEach { assertFalse(it, conf.contains(it)) }
        assertTrue(conf.contains("\nICH=1\n"))
        assertTrue(conf.contains("\n[Obfuscation]\nIsClientCryptLayerSupported=1\nIsCryptLayerRequested=1\nIsClientCryptLayerRequired=0\n"))
        assertTrue(conf.contains("\nMinFreeDiskSpace=5120\n"))
        // The first and the last part before the others: that is where the preview starts.
        assertTrue(conf.contains("\nPreviewPrio=1\n"))
        assertTrue(conf.contains("\nPath=/lib/libamuleapi.so\n"))
    }

    @Test
    fun `a fresh conf survives its own migration untouched`() {
        assertEquals(freshConf(), migrateAmuleConf(freshConf(), "/lib/libamuleapi.so"))
    }

    // The conf of a previous start, from an APK installed before this one.
    private val oldConf = """
        [eMule]
        Port=4662
        UPnPEnabled=1

        [AmuleApi]
        Path=/data/app/old/lib/arm64/libamuleapi.so
    """.trimIndent() + "\n"

    @Test
    fun `the api path follows nativeLibraryDir, even with regex characters in it`() {
        val path = "/data/app/~~a\$b==/lib/libamuleapi.so"
        assertTrue(migrateAmuleConf(oldConf, path).contains("\nPath=$path\n"))
    }

    @Test
    fun `an existing conf takes the configured ports, each in its own section`() {
        val conf = """
            [eMule]
            Port=4662
            UDPPort=4672
            Nick=x

            [ExternalConnect]
            ECPort=4712

            [WebServer]
            Port=4711

            [AmuleApi]
            HttpPort=4713
            Path=/x/libamuleapi.so
        """.trimIndent() + "\n"
        val expected = """
            [eMule]
            Port=6003
            UDPPort=6004
            Nick=x

            [ExternalConnect]
            ECPort=6002

            [WebServer]
            Port=4711

            [AmuleApi]
            HttpPort=6001
            Path=/x/libamuleapi.so
        """.trimIndent() + "\n"
        assertEquals(expected, withPorts(conf, apiPort = 6001, ecPort = 6002, tcpPort = 6003, udpPort = 6004))
    }

    @Test
    fun `a missing port is added at the top of its section, as on the desktop`() {
        // Before, only the keys present were rewritten: a missing one stayed on amuled's
        // default. Without [ExternalConnect], ECPort is not added.
        assertEquals(
            "[eMule]\nUDPPort=5672\nPort=5662\nNick=x\n[AmuleApi]\nHttpPort=5713\nEnabled=1\n",
            withPorts(
                "[eMule]\nNick=x\n[AmuleApi]\nEnabled=1\n",
                apiPort = 5713, ecPort = 5712, tcpPort = 5662, udpPort = 5672,
            ),
        )
    }

    @Test
    fun `a conf already on the configured ports is left as it is`() {
        assertEquals(freshConf(), withPorts(freshConf(), apiPort = 4713, ecPort = 4712, tcpPort = 4662, udpPort = 4672))
    }

    @Test
    fun `an existing conf has amuleapi put back on the loopback`() {
        // Only the first amule.conf wrote it: a file changed later exposed the API to the network.
        assertEquals(
            "[WebServer]\nBindAddress=0.0.0.0\n[AmuleApi]\nBindAddress=127.0.0.1\nHttpPort=4713\n",
            withApiBindAddress(
                "[WebServer]\nBindAddress=0.0.0.0\n[AmuleApi]\nBindAddress=0.0.0.0\nHttpPort=4713\n",
                "127.0.0.1",
            ),
        )
        assertEquals(
            "[AmuleApi]\nBindAddress=127.0.0.1\nEnabled=1\n",
            withApiBindAddress("[AmuleApi]\nEnabled=1\n", "127.0.0.1"),
        )
        assertEquals(freshConf(), withApiBindAddress(freshConf(), "127.0.0.1"))
    }

    @Test
    fun `the first conf names the aMule version of amule_release properties`() {
        // The tests run in the module's folder, packages/amule_engine/android.
        val release = java.util.Properties().apply {
            java.io.File("../amule_release.properties").inputStream().use { load(it) }
        }
        val version = release.getProperty("version")
        assertEquals(version, BuildConfig.AMULE_VERSION)
        assertTrue(freshConf().contains("\nAppVersion=$version\n"))
    }

    @Test
    fun `internal upnp stays off`() {
        assertTrue(migrateAmuleConf(oldConf, "/x/libamuleapi.so").contains("\nUPnPEnabled=0\n"))
    }

    // --- Export ----------------------------------------------------------------------

    @Test
    fun `a copy runs to the end unless cancelled`() {
        val out = ByteArrayOutputStream()
        val data = ByteArray(200_000) { it.toByte() }
        assertTrue(copyUnlessCancelled(ByteArrayInputStream(data), out) { false })
        assertArrayEquals(data, out.toByteArray())
    }

    @Test
    fun `a cancelled copy stops partway`() {
        val out = ByteArrayOutputStream()
        var checks = 0
        val finished = copyUnlessCancelled(ByteArrayInputStream(ByteArray(200_000)), out) {
            ++checks > 1
        }
        assertFalse(finished)
        assertTrue(out.size() in 1 until 200_000)
    }

    @Test
    fun `no entry means a new one`() {
        assertEquals(ExportAction.InsertNew, chooseExportAction(emptyList(), 100L) { ContentComparison.IDENTICAL })
    }

    @Test
    fun `a complete copy of the same size is adopted, not duplicated`() {
        assertEquals(
            ExportAction.AlreadyExported(1),
            chooseExportAction(listOf(ExistingExport(1, false, 100L)), 100L) { ContentComparison.IDENTICAL },
        )
    }

    @Test
    fun `an interrupted copy is reused, even if it reached full size`() {
        assertEquals(
            ExportAction.OverwritePending(7),
            chooseExportAction(listOf(ExistingExport(7, true, 40L)), 100L) { ContentComparison.IDENTICAL },
        )
        assertEquals(
            ExportAction.OverwritePending(7),
            chooseExportAction(listOf(ExistingExport(7, true, 100L)), 100L) { ContentComparison.IDENTICAL },
        )
    }

    @Test
    fun `a complete copy wins over a stray pending one`() {
        assertEquals(
            ExportAction.AlreadyExported(8),
            chooseExportAction(
                listOf(ExistingExport(7, true, 40L), ExistingExport(8, false, 100L)),
                100L,
            ) { ContentComparison.IDENTICAL },
        )
    }

    @Test
    fun `a different complete file with the same name is not overwritten`() {
        assertEquals(
            ExportAction.InsertNew,
            chooseExportAction(listOf(ExistingExport(1, false, 999L)), 100L) { ContentComparison.IDENTICAL },
        )
    }

    @Test
    fun `room for an export needs the file plus a margin, unknown space is tried`() {
        val mib = 1024L * 1024L
        assertFalse(hasRoomForExport(100 * mib, 100 * mib))
        assertTrue(hasRoomForExport(100 * mib, 164 * mib))
        assertTrue(hasRoomForExport(100 * mib, 0L))
    }

    @Test
    fun `export retries back off and an idle loop stays at 5 seconds`() {
        assertEquals(5L, exportDelaySeconds(0))
        assertEquals(10L, exportDelaySeconds(1))
        assertEquals(20L, exportDelaySeconds(2))
        assertEquals(900L, exportDelaySeconds(10))
        assertEquals(900L, exportDelaySeconds(500))
    }

    @Test
    fun `the signature keeps the format of the existing ledgers`() {
        assertEquals("a.iso:12:34", exportSignature("a.iso", 12L, 34L))
    }

    // --- Wi-Fi only ------------------------------------------------------------------

    @Test
    fun `wifi only on a metered network suspends, once`() {
        assertEquals(NetworkAction.SUSPEND_NOW, decideNetworkAction(true, unmetered = false, suspended = false))
        assertEquals(NetworkAction.NONE, decideNetworkAction(true, unmetered = false, suspended = true))
    }

    @Test
    fun `an unmetered network resumes, and leaves a running engine alone`() {
        assertEquals(NetworkAction.RESUME, decideNetworkAction(true, unmetered = true, suspended = true))
        assertEquals(NetworkAction.NONE, decideNetworkAction(true, unmetered = true, suspended = false))
    }

    @Test
    fun `no network changes nothing while wifi only is on`() {
        assertEquals(NetworkAction.NONE, decideNetworkAction(true, unmetered = null, suspended = true))
        assertEquals(NetworkAction.NONE, decideNetworkAction(true, unmetered = null, suspended = false))
    }

    @Test
    fun `turning wifi only off resumes on any network, even none`() {
        assertEquals(NetworkAction.RESUME, decideNetworkAction(false, unmetered = false, suspended = true))
        assertEquals(NetworkAction.RESUME, decideNetworkAction(false, unmetered = null, suspended = true))
        assertEquals(NetworkAction.NONE, decideNetworkAction(false, unmetered = false, suspended = false))
    }

    @Test
    fun `a suspended engine is never started, whatever else is true`() {
        for (wanted in listOf(true, false)) {
            for (alive in listOf(true, false)) {
                for (binaries in listOf(true, false)) {
                    for (storage in listOf(true, false)) {
                        assertEquals(
                            StartDecision.SKIP,
                            decideStart(wanted, alive, binaries, storage, suspended = true),
                        )
                    }
                }
            }
        }
    }

    @Test
    fun `leaving because of the network is no crash, at any point of the backoff`() {
        for (failures in listOf(0, 1, 5, 10, 11)) {
            assertEquals(RespawnPlan.None, planRespawn(true, failures, 500L, suspended = true))
            assertEquals(RespawnPlan.None, planRespawn(true, failures, 120_000L, suspended = true))
        }
    }

    @Test
    fun `the phase says waiting for wifi only while the engine is wanted`() {
        assertEquals(EnginePhase.WAITING_FOR_WIFI, enginePhaseOf(true, false, true, null))
        // The process is still exiting: the phase already tells the truth of now.
        assertEquals(EnginePhase.WAITING_FOR_WIFI, enginePhaseOf(true, true, true, null))
        // A user stop and giving up count more than the network.
        assertEquals(EnginePhase.STOPPED, enginePhaseOf(false, false, true, null))
        assertEquals(EnginePhase.FAILED, enginePhaseOf(false, false, true, EngineFailure.GAVE_UP))
    }

    @Test
    fun `the phase tells starting, running, stopped and failed apart`() {
        assertEquals(EnginePhase.STARTING, enginePhaseOf(true, false, false, null))
        assertEquals(EnginePhase.RUNNING, enginePhaseOf(true, true, false, null))
        assertEquals(EnginePhase.STOPPED, enginePhaseOf(false, false, false, null))
        assertEquals(EnginePhase.FAILED, enginePhaseOf(false, false, false, EngineFailure.MISSING_BINARIES))
    }

    // --- Credentials -----------------------------------------------------------------

    private fun fakeRandom(fill: Int): (Int) -> ByteArray = { size -> ByteArray(size) { fill.toByte() } }

    @Test
    fun `new secrets have the shape amuled and amuleapi expect`() {
        val secrets = newSecrets(fakeRandom(0xAB))
        assertEquals("ab".repeat(32), secrets.apiPassword)
        assertEquals("ab".repeat(16), secrets.ecPasswordDigest)
        assertFalse(secrets.apiApplied)
        assertEquals("ab".repeat(8), secrets.pcpNonceSeed)
    }

    @Test
    fun `secrets survive a round trip, applied flag and PCP seed included`() {
        val secrets = newSecrets(fakeRandom(1)).copy(apiApplied = true)
        val text = serializeSecrets(secrets)
        // The seed must come from the file, not be generated again: fakeRandom(2) would differ.
        assertEquals(secrets, parseSecrets(text, fakeRandom(2)))
        assertEquals(text, serializeSecrets(checkNotNull(parseSecrets(text, fakeRandom(2)))))
    }

    @Test
    fun `a secrets file from before the PCP seed keeps its secrets and gets a seed to save`() {
        val old = "api=abc\nec=${"0".repeat(32)}\napplied=true\n"
        val parsed = checkNotNull(parseSecrets(old, fakeRandom(0xCD)))
        assertEquals("abc", parsed.apiPassword)
        assertTrue(parsed.apiApplied)
        assertEquals("cd".repeat(8), parsed.pcpNonceSeed)
        // What the store compares to decide that the file must be written again.
        assertNotEquals(old, serializeSecrets(parsed))
        val malformed = "api=abc\nec=${"0".repeat(32)}\napplied=true\npcp=xyz\n"
        assertEquals("cd".repeat(8), parseSecrets(malformed, fakeRandom(0xCD))?.pcpNonceSeed)
    }

    @Test
    fun `an upgraded secrets file that cannot be saved is reported, not thrown`() {
        val old = "api=abc\nec=${"0".repeat(32)}\napplied=true\n"
        val parsed = checkNotNull(parseSecrets(old, fakeRandom(0xCD)))
        val failure = IOException("disk full")
        assertEquals(failure, saveUpgradedSecrets(old, parsed) { throw failure })
        val saved = mutableListOf<AmuleSecrets>()
        assertNull(saveUpgradedSecrets(old, parsed) { saved += it })
        assertEquals(listOf(parsed), saved)
        // A file already up to date is not written again.
        assertNull(saveUpgradedSecrets(serializeSecrets(parsed), parsed) { throw failure })
    }

    @Test
    fun `a mutilated secrets file is unreadable, not half trusted`() {
        assertNull(parseSecrets("", fakeRandom(1)))
        assertNull(parseSecrets("api=abc\n", fakeRandom(1)))
        assertNull(parseSecrets("api=\nec=${"0".repeat(32)}\n", fakeRandom(1)))
        assertNull(parseSecrets("api=abc\nec=not-a-digest\n", fakeRandom(1)))
    }

    @Test
    fun `regenerated secrets with a passwords file still get the new password`() {
        assertTrue(adminPasswordNeedsApplying(passwordsFileHasContent = true, apiApplied = false))
    }

    @Test
    fun `a wiped passwords file is written again, an applied one is left alone`() {
        assertTrue(adminPasswordNeedsApplying(passwordsFileHasContent = false, apiApplied = true))
        assertFalse(adminPasswordNeedsApplying(passwordsFileHasContent = true, apiApplied = true))
    }

    @Test
    fun `the old fixed EC password is replaced and nothing else moves`() {
        val old = """
            [eMule]
            TempDir=/t/Temp

            [ExternalConnect]
            AcceptExternalConnections=1
            ECAddress=127.0.0.1
            ECPort=4712
            ECPassword=63a9f0ea7bb98050796b649e85481845
        """.trimIndent() + "\n"

        val migrated = withEcCredentials(old, ecDigest)

        assertFalse(migrated.contains("63a9f0ea7bb98050796b649e85481845"))
        assertEquals(old.replace("63a9f0ea7bb98050796b649e85481845", ecDigest), migrated)
    }

    @Test
    fun `the migration is idempotent and restores the loopback address`() {
        val conf = "[ExternalConnect]\nECAddress=0.0.0.0\nECPassword=$ecDigest\n"
        val once = withEcCredentials(conf, ecDigest)
        assertTrue(once.contains("\nECAddress=127.0.0.1\n"))
        assertEquals(once, withEcCredentials(once, ecDigest))
    }

    @Test
    fun `a conf without an EC password gets one`() {
        val conf = "[ExternalConnect]\nECPort=4712\n"
        assertTrue(withEcCredentials(conf, ecDigest).contains("\nECPassword=$ecDigest\n"))
    }

    @Test
    fun `a fresh conf carries the install secret and not the old default`() {
        assertTrue(freshConf().contains("\nECPassword=$ecDigest\n"))
        assertFalse(freshConf().contains("63a9f0ea7bb98050796b649e85481845"))
        assertEquals(freshConf(), withEcCredentials(freshConf(), ecDigest))
    }

    // --- Ledger ----------------------------------------------------------------------

    @Test
    fun `a line without an uri is not ours`() {
        assertNull(parseLedgerLine("film.mkv:700:123"))
        assertNull(parseLedgerLine("film.mkv:700:123\tnon-un-uri\tvideo/mp4"))
    }

    @Test
    fun `a new ledger line round trips with uri and mime`() {
        val entry = LedgerEntry("a.mp4", 5L, 6L, "content://media/external/downloads/9", "video/mp4")
        assertEquals(entry, parseLedgerLine(formatLedgerLine(entry)))
    }

    @Test
    fun `a new ledger line without a known mime round trips`() {
        val entry = LedgerEntry("a.xyz", 5L, 6L, "content://media/external/downloads/9", null)
        assertEquals(entry, parseLedgerLine(formatLedgerLine(entry)))
    }

    @Test
    fun `colons and tabs in a name do not break the line`() {
        assertEquals("a:b:c.mp4", parseLedgerLine("a:b:c.mp4:7:8\tcontent://x/1\t")?.name)
        val entry = LedgerEntry("a\tb:c.mp4", 7L, 8L, "content://x/1", "video/mp4")
        assertEquals(entry, parseLedgerLine(formatLedgerLine(entry)))
    }

    @Test
    fun `a line cut in half by a kill is skipped`() {
        assertNull(parseLedgerLine(""))
        assertNull(parseLedgerLine("film.mkv"))
        assertNull(parseLedgerLine("film.mkv:700"))
        assertNull(parseLedgerLine("film.mkv:7x0:123"))
    }

    // --- Export state ----------------------------------------------------------------

    @Test
    fun `the ledger says exported, and opening follows the file type`() {
        val views = exportViews(
            listOf(
                LedgerEntry("a.mp4", 1L, 1L, "content://x/1", null),
                LedgerEntry("b.apk", 2L, 2L, "content://x/2", "application/vnd.android.package-archive"),
            ),
            emptyMap(),
        )
        assertEquals(
            listOf(
                ExportView("a.mp4", 1L, ExportPhase.EXPORTED, canOpen = true),
                ExportView("b.apk", 2L, ExportPhase.EXPORTED, canOpen = false),
            ),
            views,
        )
    }

    @Test
    fun `what is happening now wins over an old line for the same file`() {
        val views = exportViews(
            listOf(LedgerEntry("a.mp4", 1L, 1L, "content://x/1", "video/mp4")),
            mapOf(("a.mp4" to 1L) to ExportPhase.FAILED_NO_SPACE),
        )
        assertEquals(listOf(ExportView("a.mp4", 1L, ExportPhase.FAILED_NO_SPACE, canOpen = false)), views)
    }

    @Test
    fun `same name with another size is another file`() {
        val views = exportViews(
            listOf(LedgerEntry("a.mp4", 1L, 1L, "content://x/1", null)),
            mapOf(("a.mp4" to 2L) to ExportPhase.PENDING),
        )
        assertEquals(2, views.size)
    }

    // --- Opening ---------------------------------------------------------------------

    @Test
    fun `installers and programs are never opened, however they are spelled`() {
        for (name in listOf("a.apk", "a.APK", "film.mp4.apk", "a.apk ", "a.apk.", "a.xapk", "a.apks", "a.exe", "a.sh")) {
            assertFalse(name, canOpenFile(name, null))
        }
    }

    @Test
    fun `a package archive by type is refused even with another name`() {
        assertFalse(canOpenFile("film.mp4", "application/vnd.android.package-archive"))
    }

    @Test
    fun `a page or an svg by type is refused even with another name`() {
        for (mime in listOf("text/html", "application/xhtml+xml", "image/svg+xml", "TEXT/HTML; charset=utf-8")) {
            assertFalse(mime, canOpenFile("film.mp4", mime))
        }
        assertTrue(canOpenFile("film.mp4", "video/mp4"))
    }

    @Test
    fun `ordinary files can be opened, and an apk in the middle of a name is not an apk`() {
        for (name in listOf("a.mp4", "a.pdf", "a.apk.mp4", "senza-estensione", "a.ZIP")) {
            assertTrue(name, canOpenFile(name, null))
        }
    }

    @Test
    fun `the mime comes from the extension, lowercase, and is absent when unknown`() {
        val lookup = { extension: String -> if (extension == "mp4") "video/mp4" else null }
        assertEquals("video/mp4", mimeTypeFor("FILM.MP4", lookup))
        assertNull(mimeTypeFor("a.xyz", lookup))
        assertNull(mimeTypeFor("senza-estensione", lookup))
    }

    @Test
    fun `a full disk is recognised through the cause chain`() {
        assertTrue(isNoSpaceError(java.io.IOException("write failed: ENOSPC (No space left on device)")))
        assertTrue(isNoSpaceError(RuntimeException("x", java.io.IOException("No space left on device"))))
        assertFalse(isNoSpaceError(java.io.IOException("EACCES")))
    }

    @Test
    fun `a file ready notification never takes the service notification id`() {
        val signature = "a.mp4:1:1"
        val reserved = signature.hashCode() and Int.MAX_VALUE
        assertTrue(fileReadyNotificationId(signature, reserved) != reserved)
        assertEquals(reserved, fileReadyNotificationId(signature, reserved + 1))
    }

    // --- Unstable Wi-Fi ----------------------------------------------------------------

    private fun network(unmetered: Boolean?, alive: Boolean = true, pending: Boolean = false, wifiOnly: Boolean = true) =
        decideNetworkAction(wifiOnly, unmetered, suspended = false, engineAlive = alive, suspendPending = pending)

    @Test
    fun `a running engine waits before stopping, once`() {
        assertEquals(NetworkAction.SUSPEND_LATER, network(unmetered = false))
        assertEquals(NetworkAction.NONE, network(unmetered = false, pending = true))
    }

    @Test
    fun `an engine that is not running is suspended at once, without spending data to start`() {
        assertEquals(NetworkAction.SUSPEND_NOW, network(unmetered = false, alive = false))
    }

    @Test
    fun `wifi coming back within the wait cancels the stop`() {
        assertEquals(NetworkAction.CANCEL_PENDING, network(unmetered = true, pending = true))
    }

    @Test
    fun `switching wifi only off within the wait cancels the stop`() {
        assertEquals(NetworkAction.CANCEL_PENDING, network(unmetered = false, pending = true, wifiOnly = false))
    }

    @Test
    fun `no network within the wait changes nothing, and at expiry does not stop`() {
        assertEquals(NetworkAction.NONE, network(unmetered = null, pending = true))
        assertEquals(NetworkAction.NONE, decideNetworkAction(true, null, suspended = false))
    }

    @Test
    fun `the wait is short and declared`() {
        assertEquals(15_000L, SUSPEND_GRACE_MS)
    }

    // --- User stop -------------------------------------------------------------------

    @Test
    fun `opening the app respects a user stop and retries everything else`() {
        assertFalse(shouldStartOnResume(stoppedByUser = true))
        assertTrue(shouldStartOnResume(stoppedByUser = false))
    }

    private fun startCommand(
        foregroundDenied: Boolean = false,
        hasConfig: Boolean = true,
        isStopAction: Boolean = false,
        isStopSharingAction: Boolean = false,
        isServeAction: Boolean = false,
        stoppedByUser: Boolean = false,
        sharingWanted: Boolean = false,
        isStickyRestart: Boolean = false,
        engineWasWanted: Boolean = true,
    ) = decideStartCommand(
        foregroundDenied,
        hasConfig,
        isStopAction,
        isStopSharingAction,
        isServeAction,
        stoppedByUser,
        sharingWanted,
        isStickyRestart,
        engineWasWanted,
    )

    @Test
    fun `a service denied the foreground ignores every command`() {
        assertEquals(StartCommandDecision.IGNORE, startCommand(foregroundDenied = true, isStopAction = true))
        assertEquals(StartCommandDecision.IGNORE, startCommand(foregroundDenied = true, hasConfig = false))
    }

    @Test
    fun `a stop is a stop, with or without a config`() {
        // Without a configuration SERVICE_REFUSED came back and the choice was not written: the
        // app coming back restarted the engine the person had stopped.
        assertEquals(StartCommandDecision.STOP_BY_USER, startCommand(isStopAction = true))
        assertEquals(StartCommandDecision.STOP_BY_USER, startCommand(isStopAction = true, hasConfig = false))
    }

    @Test
    fun `a start with no config is refused, even after a user stop`() {
        assertEquals(StartCommandDecision.REFUSE_NO_CONFIG, startCommand(hasConfig = false))
        assertEquals(StartCommandDecision.REFUSE_NO_CONFIG, startCommand(hasConfig = false, stoppedByUser = true))
    }

    @Test
    fun `a sticky restart after a user stop stays stopped`() {
        assertEquals(StartCommandDecision.STAY_STOPPED, startCommand(stoppedByUser = true))
    }

    @Test
    fun `a start with a config and no user stop starts`() {
        assertEquals(StartCommandDecision.START, startCommand())
    }

    @Test
    fun `sharing turned on again after a user stop comes back only to serve`() {
        // §5.2: the stop action turns sharing off, and a sticky restart afterwards stays stopped. If the
        // person turns it back on from the settings, the restart comes back only to serve.
        assertEquals(StartCommandDecision.STAY_STOPPED, startCommand(isStickyRestart = true, stoppedByUser = true, sharingWanted = false))
        assertEquals(StartCommandDecision.SERVE_ONLY, startCommand(isStickyRestart = true, stoppedByUser = true, sharingWanted = true))
    }

    @Test
    fun `a sticky restart starts the engine only if it was wanted`() {
        // The sharing-only service is sticky: its restart, with the engine given up or never
        // asked for, started amuled.
        assertEquals(
            StartCommandDecision.SERVE_ONLY,
            startCommand(isStickyRestart = true, engineWasWanted = false, sharingWanted = true),
        )
        assertEquals(StartCommandDecision.STAY_STOPPED, startCommand(isStickyRestart = true, engineWasWanted = false))
        assertEquals(StartCommandDecision.START, startCommand(isStickyRestart = true, engineWasWanted = true))
        // A start asked for by the app (explicit intent) starts anyway.
        assertEquals(StartCommandDecision.START, startCommand(engineWasWanted = false))
    }

    @Test
    fun `a serve action never starts the engine and never reports a refused start`() {
        assertEquals(StartCommandDecision.SERVE_ONLY, startCommand(isServeAction = true))
        assertEquals(StartCommandDecision.SERVE_ONLY, startCommand(isServeAction = true, stoppedByUser = true))
        // Without a configuration it only stops: nobody asked for the engine, no refusal to report.
        assertEquals(StartCommandDecision.STAY_STOPPED, startCommand(isServeAction = true, hasConfig = false))
    }

    @Test
    fun `stop sharing comes before every other command but a denied foreground`() {
        assertEquals(
            StartCommandDecision.STOP_SHARING,
            startCommand(isStopSharingAction = true, isStopAction = true, hasConfig = false),
        )
        assertEquals(StartCommandDecision.IGNORE, startCommand(foregroundDenied = true, isStopSharingAction = true))
    }

    @Test
    fun `a user stop is never sticky, because it stops sharing too`() {
        // Before, sharing survived the stop action: the service stayed sticky, and the phone seemed
        // never to close the app.
        assertFalse(startCommandSticky(StartCommandDecision.STOP_BY_USER, engineWanted = false))
        assertFalse(startCommandSticky(StartCommandDecision.STOP_BY_USER, engineWanted = true))
    }

    @Test
    fun `stopping sharing keeps the service sticky only while the engine is wanted`() {
        assertTrue(startCommandSticky(StartCommandDecision.STOP_SHARING, engineWanted = true))
        assertFalse(startCommandSticky(StartCommandDecision.STOP_SHARING, engineWanted = false))
        assertTrue(startCommandSticky(StartCommandDecision.SERVE_ONLY, engineWanted = false))
        assertTrue(startCommandSticky(StartCommandDecision.START, engineWanted = true))
        for (decision in listOf(StartCommandDecision.IGNORE, StartCommandDecision.REFUSE_NO_CONFIG, StartCommandDecision.STAY_STOPPED)) {
            assertFalse(decision.name, startCommandSticky(decision, engineWanted = true))
        }
    }

    @Test
    fun `turning sharing on with the engine not wanted sends a sticky serve command`() {
        // Turned back on during a user stop, sharing stayed under its non-sticky
        // command: once killed, the service did not come back.
        assertTrue(sharingEnableServes(serviceForeground = true, engineWanted = false))
        assertTrue(sharingEnableServes(serviceForeground = false, engineWanted = false))
        assertTrue(sharingEnableServes(serviceForeground = false, engineWanted = true))
        assertFalse(sharingEnableServes(serviceForeground = true, engineWanted = true))
    }

    // --- Removing the mappings -------------------------------------------------------

    @Test
    fun `every exit removes the mappings when the engine is no longer wanted`() {
        // Before, only the user's stop removed them: after giving up or the service closing,
        // the lease-0 mappings stayed on the router forever.
        for (exit in listOf(EngineExit.USER_STOP, EngineExit.GAVE_UP, EngineExit.SERVICE_DESTROYED)) {
            assertTrue(exit.name, removesPortMappings(exit, engineWanted = false))
            assertFalse(exit.name, removesPortMappings(exit, engineWanted = true))
        }
    }

    @Test
    fun `a suspension for the network removes the mappings although the engine is wanted`() {
        assertTrue(removesPortMappings(EngineExit.NETWORK_SUSPENSION, engineWanted = true))
    }

    @Test
    fun `a user stop reads as stopped, not as failed`() {
        assertEquals(EnginePhase.STOPPED, enginePhaseOf(false, false, false, null))
    }

    // --- Notifications ---------------------------------------------------------------

    @Test
    fun `we ask only once and only where android has a dialog`() {
        assertEquals(NotificationState.GRANTED, notificationStateOf(true, true, true))
        assertEquals(NotificationState.CAN_ASK, notificationStateOf(false, true, false))
        assertEquals(NotificationState.DENIED, notificationStateOf(false, true, true))
        assertEquals(NotificationState.DENIED, notificationStateOf(false, false, false))
    }

    // --- Same name, same size, other content -------------------------------------------

    @Test
    fun `a same size copy with other bytes is another file, and gets its own copy`() {
        var asked = 0
        val action = chooseExportAction(listOf(ExistingExport(1, false, 100L)), 100L) { asked++; ContentComparison.DIFFERENT }
        assertEquals(ExportAction.InsertNew, action)
        assertEquals(1, asked)
    }

    @Test
    fun `among several same size copies the one with the same bytes is adopted`() {
        val action = chooseExportAction(
            listOf(ExistingExport(1, false, 100L), ExistingExport(2, false, 100L)),
            100L,
        ) { if (it == 2L) ContentComparison.IDENTICAL else ContentComparison.DIFFERENT }
        assertEquals(ExportAction.AlreadyExported(2), action)
    }

    @Test
    fun `other sizes are not even read`() {
        chooseExportAction(listOf(ExistingExport(1, false, 999L)), 100L) { throw AssertionError("read") }
    }

    private class Trickle(bytes: ByteArray, private val chunk: Int) : InputStream() {
        private val source = ByteArrayInputStream(bytes)
        override fun read(): Int = source.read()
        override fun read(b: ByteArray, off: Int, len: Int): Int = source.read(b, off, minOf(len, chunk))
    }

    @Test
    fun `equal bytes compare equal however they are split`() {
        val bytes = ByteArray(200_000) { it.toByte() }
        assertTrue(sameBytes(Trickle(bytes, 7), Trickle(bytes, 4096)))
    }

    @Test
    fun `one different byte or one byte more is another file`() {
        val bytes = ByteArray(200_000) { it.toByte() }
        val other = bytes.clone().also { it[199_999] = (it[199_999] + 1).toByte() }
        assertFalse(sameBytes(ByteArrayInputStream(bytes), ByteArrayInputStream(other)))
        assertFalse(sameBytes(ByteArrayInputStream(bytes), ByteArrayInputStream(bytes + 1)))
    }

    // --- Copy state --------------------------------------------------------------------

    private fun copy(found: Boolean = true, pending: Boolean = false, trashed: Boolean = false, size: Long? = 10L) =
        liveCopyStateOf(found, pending, trashed, size, 10L)

    @Test
    fun `a copy is live only with the right size measured on the real file`() {
        assertEquals(LiveCopyState.LIVE, copy())
    }

    @Test
    fun `gone, trashed or another size is certainly absent`() {
        assertEquals(LiveCopyState.ABSENT, copy(found = false))
        assertEquals(LiveCopyState.ABSENT, copy(trashed = true))
        assertEquals(LiveCopyState.ABSENT, copy(size = 9L))
    }

    @Test
    fun `any doubt is uncertain, and never redoes a copy`() {
        assertEquals(LiveCopyState.UNCERTAIN, copy(pending = true))
        assertEquals(LiveCopyState.UNCERTAIN, copy(size = null))
    }

    @Test
    fun `the periodic check redoes a copy at most once an hour`() {
        assertTrue(canReexport(null, 5L))
        assertFalse(canReexport(0L, 59L * 60L * 1000L))
        assertTrue(canReexport(0L, 60L * 60L * 1000L))
    }

    // --- Names and types ---------------------------------------------------------------

    @Test
    fun `a hidden name becomes visible, and nomedia cannot hide the gallery`() {
        assertEquals("nomedia", exportDisplayName(".nomedia"))
        assertEquals("film.mp4", exportDisplayName("film.mp4"))
        assertEquals("file", exportDisplayName("..."))
    }

    @Test
    fun `the MediaStore name is the one MediaProvider stores, FAT-invalid chars as underscores`() {
        // MediaProvider rewrites these on insert: a lookup by the raw name would never find the copy.
        assertEquals("a_ b_ c_ d_ e_ f_ g_ h_ i_.mkv", mediaStoreDisplayName("a: b? c* d\" e< f> g| h\\ i/.mkv"))
        assertEquals("tab_bell_del_.mp4", mediaStoreDisplayName("tab\tbell\u0007del\u007F.mp4"))
        assertEquals("Film (2024) [ITA-ENG] àèé.mkv", mediaStoreDisplayName("Film (2024) [ITA-ENG] àèé.mkv"))
        assertEquals("nomedia", mediaStoreDisplayName(".nomedia"))
    }

    @Test
    fun `a MediaStore name over 255 bytes loses its middle, as MediaProvider trims it`() {
        val name = mediaStoreDisplayName("a".repeat(150) + "è".repeat(100) + ".mkv")
        assertTrue(name.toByteArray(Charsets.UTF_8).size <= 255)
        assertTrue(name.startsWith("a".repeat(50)))
        assertTrue(name.endsWith("è.mkv"))
        assertTrue("..." in name)
        assertEquals("x".repeat(255), mediaStoreDisplayName("x".repeat(255)))
    }

    @Test
    fun `pages that run scripts are not opened from here`() {
        for (name in listOf("a.html", "a.HTM", "a.xhtml", "a.xht", "a.shtml", "a.svg", "a.svgz", "a.mht", "a.mhtml")) {
            assertFalse(name, canOpenFile(name, null))
        }
    }

    // --- Unverifiable comparison -------------------------------------------------------

    @Test
    fun `an unreadable same size copy creates nothing, not even over a stray pending one`() {
        assertEquals(
            ExportAction.CannotVerify,
            chooseExportAction(listOf(ExistingExport(1, false, 100L)), 100L) { ContentComparison.UNVERIFIABLE },
        )
        assertEquals(
            ExportAction.CannotVerify,
            chooseExportAction(
                listOf(ExistingExport(7, true, 40L), ExistingExport(1, false, 100L)),
                100L,
            ) { ContentComparison.UNVERIFIABLE },
        )
    }

    @Test
    fun `an identical copy is adopted even if another one is unreadable`() {
        assertEquals(
            ExportAction.AlreadyExported(2),
            chooseExportAction(
                listOf(ExistingExport(1, false, 100L), ExistingExport(2, false, 100L)),
                100L,
            ) { if (it == 2L) ContentComparison.IDENTICAL else ContentComparison.UNVERIFIABLE },
        )
    }

    // --- Verdict before deleting the original ------------------------------------------

    @Test
    fun `confirmed only when the copy is still there after the comparison`() {
        assertEquals(
            ExportVerdict.CONFIRMED,
            exportVerdict(LiveCopyState.LIVE, ContentComparison.IDENTICAL, LiveCopyState.LIVE),
        )
    }

    @Test
    fun `a copy deleted during the comparison is missing, and the row goes`() {
        val verdict = exportVerdict(LiveCopyState.LIVE, ContentComparison.IDENTICAL, LiveCopyState.ABSENT)
        assertEquals(ExportVerdict.COPY_MISSING, verdict)
        assertTrue(verdict.dropsLedgerRow)
    }

    @Test
    fun `any doubt after the comparison is unverifiable, and the row stays`() {
        for (after in listOf(LiveCopyState.UNCERTAIN, null)) {
            val verdict = exportVerdict(LiveCopyState.LIVE, ContentComparison.IDENTICAL, after)
            assertEquals(ExportVerdict.UNVERIFIABLE, verdict)
            assertFalse(verdict.dropsLedgerRow)
        }
    }

    @Test
    fun `a read error is not a difference, the row stays`() {
        val verdict = exportVerdict(LiveCopyState.LIVE, ContentComparison.UNVERIFIABLE, null)
        assertEquals(ExportVerdict.UNVERIFIABLE, verdict)
        assertFalse(verdict.dropsLedgerRow)
    }

    @Test
    fun `other bytes are a difference, and the row goes`() {
        val verdict = exportVerdict(LiveCopyState.LIVE, ContentComparison.DIFFERENT, null)
        assertEquals(ExportVerdict.CONTENT_DIFFERS, verdict)
        assertTrue(verdict.dropsLedgerRow)
    }

    @Test
    fun `before the comparison the metadata decide`() {
        assertEquals(ExportVerdict.COPY_MISSING, exportVerdict(LiveCopyState.ABSENT, null, null))
        assertEquals(ExportVerdict.UNVERIFIABLE, exportVerdict(LiveCopyState.UNCERTAIN, null, null))
    }

    // --- Before the comparison and after -------------------------------------------------

    private val ownEntry = LedgerEntry("a.mp4", 10L, 1L, "content://media/external/downloads/5", null)

    @Test
    fun `an original that is gone or resized is not the one that was copied`() {
        assertEquals(ExportCheckStart.ContentDiffers, exportCheckStart(false, ownEntry, true))
        assertEquals(ExportCheckStart.ContentDiffers, exportCheckStart(false, null, false))
    }

    @Test
    fun `only this file's own row leads to the comparison`() {
        assertEquals(ExportCheckStart.Compare(ownEntry), exportCheckStart(true, ownEntry, true))
    }

    @Test
    fun `a row of an earlier file with the same name says this one was never copied`() {
        assertEquals(ExportCheckStart.ContentDiffers, exportCheckStart(true, null, hasEntryWithSameName = true))
        assertEquals(ExportCheckStart.Unverifiable, exportCheckStart(true, null, hasEntryWithSameName = false))
    }

    @Test
    fun `a vanished copy is redone only while the original is there`() {
        val uri = "content://media/external/downloads/5"
        assertEquals(OpenExportAction.Recopy, openExportAction(LiveCopyState.ABSENT, uri, originalPresent = true))
        assertEquals(OpenExportAction.Missing, openExportAction(LiveCopyState.ABSENT, uri, originalPresent = false))
    }

    @Test
    fun `only a live copy opens, a doubt never recopies`() {
        val uri = "content://media/external/downloads/5"
        assertEquals(OpenExportAction.Open(uri), openExportAction(LiveCopyState.LIVE, uri, originalPresent = true))
        assertEquals(OpenExportAction.Missing, openExportAction(LiveCopyState.UNCERTAIN, uri, originalPresent = true))
    }

    // --- Wi-Fi only chosen by the user ---------------------------------------------------

    @Test
    fun `switching wifi only on while on mobile data stops a running engine at once`() {
        assertEquals(
            NetworkAction.SUSPEND_NOW,
            decideNetworkAction(true, unmetered = false, suspended = false, engineAlive = true, userToggled = true),
        )
        // Even with a wait already running: the choice does not wait for the wait to end.
        assertEquals(
            NetworkAction.SUSPEND_NOW,
            decideNetworkAction(true, false, suspended = false, engineAlive = true, suspendPending = true, userToggled = true),
        )
        assertEquals(NetworkAction.NONE, decideNetworkAction(true, false, suspended = true, userToggled = true))
    }

    // --- Copy started and not recorded -----------------------------------------------------

    @Test
    fun `a copy published as name (1) before the kill is adopted, not inserted again`() {
        // The entry by name is another file with the same name; ours is named `a (1).mp4`
        // and only the URI recorded at insert finds it again.
        val recorded = ExistingExport(9, isPending = false, sizeBytes = 100L)
        val sameNameOther = ExistingExport(3, isPending = false, sizeBytes = 100L)
        val action = chooseExportAction(exportCandidates(recorded, listOf(sameNameOther)), 100L) { id ->
            if (id == 9L) ContentComparison.IDENTICAL else ContentComparison.DIFFERENT
        }
        assertEquals(ExportAction.AlreadyExported(9), action)
    }

    @Test
    fun `our half copy is resumed before any other pending row`() {
        val recorded = ExistingExport(9, isPending = true, sizeBytes = 10L)
        val action = chooseExportAction(
            exportCandidates(recorded, listOf(ExistingExport(4, true, 0L), recorded)),
            100L,
        ) { ContentComparison.DIFFERENT }
        assertEquals(ExportAction.OverwritePending(9), action)
    }

    @Test
    fun `a recorded row that is gone leaves the search by name as it was`() {
        val byName = listOf(ExistingExport(4, false, 100L))
        assertEquals(byName, exportCandidates(null, byName))
    }

    @Test
    fun `a started copy no file waits for any more is stale`() {
        val waiting = LedgerEntry("a.mp4", 10L, 1L, "content://x/1", null)
        val gone = LedgerEntry("b.mp4", 20L, 2L, "content://x/2", null)
        assertEquals(listOf(gone), stalePendingExports(listOf(waiting, gone), setOf(waiting.signature)))
    }

    @Test
    fun `a pending row killed before its ledger line is an orphan, a recorded one is not`() {
        // The insert's URI can name the volume (`external_primary`) and uriOf does not: the id counts.
        val recorded = listOf("content://media/external_primary/downloads/7")
        assertEquals(listOf(9L), orphanPendingExports(listOf(7L, 9L), recorded))
    }

    @Test
    fun `without recorded copies every own pending row is an orphan`() {
        assertEquals(listOf(3L, 4L), orphanPendingExports(listOf(3L, 4L), emptyList()))
        assertEquals(emptyList<Long>(), orphanPendingExports(emptyList(), listOf("content://media/external/downloads/3")))
    }

    @Test
    fun `a recorded copy in a chosen folder never spares a MediaStore orphan with the same number`() {
        // The Downloads provider has numeric ids: `.../document/9` is not MediaStore entry 9.
        val recorded = listOf("content://com.android.providers.downloads.documents/tree/downloads/document/9")
        assertEquals(listOf(9L), orphanPendingExports(listOf(9L), recorded))
    }

    // --- Chosen folder -----------------------------------------------------------------

    private val tree = "content://com.android.externalstorage.documents/tree/primary%3AFilm"

    @Test
    fun `without a choice copies go to Download and the provider is never asked`() {
        var asked = false
        assertEquals(
            ExportDestinationKind.DOWNLOADS,
            exportDestinationOf(null, permissionHeld = false, createFailures = 0) { asked = true; true },
        )
        assertFalse(asked)
    }

    @Test
    fun `a chosen folder is used only with the permission and the folder both there`() {
        assertEquals(ExportDestinationKind.CHOSEN, exportDestinationOf(tree, permissionHeld = true, createFailures = 0) { true })
        assertEquals(
            ExportDestinationKind.CHOSEN_UNAVAILABLE,
            exportDestinationOf(tree, permissionHeld = true, createFailures = 0) { false },
        )
    }

    @Test
    fun `a lost permission falls back without asking a provider that would refuse`() {
        var asked = false
        assertEquals(
            ExportDestinationKind.CHOSEN_UNAVAILABLE,
            exportDestinationOf(tree, permissionHeld = false, createFailures = 0) { asked = true; true },
        )
        assertFalse(asked)
    }

    @Test
    fun `a folder that keeps refusing to create documents falls back like an unreachable one`() {
        // Some cloud providers grant the permission and refuse every createDocument: the folder
        // stayed in use and every copy failed with the backoff, never falling back to Download.
        val below = CHOSEN_FOLDER_MAX_CREATE_FAILURES - 1
        assertEquals(
            ExportDestinationKind.CHOSEN,
            exportDestinationOf(tree, permissionHeld = true, createFailures = below) { true },
        )
        assertEquals(
            ExportDestinationKind.CHOSEN_UNAVAILABLE,
            exportDestinationOf(tree, permissionHeld = true, createFailures = CHOSEN_FOLDER_MAX_CREATE_FAILURES) { true },
        )
    }

    @Test
    fun `a left folder keeps its permission while a copy still lives there`() {
        // Given back at once, the copies made there became unreadable: opening them reported them
        // gone, and the check before removing the original never succeeded.
        val old = "content://com.android.externalstorage.documents/tree/primary%3AVecchia"
        val other = "content://com.android.externalstorage.documents/tree/primary%3AAltra"
        val media = "content://media/external_primary/downloads/7"
        val copies = listOf("$old/document/primary%3AVecchia%2Fa.mp4", media)
        assertEquals(listOf(other), releasableTrees(listOf(old, other, tree), tree, copies))
    }

    @Test
    fun `the chosen folder is never released, even with no copy in it`() {
        assertEquals(emptyList<String>(), releasableTrees(listOf(tree), tree, emptyList()))
        assertEquals(listOf(tree), releasableTrees(listOf(tree), null, emptyList()))
    }

    @Test
    fun `a copy in a sibling folder with a longer name does not hold the shorter one`() {
        assertEquals(listOf(tree), releasableTrees(listOf(tree), null, listOf("${tree}2/document/x")))
    }

    @Test
    fun `only the media authority is MediaStore`() {
        assertTrue(isMediaStoreUri("content://media/external_primary/downloads/7"))
        assertFalse(isMediaStoreUri("$tree/document/primary%3AFilm%2Fa.mp4"))
        assertFalse(isMediaStoreUri("content://mediaprovider/x"))
    }

    @Test
    fun `a document belongs to the tree it was built from, not to a sibling with a longer name`() {
        assertTrue(belongsToTree("$tree/document/primary%3AFilm%2Fa.mp4", tree))
        assertFalse(belongsToTree("${tree}2/document/primary%3AFilm2%2Fa.mp4", tree))
    }

    @Test
    fun `a free name is kept as it is`() {
        assertEquals("film.mp4", uniqueChildName("film.mp4", listOf("altro.mp4")))
    }

    @Test
    fun `a taken name gets the first free number before the extension`() {
        assertEquals("film (1).mp4", uniqueChildName("film.mp4", listOf("film.mp4")))
        assertEquals("film (2).mp4", uniqueChildName("film.mp4", listOf("film.mp4", "film (1).mp4")))
    }

    @Test
    fun `names differing only in case collide, as on a memory card`() {
        assertEquals("Film (1).MP4", uniqueChildName("Film.MP4", listOf("film.mp4")))
        assertEquals("film (2).mp4", uniqueChildName("film.mp4", listOf("FILM.MP4", "Film (1).mp4")))
    }

    @Test
    fun `a name without an extension gets the number at the end`() {
        assertEquals("LEGGIMI (1)", uniqueChildName("LEGGIMI", listOf("leggimi")))
        assertEquals("archivio.tar (1).gz", uniqueChildName("archivio.tar.gz", listOf("archivio.tar.gz")))
    }

    @Test
    fun `only a MediaStore copy is rewritten, and only while copies go to Downloads`() {
        val media = "content://media/external_primary/downloads/7"
        val inTree = "$tree/document/primary%3AFilm%2Fa.mp4"
        val elsewhere = "content://com.android.externalstorage.documents/tree/primary%3AVecchia/document/x"
        assertEquals(PendingCopyPlan.LEAVE, pendingCopyPlan(null, tree))
        assertEquals(PendingCopyPlan.REUSE, pendingCopyPlan(media, null))
        // A document never: by now its URI may name a file of the person's.
        assertEquals(PendingCopyPlan.DISCARD, pendingCopyPlan(inTree, tree))
        // MediaStore removes it by itself as an orphan: the pending entry is replaced.
        assertEquals(PendingCopyPlan.LEAVE, pendingCopyPlan(media, tree))
        assertEquals(PendingCopyPlan.DISCARD, pendingCopyPlan(elsewhere, tree))
        assertEquals(PendingCopyPlan.DISCARD, pendingCopyPlan(inTree, null))
    }

    @Test
    fun `a stale MediaStore copy is partial only while it is still pending`() {
        val media = "content://media/external_primary/downloads/7"
        assertTrue(staleCopyIsPartial(media, mediaStorePending = true, exportedUri = null))
        assertFalse(staleCopyIsPartial(media, mediaStorePending = false, exportedUri = null))
    }

    @Test
    fun `a stale document copy is kept when the ledger already records it`() {
        // A kill between the ledger line and the cleanup: the copy is whole, deleting it would lose it.
        val document = "$tree/document/primary%3AFilm%2Fa.mp4"
        assertFalse(staleCopyIsPartial(document, mediaStorePending = false, exportedUri = document))
        assertTrue(staleCopyIsPartial(document, mediaStorePending = false, exportedUri = null))
        assertTrue(staleCopyIsPartial(document, mediaStorePending = false, exportedUri = "$tree/document/altro"))
    }

    @Test
    fun `a stale document is deleted only while it can still be our partial copy`() {
        val sourceModified = 1_700_000_000_000L
        // A half copy written after completion: it is removed.
        assertTrue(documentPlausiblyOurs(400L, sourceModified + 60_000L, 1_000L, sourceModified))
        // FAT rounds the date to 2 seconds: an immediate copy stays ours.
        assertTrue(documentPlausiblyOurs(400L, sourceModified - 2_000L, 1_000L, sourceModified))
        // Bigger than the original: not a half copy of ours.
        assertFalse(documentPlausiblyOurs(1_001L, sourceModified + 60_000L, 1_000L, sourceModified))
        // Older than the original: a file of the person's, copied with its own date.
        assertFalse(documentPlausiblyOurs(400L, sourceModified - 2_001L, 1_000L, sourceModified))
        // The provider does not tell: when in doubt nothing is deleted.
        assertFalse(documentPlausiblyOurs(null, sourceModified + 60_000L, 1_000L, sourceModified))
        assertFalse(documentPlausiblyOurs(400L, null, 1_000L, sourceModified))
    }
}
