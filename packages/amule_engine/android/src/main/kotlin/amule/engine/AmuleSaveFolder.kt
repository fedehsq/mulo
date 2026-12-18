package amule.engine

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import java.io.FileNotFoundException

/** What is known about the copies folder, for Dart. [name] is null without a choice. */
internal data class SaveFolderState(val kind: ExportDestinationKind, val name: String?)

/**
 * The folder the person chose for the copies of finished files: a tree from the system picker
 * (`ACTION_OPEN_DOCUMENT_TREE`), with the persistable permission. The decisions are in
 * AmuleDaemonDecisions; here are the provider queries and the writes.
 *
 * Every call queries the provider: off the main thread.
 */
internal object AmuleSaveFolder {
    /** Called from any thread when the destination changes: the state is read again. */
    val listeners = ListenerSet()

    private var lastKind: ExportDestinationKind? = null

    // The consecutive failed creations and the tree they refer to: see
    // [CHOSEN_FOLDER_MAX_CREATE_FAILURES]. In memory on purpose, see there.
    private var failingTree: String? = null
    private var createFailures = 0

    // Between taking the permission and marking the folder as chosen, [releaseUnused] would see
    // a tree not chosen and without copies, and would release it: the choice just made would be
    // left without a permission. The two pairs of steps are under this lock, and only they are.
    private val grantLock = Any()

    private const val TREE_FLAGS =
        Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION

    fun pickIntent(): Intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).addFlags(
        TREE_FLAGS or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or Intent.FLAG_GRANT_PREFIX_URI_PERMISSION,
    )

    /** The current destination, and the tree only if it is [ExportDestinationKind.CHOSEN]. */
    fun destination(context: Context): Pair<ExportDestinationKind, String?> {
        val chosen = AmuleDaemonRunner.chosenSaveFolder(context)?.first
        val failures = synchronized(this) { if (failingTree == chosen) createFailures else 0 }
        val kind = exportDestinationOf(
            chosenTreeUri = chosen,
            permissionHeld = chosen != null && holdsPermission(context, chosen),
            createFailures = failures,
            folderPresent = { chosen != null && folderPresent(context, Uri.parse(chosen)) },
        )
        return kind to chosen?.takeIf { kind == ExportDestinationKind.CHOSEN }
    }

    fun state(context: Context): SaveFolderState {
        val (kind, _) = destination(context)
        return SaveFolderState(kind, AmuleDaemonRunner.chosenSaveFolder(context)?.second)
    }

    /** From the exporter at every pass with files to copy: a change reaches whoever watches. */
    fun noteKind(kind: ExportDestinationKind) {
        val changed = synchronized(this) {
            val differs = lastKind != kind
            lastKind = kind
            differs
        }
        if (changed) listeners.notifyListeners()
    }

    /**
     * The name is read now and kept: when the folder is gone the provider cannot tell it, and
     * that is exactly when it needs naming. The permission on the previous folder is not
     * released here: the copies made there still need it (see [releaseUnused]). Choosing it
     * again resets the failures: it is the person saying to try it again.
     */
    fun choose(context: Context, treeUri: Uri) {
        val resolver = context.contentResolver
        synchronized(grantLock) {
            resolver.takePersistableUriPermission(treeUri, TREE_FLAGS)
            AmuleDaemonRunner.setChosenSaveFolder(context, treeUri.toString(), displayNameOf(context, treeUri))
        }
        synchronized(this) {
            failingTree = null
            createFailures = 0
        }
        publish(destination(context).first)
    }

    /** Like [choose]: the permission stays as long as a copy made there uses it. */
    fun reset(context: Context) {
        AmuleDaemonRunner.setChosenSaveFolder(context, null, null)
        publish(ExportDestinationKind.DOWNLOADS)
    }

    // Always, even with the kind unchanged: from one chosen folder to another the name changes.
    // And whoever opened the picker may be gone (Activity recreated): it learns only from here.
    private fun publish(kind: ExportDestinationKind) {
        synchronized(this) { lastKind = kind }
        listeners.notifyListeners()
    }

    /**
     * Releases the permissions on folders no copy uses any more (see [releasableTrees]): the
     * cap on persistable permissions is per app, and one left behind takes a slot. From the
     * exporter's thread, the same one that creates and records the copies: elsewhere the
     * permission could be released between creating a copy and writing its pending line, and
     * that copy would stay half-done in a folder that can no longer be touched.
     *
     * @param copyUris the URIs of every ledger line and of the copies started.
     */
    fun releaseUnused(context: Context, copyUris: Collection<String>) {
        val resolver = context.contentResolver
        synchronized(grantLock) {
            val heldTrees = resolver.persistedUriPermissions
                .map { it.uri }
                .filter { DocumentsContract.isTreeUri(it) }
                .map { it.toString() }
            val chosen = AmuleDaemonRunner.chosenSaveFolder(context)?.first
            for (tree in releasableTrees(heldTrees, chosen, copyUris)) {
                try {
                    resolver.releasePersistableUriPermission(Uri.parse(tree), TREE_FLAGS)
                } catch (_: SecurityException) {
                    // Already lost: there is nothing to release.
                }
            }
        }
    }

    private fun holdsPermission(context: Context, treeUri: String): Boolean =
        context.contentResolver.persistedUriPermissions.any {
            it.uri.toString() == treeUri && it.isReadPermission && it.isWritePermission
        }

    private fun rootDocument(treeUri: Uri): Uri =
        DocumentsContract.buildDocumentUriUsingTree(treeUri, DocumentsContract.getTreeDocumentId(treeUri))

    private fun folderPresent(context: Context, treeUri: Uri): Boolean = try {
        context.contentResolver.query(
            rootDocument(treeUri),
            arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID),
            null,
            null,
            null,
        )?.use { it.moveToFirst() } ?: false
    } catch (_: Exception) {
        false
    }

    private fun displayNameOf(context: Context, treeUri: Uri): String = try {
        context.contentResolver.query(
            rootDocument(treeUri),
            arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME),
            null,
            null,
            null,
        )?.use { cursor -> if (cursor.moveToFirst()) cursor.getString(0) else null }
    } catch (_: Exception) {
        null
    } ?: DocumentsContract.getTreeDocumentId(treeUri)

    /**
     * A new document in the folder, with a name not yet taken (see [uniqueChildName]). A kill
     * between this call and the pending line leaves an empty file with that name: it is
     * visible, but it is not a wrong copy, and the next pass creates another one beside it.
     */
    fun createCopy(context: Context, treeUri: String, displayName: String, mimeType: String?): Uri? {
        val created = try {
            createDocumentIn(context, treeUri, displayName, mimeType)
        } catch (e: Exception) {
            noteCreate(context, treeUri, succeeded = false)
            throw e
        }
        noteCreate(context, treeUri, succeeded = created != null)
        return created
    }

    // At the cap the destination changes: say so at once, not at the next pass.
    private fun noteCreate(context: Context, treeUri: String, succeeded: Boolean) {
        val reachedLimit = synchronized(this) {
            if (failingTree != treeUri) {
                failingTree = treeUri
                createFailures = 0
            }
            createFailures = if (succeeded) 0 else createFailures + 1
            createFailures == CHOSEN_FOLDER_MAX_CREATE_FAILURES
        }
        if (reachedLimit) noteKind(destination(context).first)
    }

    private fun createDocumentIn(context: Context, treeUri: String, displayName: String, mimeType: String?): Uri? {
        val tree = Uri.parse(treeUri)
        val resolver = context.contentResolver
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
        val taken = mutableListOf<String>()
        resolver.query(children, arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME), null, null, null)
            ?.use { cursor -> while (cursor.moveToNext()) cursor.getString(0)?.let(taken::add) }
        // The generic type when it is unknown: with a made-up type the provider would add an
        // extension of its own to the name.
        return DocumentsContract.createDocument(
            resolver,
            rootDocument(tree),
            mimeType ?: FALLBACK_MIME_TYPE,
            uniqueChildName(displayName, taken),
        )
    }

    /**
     * Deletes the copy [entry] started in an earlier attempt only if the document is plausibly
     * still ours (see [documentPlausiblyOurs]): otherwise it stays where it is. The caller
     * forgets the pending line anyway.
     */
    fun deleteIfOurs(context: Context, entry: LedgerEntry) {
        val uri = Uri.parse(entry.uri)
        val facts = try {
            context.contentResolver.query(
                uri,
                arrayOf(DocumentsContract.Document.COLUMN_SIZE, DocumentsContract.Document.COLUMN_LAST_MODIFIED),
                null,
                null,
                null,
            )?.use { cursor ->
                if (!cursor.moveToFirst()) {
                    null
                } else {
                    (if (cursor.isNull(0)) null else cursor.getLong(0)) to
                        (if (cursor.isNull(1)) null else cursor.getLong(1))
                }
            }
        } catch (_: Exception) {
            null
        } ?: return
        if (documentPlausiblyOurs(facts.first, facts.second, entry.sizeBytes, entry.lastModified)) {
            delete(context, uri)
        }
    }

    /**
     * Like [AmuleMediaStore.liveCopy], for a document: no trash and no «pending». A provider
     * that does not find the document answers with no cursor; one that cannot be queried
     * (permission lost) is a doubt, and nothing is done on a doubt.
     */
    fun liveCopy(context: Context, uri: Uri, expectedSize: Long): LiveCopyState {
        val resolver = context.contentResolver
        return try {
            val rowFound = resolver.query(
                uri,
                arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID),
                null,
                null,
                null,
            )?.use { it.moveToFirst() } ?: false
            val realSize = if (rowFound) resolver.openFileDescriptor(uri, "r")?.use { it.statSize } else null
            liveCopyStateOf(rowFound, isPending = false, isTrashed = false, realSize, expectedSize)
        } catch (_: FileNotFoundException) {
            LiveCopyState.ABSENT
        } catch (_: Exception) {
            LiveCopyState.UNCERTAIN
        }
    }

    /** Best effort: a half-done copy that cannot be deleted stays there, and that is known. */
    fun delete(context: Context, uri: Uri) {
        try {
            DocumentsContract.deleteDocument(context.contentResolver, uri)
        } catch (_: Exception) {
            // Permission lost, or the document already gone.
        }
    }
}
