package amule.engine

import android.content.ContentResolver
import android.content.ContentUris
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.MediaStore
import java.io.File
import java.io.FileNotFoundException

/** The MediaStore queries about the copies in the copies folder under `Download`; those in the chosen folder are in AmuleSaveFolder. */
internal object AmuleMediaStore {
    fun uriOf(id: Long): Uri = ContentUris.withAppendedId(MediaStore.Downloads.EXTERNAL_CONTENT_URI, id)

    /** @param relativePath the copies folder, see [AmuleEngineConfigStore.exportRelativePath]. */
    fun queryExports(context: Context, displayName: String, relativePath: String): List<ExistingExport> {
        val collection = MediaStore.Downloads.EXTERNAL_CONTENT_URI
        val projection = arrayOf(
            MediaStore.Downloads._ID,
            MediaStore.Downloads.IS_PENDING,
            MediaStore.Downloads.SIZE,
        )
        val args = Bundle().apply {
            putString(
                ContentResolver.QUERY_ARG_SQL_SELECTION,
                "${MediaStore.Downloads.DISPLAY_NAME}=? AND ${MediaStore.Downloads.RELATIVE_PATH}=?",
            )
            putStringArray(
                ContentResolver.QUERY_ARG_SQL_SELECTION_ARGS,
                arrayOf(displayName, relativePath),
            )
        }
        // IS_PENDING entries are excluded by default, and they are exactly the ones needed.
        val uri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            args.putInt(MediaStore.QUERY_ARG_MATCH_PENDING, MediaStore.MATCH_INCLUDE)
            collection
        } else {
            @Suppress("DEPRECATION")
            MediaStore.setIncludePending(collection)
        }
        val existing = mutableListOf<ExistingExport>()
        context.contentResolver.query(uri, projection, args, null)?.use { cursor ->
            while (cursor.moveToNext()) {
                existing += ExistingExport(
                    id = cursor.getLong(0),
                    isPending = cursor.getInt(1) != 0,
                    sizeBytes = cursor.getLong(2),
                )
            }
        }
        return existing
    }

    /**
     * The ids of this package's pending entries in the export folder: see
     * [orphanPendingExports]: the export folder is the only one inserted into.
     */
    fun queryOwnPendingExportIds(context: Context, relativePath: String): List<Long> {
        val collection = MediaStore.Downloads.EXTERNAL_CONTENT_URI
        val args = Bundle().apply {
            putString(
                ContentResolver.QUERY_ARG_SQL_SELECTION,
                "${MediaStore.Downloads.RELATIVE_PATH}=? AND ${MediaStore.Downloads.IS_PENDING}=1 AND " +
                    "${MediaStore.MediaColumns.OWNER_PACKAGE_NAME}=?",
            )
            putStringArray(
                ContentResolver.QUERY_ARG_SQL_SELECTION_ARGS,
                arrayOf(relativePath, context.packageName),
            )
        }
        val uri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            args.putInt(MediaStore.QUERY_ARG_MATCH_PENDING, MediaStore.MATCH_INCLUDE)
            collection
        } else {
            @Suppress("DEPRECATION")
            MediaStore.setIncludePending(collection)
        }
        val ids = mutableListOf<Long>()
        context.contentResolver.query(uri, arrayOf(MediaStore.Downloads._ID), args, null)?.use { cursor ->
            while (cursor.moveToNext()) ids += cursor.getLong(0)
        }
        return ids
    }

    /** The entry of [uri], pending included; null if it is gone or in the trash. */
    fun queryExport(context: Context, uri: Uri): ExistingExport? {
        val projection = arrayOf(
            MediaStore.Downloads._ID,
            MediaStore.Downloads.IS_PENDING,
            MediaStore.Downloads.SIZE,
        )
        val args = Bundle()
        val target = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            args.putInt(MediaStore.QUERY_ARG_MATCH_PENDING, MediaStore.MATCH_INCLUDE)
            uri
        } else {
            @Suppress("DEPRECATION")
            MediaStore.setIncludePending(uri)
        }
        return context.contentResolver.query(target, projection, args, null)?.use { cursor ->
            if (!cursor.moveToFirst()) {
                null
            } else {
                ExistingExport(id = cursor.getLong(0), isPending = cursor.getInt(1) != 0, sizeBytes = cursor.getLong(2))
            }
        }
    }

    /**
     * The actual state of [entry]'s copy right now: the user may have deleted it or put it in
     * the trash, and the ledger does not know. A copy in the chosen folder is not in MediaStore:
     * [AmuleSaveFolder.liveCopy] looks at it.
     */
    fun liveCopy(context: Context, entry: LedgerEntry): LiveCopyState {
        val uri = Uri.parse(entry.uri)
        if (!isMediaStoreUri(entry.uri)) return AmuleSaveFolder.liveCopy(context, uri, entry.sizeBytes)
        return inspect(context, uri, entry.sizeBytes)
    }

    private fun inspect(context: Context, uri: Uri, expectedSize: Long): LiveCopyState {
        val resolver = context.contentResolver
        return try {
            val hasTrash = Build.VERSION.SDK_INT >= Build.VERSION_CODES.R
            val projection = buildList {
                add(MediaStore.Downloads.IS_PENDING)
                if (hasTrash) add(MediaStore.MediaColumns.IS_TRASHED)
            }.toTypedArray()
            val args = Bundle().apply {
                if (hasTrash) {
                    putInt(MediaStore.QUERY_ARG_MATCH_PENDING, MediaStore.MATCH_INCLUDE)
                    putInt(MediaStore.QUERY_ARG_MATCH_TRASHED, MediaStore.MATCH_INCLUDE)
                }
            }
            val row = resolver.query(uri, projection, args, null)?.use { cursor ->
                if (!cursor.moveToFirst()) null else (cursor.getInt(0) != 0) to (hasTrash && cursor.getInt(1) != 0)
            }
            val realSize = if (row == null || row.first || row.second) {
                null
            } else {
                resolver.openFileDescriptor(uri, "r")?.use { it.statSize }
            }
            liveCopyStateOf(row != null, row?.first == true, row?.second == true, realSize, expectedSize)
        } catch (_: FileNotFoundException) {
            // The entry is there and the file is not: to whoever looks for it, it is as if it were gone.
            LiveCopyState.ABSENT
        } catch (_: Exception) {
            LiveCopyState.UNCERTAIN
        }
    }

    /** A read error is not a difference: see [ContentComparison]. */
    fun compareContent(context: Context, uri: Uri, source: File): ContentComparison = try {
        context.contentResolver.openInputStream(uri)?.use { copy ->
            source.inputStream().use { original ->
                if (sameBytes(copy, original)) ContentComparison.IDENTICAL else ContentComparison.DIFFERENT
            }
        } ?: ContentComparison.UNVERIFIABLE
    } catch (_: Exception) {
        ContentComparison.UNVERIFIABLE
    }

    fun viewIntent(uri: String, mimeType: String?): Intent = Intent(Intent.ACTION_VIEW).apply {
        setDataAndType(Uri.parse(uri), mimeType ?: FALLBACK_MIME_TYPE)
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
    }
}
