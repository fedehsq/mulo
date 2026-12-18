package amule.engine

import java.io.File

/**
 * What is known about the exports: the ledger on disk plus the pass in progress. The exporter's
 * thread writes it and the bridge to Dart reads it, so everything is under the same lock.
 */
internal object AmuleExportRegistry {
    private var loadedFrom: File? = null
    private val ledger = LinkedHashMap<String, LedgerEntry>()

    // The copies started and not yet recorded, with the insert's URI: MediaStore may have
    // named the entry `name (1).ext`, and after a kill it could not be found again by name.
    private val pending = LinkedHashMap<String, LedgerEntry>()
    private val inProgress = LinkedHashMap<Pair<String, Long>, ExportPhase>()

    /** Called from any thread at every change. */
    val listeners = ListenerSet()

    @Synchronized
    fun load(amuleDir: File) {
        if (loadedFrom == amuleDir) return
        ledger.clear()
        val file = File(amuleDir, EXPORT_LEDGER_NAME)
        if (file.exists()) {
            file.readLines().mapNotNull(::parseLedgerLine).forEach { ledger[it.signature] = it }
        }
        pending.clear()
        val pendingFile = File(amuleDir, EXPORT_PENDING_NAME)
        if (pendingFile.exists()) {
            pendingFile.readLines().mapNotNull(::parseLedgerLine).forEach { pending[it.signature] = it }
        }
        loadedFrom = amuleDir
    }

    @Synchronized
    fun isExported(signature: String): Boolean = signature in ledger

    /**
     * The files waiting in this pass. One that already failed stays failed until its attempt
     * gives another outcome, otherwise «not enough space» would flicker at every pass.
     */
    fun beginPass(waiting: List<Pair<String, Long>>) {
        val changed = synchronized(this) {
            val next = LinkedHashMap<Pair<String, Long>, ExportPhase>()
            waiting.forEach { key -> next[key] = inProgress[key] ?: ExportPhase.PENDING }
            val differs = next != inProgress
            inProgress.clear()
            inProgress.putAll(next)
            differs
        }
        if (changed) listeners.notifyListeners()
    }

    fun markProgress(key: Pair<String, Long>, phase: ExportPhase) {
        synchronized(this) { inProgress[key] = phase }
        listeners.notifyListeners()
    }

    fun recordExported(amuleDir: File, entry: LedgerEntry) {
        synchronized(this) {
            File(amuleDir, EXPORT_LEDGER_NAME).appendText(formatLedgerLine(entry) + "\n")
            ledger[entry.signature] = entry
            inProgress.remove(entry.name to entry.sizeBytes)
            // After the ledger line: a kill between the two leaves only a superfluous pending
            // entry, which the next pass forgets (see [stalePendingExports]).
            if (pending.remove(entry.signature) != null) writePending(amuleDir)
        }
        listeners.notifyListeners()
    }

    /** Before writing a byte into the entry [entry]`.uri`: it is the only way to find it again. */
    @Synchronized
    fun recordPending(amuleDir: File, entry: LedgerEntry) {
        pending[entry.signature] = entry
        writePending(amuleDir)
    }

    @Synchronized
    fun pendingFor(signature: String): LedgerEntry? = pending[signature]

    @Synchronized
    fun pendingEntries(): List<LedgerEntry> = pending.values.toList()

    /** The URI of this file's recorded copy; null if it is not recorded. */
    @Synchronized
    fun exportedUri(signature: String): String? = ledger[signature]?.uri

    /** The URIs of every copy known: recorded and started. */
    @Synchronized
    fun copyUris(): List<String> = ledger.values.map { it.uri } + pending.values.map { it.uri }

    @Synchronized
    fun forgetPending(amuleDir: File, signature: String) {
        if (pending.remove(signature) != null) writePending(amuleDir)
    }

    private fun writePending(amuleDir: File) {
        val text = pending.values.joinToString("") { formatLedgerLine(it) + "\n" }
        AmuleDaemonRunner.writeAtomically(File(amuleDir, EXPORT_PENDING_NAME), text.toByteArray(Charsets.UTF_8))
    }

    @Synchronized
    fun views(): List<ExportView> = exportViews(ledger.values, inProgress)

    /** The line of exactly this file: name and size could belong to another one. */
    @Synchronized
    fun entryForFile(file: File): LedgerEntry? =
        ledger[exportSignature(file.name, file.length(), file.lastModified())]

    /** For an original already removed: only the copy is left, and the last line is its own. */
    @Synchronized
    fun lastEntryFor(name: String, sizeBytes: Long): LedgerEntry? =
        ledger.values.lastOrNull { it.name == name && it.sizeBytes == sizeBytes }

    /**
     * The copy is gone: it is forgotten, and the next pass makes it again from the original.
     * Until then the row says «preparing», not a false «ready».
     */
    fun drop(amuleDir: File, entry: LedgerEntry) {
        synchronized(this) {
            ledger.remove(entry.signature)
            val text = ledger.values.joinToString("") { formatLedgerLine(it) + "\n" }
            AmuleDaemonRunner.writeAtomically(File(amuleDir, EXPORT_LEDGER_NAME), text.toByteArray(Charsets.UTF_8))
            inProgress[entry.name to entry.sizeBytes] = ExportPhase.PENDING
        }
        listeners.notifyListeners()
    }
}
