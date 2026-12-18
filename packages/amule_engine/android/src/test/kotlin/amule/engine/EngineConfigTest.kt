package amule.engine

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class EngineConfigTest {
    private val config = EngineConfig(
        apiPort = 4713,
        ecPort = 4712,
        tcpPort = 4662,
        udpPort = 4672,
        wifiOnlyDefault = true,
        portMappingDescription = "SomeApp",
        serverMetUrls = listOf("https://a.example/server.met", "https://b.example/server.met"),
        nodesDatUrls = listOf("https://a.example/nodes.dat"),
        exportFolderName = "SomeApp",
        autoStartOnResume = false,
        lanShare = LanShareConfig(port = 1234, serviceType = "_example._tcp", streamUploadCapKibps = 100),
    )

    @Test
    fun `what is written is what is read back, url order included`() {
        assertEquals(config, parseEngineConfig(engineConfigEntries(config)))
    }

    @Test
    fun `no export folder stays no export folder`() {
        val noExport = config.copy(exportFolderName = null)
        // SharedPreferences cannot store a null: the entry is missing, and must read as «none».
        val stored = engineConfigEntries(noExport).filterValues { it != null }
        assertEquals(noExport, parseEngineConfig(stored))
    }

    @Test
    fun `a missing key means no configuration, not a default`() {
        val optional = setOf("export_folder_name", "lan_port", "lan_service_type", "lan_upload_cap_kibps")
        for (key in engineConfigEntries(config).keys.filter { it !in optional }) {
            assertNull(key, parseEngineConfig(engineConfigEntries(config) - key))
        }
    }

    @Test
    fun `nothing stored is no configuration`() {
        assertNull(parseEngineConfig(emptyMap<String, Any>()))
    }

    @Test
    fun `no sharing stays no sharing, and half a sharing config is none`() {
        val noSharing = config.copy(lanShare = null)
        assertEquals(noSharing, parseEngineConfig(engineConfigEntries(noSharing).filterValues { it != null }))
        // A port without the rest must not make it listen on values made up here.
        for (key in listOf("lan_port", "lan_service_type", "lan_upload_cap_kibps")) {
            assertNull(key, parseEngineConfig(engineConfigEntries(config) - key)?.lanShare)
        }
    }
}
