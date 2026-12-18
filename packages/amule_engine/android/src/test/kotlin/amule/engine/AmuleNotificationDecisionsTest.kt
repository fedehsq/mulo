package amule.engine

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AmuleNotificationDecisionsTest {
    // --- When to read --------------------------------------------------------------------------

    @Test
    fun `speeds are read only while someone can see them`() {
        assertTrue(transferPollWanted(engineRunning = true, suspended = false, interactive = true, notificationsEnabled = true))
        // Each input counts on its own: any one of them off stops the reads.
        assertFalse(transferPollWanted(engineRunning = false, suspended = false, interactive = true, notificationsEnabled = true))
        assertFalse(transferPollWanted(engineRunning = true, suspended = true, interactive = true, notificationsEnabled = true))
        assertFalse(transferPollWanted(engineRunning = true, suspended = false, interactive = false, notificationsEnabled = true))
        assertFalse(transferPollWanted(engineRunning = true, suspended = false, interactive = true, notificationsEnabled = false))
    }

    // --- What to read --------------------------------------------------------------------------

    private fun statusJson(down: Long = 1_500_000, up: Long = 40_000) = JSONObject()
        .put("ec_connected", true)
        .put(
            "speeds",
            JSONObject()
                .put("download_speed_bytes_per_second", down)
                .put("upload_speed_bytes_per_second", up)
                .put("download_overhead_bytes_per_second", 8700)
                .put("upload_overhead_bytes_per_second", 1100),
        )
        .toString()

    // By default every download has an available source: the status is what decides.
    private fun downloadsJson(vararg statuses: String): String =
        downloadsOf(*statuses.map { downloadJson(it, total = 1) }.toTypedArray())

    private fun downloadJson(
        status: String,
        speed: Long = 0,
        total: Int = 0,
        transferring: Int = 0,
        unavailable: Int = 0,
    ): JSONObject = JSONObject()
        .put("name", "file.mkv")
        .put("status", status)
        .put("speed_bytes_per_second", speed)
        .put("sources", JSONObject().put("total", total).put("transferring", transferring).put("unavailable", unavailable))

    private fun downloadsOf(vararg downloads: JSONObject): String {
        val array = JSONArray()
        for ((index, download) in downloads.withIndex()) {
            array.put(download.put("hash", "%032x".format(index)))
        }
        return JSONObject().put("downloads", array).put("total", downloads.size).put("offset", 0).put("limit", 100).toString()
    }

    @Test
    fun `a sample reads the speeds of the status and counts the active downloads`() {
        assertEquals(
            TransferSample(downBps = 1_500_000, upBps = 40_000, active = 2),
            parseTransferSample(statusJson(), downloadsJson("downloading", "paused", "waiting")),
        )
    }

    @Test
    fun `only downloads that work or wait their turn are active`() {
        val active = listOf("downloading", "waiting", "hashing", "allocating", "completing")
        val inactive = listOf("paused", "stopped", "completed", "erroneous", "insufficient_disk", "something_new")
        for (status in active) {
            assertEquals(status, 1, parseTransferSample(statusJson(), downloadsJson(status))?.active)
        }
        for (status in inactive) {
            assertEquals(status, 0, parseTransferSample(statusJson(), downloadsJson(status))?.active)
        }
    }

    @Test
    fun `a download nobody has is not active, as for amule_api's downloadsInProgress`() {
        for (status in listOf("downloading", "waiting")) {
            // amuled says `downloading` even of a file with no sources and no bytes.
            assertEquals(status, 0, parseTransferSample(statusJson(), downloadsOf(downloadJson(status)))?.active)
            assertEquals(status, 0, parseTransferSample(statusJson(), downloadsOf(downloadJson(status, total = 2, unavailable = 2)))?.active)
            assertEquals(status, 1, parseTransferSample(statusJson(), downloadsOf(downloadJson(status, speed = 1)))?.active)
            assertEquals(status, 1, parseTransferSample(statusJson(), downloadsOf(downloadJson(status, transferring = 1)))?.active)
            assertEquals(status, 1, parseTransferSample(statusJson(), downloadsOf(downloadJson(status, total = 3, unavailable = 2)))?.active)
        }
        // On the disk it works anyway, sources or not.
        for (status in listOf("hashing", "allocating", "completing")) {
            assertEquals(status, 1, parseTransferSample(statusJson(), downloadsOf(downloadJson(status)))?.active)
        }
    }

    @Test
    fun `a malformed reply gives no sample`() {
        assertNull(parseTransferSample("{", downloadsJson("downloading")))
        assertNull(parseTransferSample("{}", downloadsJson("downloading")))
        assertNull(parseTransferSample(statusJson(), "<html>"))
        assertNull(parseTransferSample(statusJson(), "{\"items\":[]}"))
    }

    // --- The notification (§5.3) ---------------------------------------------------------------

    private fun notification(
        engineWanted: Boolean = true,
        engineAlive: Boolean = true,
        suspended: Boolean = false,
        onMeteredWifi: Boolean = false,
        sharing: SharingShown = SharingShown.NONE,
        sample: TransferSample? = null,
        speedsLive: Boolean = true,
        playbacks: List<LanPlaybackView> = emptyList(),
    ) = serviceNotificationOf(engineWanted, engineAlive, suspended, onMeteredWifi, sharing, sample, speedsLive, playbacks)

    @Test
    fun `a wanted engine not yet alive is starting`() {
        assertEquals(
            ServiceNotification(NotificationHeadline.ENGINE_STARTING, SharingShown.NONE, NotificationAction.STOP_ENGINE),
            notification(engineAlive = false, sample = TransferSample(1, 1, 3)),
        )
    }

    @Test
    fun `a running engine with nothing active is ready`() {
        assertEquals(
            ServiceNotification(NotificationHeadline.READY, SharingShown.NONE, NotificationAction.STOP_ENGINE),
            notification(sample = TransferSample(0, 120, 0)),
        )
    }

    @Test
    fun `a running engine not yet read says nothing about the downloads`() {
        // «Nothing downloading right now.» would be false with three downloads and a rejected login.
        assertEquals(
            ServiceNotification(NotificationHeadline.ENGINE_RUNNING, SharingShown.NONE, NotificationAction.STOP_ENGINE),
            notification(sample = null),
        )
    }

    @Test
    fun `active downloads show the count and the speeds`() {
        val sample = TransferSample(downBps = 2_000_000, upBps = 50_000, active = 3)
        assertEquals(
            ServiceNotification(NotificationHeadline.DOWNLOADING, SharingShown.NONE, NotificationAction.STOP_ENGINE, sample, speedsLive = true),
            notification(sample = sample),
        )
    }

    @Test
    fun `with the screen off the last count stays, without the speeds`() {
        // It was: reads stopped, the read thrown away, and «Ready to download» with three downloads in progress.
        val sample = TransferSample(downBps = 2_000_000, upBps = 50_000, active = 3)
        assertEquals(sample, transferSampleKept(sample, engineRunning = true, suspended = false))
        assertEquals(
            ServiceNotification(NotificationHeadline.DOWNLOADING, SharingShown.NONE, NotificationAction.STOP_ENGINE, sample, speedsLive = false),
            notification(sample = sample, speedsLive = false),
        )
    }

    @Test
    fun `the last count goes when the engine stops running or waits for wifi`() {
        val sample = TransferSample(downBps = 2_000_000, upBps = 50_000, active = 3)
        assertNull(transferSampleKept(sample, engineRunning = false, suspended = false))
        assertNull(transferSampleKept(sample, engineRunning = true, suspended = true))
        assertNull(transferSampleKept(null, engineRunning = true, suspended = false))
    }

    @Test
    fun `a failed read keeps the last count without its speeds, up to three in a row`() {
        // One failure dropped the sample: the title went «Ready to download» and back every 5 s.
        val sample = TransferSample(downBps = 2_000_000, upBps = 50_000, active = 3)
        val once = transferSampleAfterRead(sample, read = null, failures = 0)
        assertEquals(TransferReadState(sample, live = false, failures = 1), once)
        assertEquals(
            ServiceNotification(NotificationHeadline.DOWNLOADING, SharingShown.NONE, NotificationAction.STOP_ENGINE, sample, speedsLive = false),
            notification(sample = once.sample, speedsLive = once.live),
        )
        val twice = transferSampleAfterRead(once.sample, read = null, failures = once.failures)
        assertEquals(sample, twice.sample)
        // The third in a row: amuleapi is not answering, and the count is no longer true.
        val thrice = transferSampleAfterRead(twice.sample, read = null, failures = twice.failures)
        assertEquals(TransferReadState(null, live = false, failures = TRANSFER_FAILURES_KEPT), thrice)
        // A read that succeeds is shown live and resets the count.
        val next = TransferSample(downBps = 1, upBps = 1, active = 1)
        assertEquals(TransferReadState(next, live = true, failures = 0), transferSampleAfterRead(null, next, failures = thrice.failures))
    }

    @Test
    fun `a suspension on mobile data waits for wifi, whatever was read before`() {
        assertEquals(
            ServiceNotification(NotificationHeadline.WAITING_WIFI, SharingShown.NONE, NotificationAction.STOP_ENGINE),
            notification(suspended = true, engineAlive = false, sample = TransferSample(1, 1, 2)),
        )
    }

    @Test
    fun `a suspension on metered wifi says the downloads are paused`() {
        // On a metered Wi-Fi «downloads resume by themselves» would be false.
        assertEquals(
            ServiceNotification(NotificationHeadline.METERED_WIFI, SharingShown.NONE, NotificationAction.STOP_ENGINE),
            notification(suspended = true, onMeteredWifi = true, engineAlive = false),
        )
    }

    @Test
    fun `with the engine stopped and sharing listening the notification is about sharing only`() {
        assertEquals(
            ServiceNotification(NotificationHeadline.SHARING_ONLY, SharingShown.NONE, NotificationAction.STOP_SHARING),
            notification(engineWanted = false, engineAlive = false, sharing = SharingShown.ON, sample = TransferSample(1, 1, 1)),
        )
    }

    @Test
    fun `with the engine stopped and sharing paused it says so and offers to stop sharing`() {
        assertEquals(
            ServiceNotification(NotificationHeadline.SHARING_ONLY_PAUSED, SharingShown.NONE, NotificationAction.STOP_SHARING),
            notification(engineWanted = false, engineAlive = false, suspended = true, onMeteredWifi = true, sharing = SharingShown.PAUSED),
        )
    }

    @Test
    fun `between a user stop and the end of the service the engine reads as stopped`() {
        // Sharing is already off: «Home sharing paused» would be false, and the stop sharing
        // action would have nothing to stop.
        assertEquals(
            ServiceNotification(NotificationHeadline.ENGINE_STOPPED, SharingShown.NONE, NotificationAction.STOP_ENGINE),
            notification(engineWanted = false, engineAlive = true, sharing = SharingShown.NONE),
        )
    }

    @Test
    fun `with the engine wanted sharing is one more line, on or paused`() {
        val sample = TransferSample(10, 10, 1)
        assertEquals(
            ServiceNotification(NotificationHeadline.DOWNLOADING, SharingShown.ON, NotificationAction.STOP_ENGINE, sample, speedsLive = true),
            notification(sharing = SharingShown.ON, sample = sample),
        )
        assertEquals(
            ServiceNotification(NotificationHeadline.WAITING_WIFI, SharingShown.PAUSED, NotificationAction.STOP_ENGINE),
            notification(suspended = true, sharing = SharingShown.PAUSED),
        )
        assertEquals(
            ServiceNotification(NotificationHeadline.ENGINE_STARTING, SharingShown.ON, NotificationAction.STOP_ENGINE),
            notification(engineAlive = false, sharing = SharingShown.ON),
        )
    }

    // --- Who is playing ------------------------------------------------------------------------

    private val playing = listOf(
        LanPlaybackView("c1", "Home Mac", "Film.mkv"),
        LanPlaybackView("c2", "TV", "Concerto.mp4"),
    )

    @Test
    fun `every playback is a line in every state, with the engine wanted or not`() {
        // The stopped engine is exactly the state where the phone only serves: the line must
        // not disappear there.
        assertEquals(playing, notification(sample = TransferSample(1, 1, 2), playbacks = playing).playbacks)
        assertEquals(playing, notification(suspended = true, playbacks = playing).playbacks)
        assertEquals(playing, notification(engineAlive = false, playbacks = playing).playbacks)
        assertEquals(playing, notification(engineWanted = false, sharing = SharingShown.ON, playbacks = playing).playbacks)
        assertEquals(playing, notification(engineWanted = false, sharing = SharingShown.PAUSED, playbacks = playing).playbacks)
    }

    @Test
    fun `a playback changes no action`() {
        val withPlayback = notification(engineWanted = false, sharing = SharingShown.ON, playbacks = playing.take(1))
        val without = notification(engineWanted = false, sharing = SharingShown.ON)
        assertEquals(without.copy(playbacks = playing.take(1), bodyShown = false), withPlayback)
        assertEquals(NotificationAction.STOP_SHARING, withPlayback.action)
    }

    @Test
    fun `one playback drops the ready line and the sharing line`() {
        // It was, on a Galaxy A15: «Ready to download», the playback, «Nothing downloading
        // right now.», «Also sharing your files at home.» (the app's texts for these keys).
        assertEquals(
            ServiceNotification(NotificationHeadline.READY, SharingShown.NONE, NotificationAction.STOP_ENGINE, playbacks = playing.take(1), bodyShown = false),
            notification(sharing = SharingShown.ON, sample = TransferSample(0, 0, 0), playbacks = playing.take(1)),
        )
    }

    @Test
    fun `two playbacks are all listed, with no other line`() {
        assertEquals(
            ServiceNotification(NotificationHeadline.READY, SharingShown.NONE, NotificationAction.STOP_ENGINE, playbacks = playing, bodyShown = false),
            notification(sharing = SharingShown.PAUSED, sample = TransferSample(0, 0, 0), playbacks = playing),
        )
    }

    @Test
    fun `playing while downloading keeps the speeds`() {
        val sample = TransferSample(downBps = 2_000_000, upBps = 50_000, active = 3)
        assertEquals(
            ServiceNotification(NotificationHeadline.DOWNLOADING, SharingShown.NONE, NotificationAction.STOP_ENGINE, sample, playing, speedsLive = true, bodyShown = true),
            notification(sharing = SharingShown.ON, sample = sample, playbacks = playing),
        )
    }

    @Test
    fun `while playing only the lines the person must act on or wait for stay`() {
        assertTrue(notification(suspended = true, playbacks = playing).bodyShown)
        assertTrue(notification(suspended = true, onMeteredWifi = true, playbacks = playing).bodyShown)
        assertTrue(notification(engineWanted = false, sharing = SharingShown.PAUSED, playbacks = playing).bodyShown)
        assertFalse(notification(engineAlive = false, playbacks = playing).bodyShown)
        assertFalse(notification(sample = null, playbacks = playing).bodyShown)
        assertFalse(notification(engineWanted = false, sharing = SharingShown.ON, playbacks = playing).bodyShown)
        assertFalse(notification(engineWanted = false, sharing = SharingShown.NONE, playbacks = playing).bodyShown)
    }

    @Test
    fun `with no playback every line stays as it was`() {
        assertTrue(notification(sharing = SharingShown.ON, sample = TransferSample(0, 0, 0)).bodyShown)
        assertEquals(SharingShown.ON, notification(sharing = SharingShown.ON, sample = TransferSample(0, 0, 0)).sharing)
        assertTrue(notification(engineAlive = false, sharing = SharingShown.PAUSED).bodyShown)
        assertTrue(notification(engineWanted = false, sharing = SharingShown.ON).bodyShown)
    }

    @Test
    fun `file names make the notification private, and only them`() {
        assertTrue(notification(playbacks = playing).privateContent)
        assertFalse(notification(sample = TransferSample(1, 1, 2)).privateContent)
        assertFalse(notification(engineWanted = false, sharing = SharingShown.ON).privateContent)
    }
}
