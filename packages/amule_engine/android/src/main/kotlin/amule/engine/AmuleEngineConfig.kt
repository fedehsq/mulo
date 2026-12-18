package amule.engine

import android.content.Context
import android.os.Environment

/**
 * The configuration the app chooses in Dart (`AmuleEngineConfig`) and sends with `configure`.
 * The native side keeps it: a sticky restart of the service arrives without Dart, and must
 * still know the ports, the URLs and the copies folder.
 *
 * No default values here: Dart is the only source. Without a configuration the engine does
 * not start (see [AmuleForegroundService]).
 *
 * @param exportFolderName the copies folder under `Download`; null: no copies.
 * @param lanShare home sharing; null: the feature does not exist for this app.
 */
internal data class EngineConfig(
    val apiPort: Int,
    val ecPort: Int,
    val tcpPort: Int,
    val udpPort: Int,
    val wifiOnlyDefault: Boolean,
    val portMappingDescription: String,
    val serverMetUrls: List<String>,
    val nodesDatUrls: List<String>,
    val exportFolderName: String?,
    val autoStartOnResume: Boolean,
    val lanShare: LanShareConfig?,
)

/**
 * Home sharing as the app chooses it: no default values here, not even the port. The plugin
 * does not know the app's protocol (docs/plans/home_streaming_protocol.md, §1).
 */
internal data class LanShareConfig(
    val port: Int,
    val serviceType: String,
    val streamUploadCapKibps: Int,
)

private const val KEY_API_PORT = "api_port"
private const val KEY_EC_PORT = "ec_port"
private const val KEY_TCP_PORT = "tcp_port"
private const val KEY_UDP_PORT = "udp_port"
private const val KEY_WIFI_ONLY_DEFAULT = "wifi_only_default"
private const val KEY_PORT_MAPPING_DESCRIPTION = "port_mapping_description"
private const val KEY_SERVER_MET_URLS = "server_met_urls"
private const val KEY_NODES_DAT_URLS = "nodes_dat_urls"
private const val KEY_EXPORT_FOLDER_NAME = "export_folder_name"
private const val KEY_AUTO_START_ON_RESUME = "auto_start_on_resume"
private const val KEY_LAN_PORT = "lan_port"
private const val KEY_LAN_SERVICE_TYPE = "lan_service_type"
private const val KEY_LAN_UPLOAD_CAP = "lan_upload_cap_kibps"

/**
 * The entries to write into SharedPreferences. The URLs one per line: a URL holds no newline,
 * and a `StringSet` would lose the order, which is the order of the attempts.
 */
internal fun engineConfigEntries(config: EngineConfig): Map<String, Any?> = mapOf(
    KEY_API_PORT to config.apiPort,
    KEY_EC_PORT to config.ecPort,
    KEY_TCP_PORT to config.tcpPort,
    KEY_UDP_PORT to config.udpPort,
    KEY_WIFI_ONLY_DEFAULT to config.wifiOnlyDefault,
    KEY_PORT_MAPPING_DESCRIPTION to config.portMappingDescription,
    KEY_SERVER_MET_URLS to config.serverMetUrls.joinToString("\n"),
    KEY_NODES_DAT_URLS to config.nodesDatUrls.joinToString("\n"),
    KEY_EXPORT_FOLDER_NAME to config.exportFolderName,
    KEY_AUTO_START_ON_RESUME to config.autoStartOnResume,
    KEY_LAN_PORT to config.lanShare?.port,
    KEY_LAN_SERVICE_TYPE to config.lanShare?.serviceType,
    KEY_LAN_UPLOAD_CAP to config.lanShare?.streamUploadCapKibps,
)

/**
 * @return null if even one required entry is missing: an engine started with ports made up
 *   here would not be the one Dart looks for, and that would be worse than not starting.
 */
internal fun parseEngineConfig(values: Map<String, *>): EngineConfig? {
    fun int(key: String) = values[key] as? Int
    fun bool(key: String) = values[key] as? Boolean
    fun urls(key: String) = (values[key] as? String)?.split('\n')?.filter { it.isNotBlank() }
    return EngineConfig(
        apiPort = int(KEY_API_PORT) ?: return null,
        ecPort = int(KEY_EC_PORT) ?: return null,
        tcpPort = int(KEY_TCP_PORT) ?: return null,
        udpPort = int(KEY_UDP_PORT) ?: return null,
        wifiOnlyDefault = bool(KEY_WIFI_ONLY_DEFAULT) ?: return null,
        portMappingDescription = values[KEY_PORT_MAPPING_DESCRIPTION] as? String ?: return null,
        serverMetUrls = urls(KEY_SERVER_MET_URLS) ?: return null,
        nodesDatUrls = urls(KEY_NODES_DAT_URLS) ?: return null,
        exportFolderName = (values[KEY_EXPORT_FOLDER_NAME] as? String)?.takeIf { it.isNotBlank() },
        autoStartOnResume = bool(KEY_AUTO_START_ON_RESUME) ?: return null,
        lanShare = parseLanShareConfig(int(KEY_LAN_PORT), values[KEY_LAN_SERVICE_TYPE] as? String, int(KEY_LAN_UPLOAD_CAP)),
    )
}

/** All or nothing: a half-configured sharing must not listen on a made-up port. */
private fun parseLanShareConfig(port: Int?, serviceType: String?, capKibps: Int?): LanShareConfig? =
    if (port == null || serviceType.isNullOrEmpty() || capKibps == null) null else LanShareConfig(port, serviceType, capKibps)

/** The stored configuration. Read once per process, then from the in-memory copy. */
internal object AmuleEngineConfigStore {
    private const val PREFS_NAME = "amule_engine_config"

    @Volatile
    private var cached: EngineConfig? = null

    fun load(context: Context): EngineConfig? {
        cached?.let { return it }
        val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return parseEngineConfig(prefs.all).also { cached = it }
    }

    @Synchronized
    fun save(context: Context, config: EngineConfig) {
        val editor = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE).edit().clear()
        for ((key, value) in engineConfigEntries(config)) {
            when (value) {
                is Int -> editor.putInt(key, value)
                is Boolean -> editor.putBoolean(key, value)
                is String -> editor.putString(key, value)
                null -> Unit
            }
        }
        // commit and not apply: the service may start right after, on another thread. A failed
        // write is an error for Dart, which shows it and retries; keeping quiet about it left the
        // engine without a configuration and the app stuck on «starting».
        check(editor.commit()) { "Engine configuration not saved" }
        cached = config
    }

    /**
     * The MediaStore `RELATIVE_PATH` of the copies, with the trailing slash MediaStore keeps:
     * without it the query finds nothing. null: no copies.
     */
    fun exportRelativePath(context: Context): String? =
        load(context)?.exportFolderName?.let { "${Environment.DIRECTORY_DOWNLOADS}/$it/" }
}
