package amule.engine

import android.content.Context
import android.util.Log
import java.io.File
import java.security.SecureRandom

/**
 * This install's secrets. In `noBackupFilesDir`: private like `filesDir`, but outside
 * Android's automatic backup. Restored on another phone they would be reused secrets; lost,
 * they are generated again and the migration brings amule.conf and amuleapi back in line.
 *
 * Never in the logs. `@Synchronized` because both the start thread and the bridge to Dart
 * ask for them: two generations in parallel would give Dart a different password.
 */
internal object AmuleSecretStore {
    private const val TAG = "AmuleSecretStore"
    private const val FILE_NAME = "amule_engine_secrets"

    private fun file(context: Context) = File(context.applicationContext.noBackupFilesDir, FILE_NAME)

    private val random = SecureRandom()

    private fun randomBytes(size: Int) = ByteArray(size).also(random::nextBytes)

    @Synchronized
    fun loadOrCreate(context: Context): AmuleSecrets {
        val target = file(context)
        val text = if (target.exists()) target.readText() else null
        val stored = text?.let { parseSecrets(it, ::randomBytes) }
        if (stored != null) {
            // A field the file lacked (an older file) was just generated: saved now, or the
            // next read would generate a different one. A failed save is logged, not thrown:
            // the seed then differs at each read until a later save succeeds.
            saveUpgradedSecrets(text, stored) { write(target, it) }?.let { e ->
                Log.w(TAG, "Could not save the upgraded secrets: ${describeErrorForLog(e, context.isDebuggable())}")
            }
            return stored
        }
        val created = newSecrets(::randomBytes)
        write(target, created)
        return created
    }

    @Synchronized
    fun markApiApplied(context: Context) {
        val target = file(context)
        val current = parseSecrets(target.readText(), ::randomBytes) ?: return
        write(target, current.copy(apiApplied = true))
    }

    private fun write(target: File, secrets: AmuleSecrets) {
        AmuleDaemonRunner.writeAtomically(target, serializeSecrets(secrets).toByteArray(Charsets.UTF_8))
    }
}
