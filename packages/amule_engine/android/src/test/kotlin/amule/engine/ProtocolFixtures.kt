package amule.engine

import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * The shared protocol fixtures (packages/amule_lan/test/fixtures/protocol), which Gradle puts
 * on the test classpath: the same ones the Dart suite reads. A missing fixture is an error,
 * never a test that passes without having read anything.
 */
internal object ProtocolFixtures {
    fun text(path: String): String {
        val stream = checkNotNull(javaClass.classLoader?.getResourceAsStream("protocol/$path")) {
            "Missing fixture: protocol/$path (is the amule_lan folder among the test resources?)"
        }
        return stream.use { it.readBytes().toString(Charsets.UTF_8) }
    }

    fun json(path: String): JSONObject = JSONObject(text(path))

    /** The files of a fixture folder, by name. */
    fun list(directory: String): List<String> {
        val url = checkNotNull(javaClass.classLoader?.getResource("protocol/$directory")) {
            "Missing fixture folder: protocol/$directory"
        }
        return File(url.toURI()).listFiles().orEmpty().map { it.name }.sorted()
    }

    fun objects(array: JSONArray): List<JSONObject> = (0 until array.length()).map { array.getJSONObject(it) }

    fun strings(array: JSONArray): List<String> = (0 until array.length()).map { array.getString(it) }

    fun optString(json: JSONObject, key: String): String? = if (json.isNull(key)) null else json.getString(key)

    /**
     * A JSON document as a Kotlin value, for the structural comparison (§12): key order and
     * whitespace do not count, integers are Long whatever type was read.
     */
    fun structure(value: Any?): Any? = when (value) {
        is JSONObject -> value.keys().asSequence().associateWith { structure(value.get(it)) }
        is JSONArray -> (0 until value.length()).map { structure(value.get(it)) }
        JSONObject.NULL, null -> null
        is Int -> value.toLong()
        is Long -> value
        is Number -> value.toDouble().let { if (it == Math.floor(it)) it.toLong() else it }
        else -> value
    }

    fun structureOf(text: String): Any? =
        if (text.trimStart().startsWith("[")) structure(JSONArray(text)) else structure(JSONObject(text))
}
