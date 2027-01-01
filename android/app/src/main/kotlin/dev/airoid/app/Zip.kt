package dev.airoid.app

import android.content.Context
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import android.widget.Toast
import java.io.File
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import kotlin.concurrent.thread

/** A folder picked on the phone goes to the Mac as a zip of itself: the transfer only knows files. */
fun sendFolder(context: Context, tree: Uri) {
    val app = context.applicationContext
    thread {
        runCatching {
            val top = DocumentsContract.getTreeDocumentId(tree)
            val name = safeName(top.substringAfterLast(':').substringAfterLast('/').ifEmpty { "folder" })
            val folder = File(app.cacheDir, "zip").apply { deleteRecursively(); mkdirs() }
            val zip = File(folder, "$name.zip")
            var count = 0
            ZipOutputStream(zip.outputStream()).use { out ->
                fun add(id: String, path: String) {
                    val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, id)
                    val columns = arrayOf(Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE)
                    app.contentResolver.query(children, columns, null, null, null)?.use {
                        while (it.moveToNext()) {
                            check(++count <= 10_000) { "too many files" }
                            val child = path + "/" + safeName(it.getString(1).orEmpty())
                            if (it.getString(2) == Document.MIME_TYPE_DIR) add(it.getString(0), child)
                            else {
                                out.putNextEntry(ZipEntry(child))
                                app.contentResolver.openInputStream(DocumentsContract.buildDocumentUriUsingTree(tree, it.getString(0)))
                                    ?.use { input -> input.copyTo(out) }
                                out.closeEntry()
                            }
                        }
                    }
                }
                add(top, name)
            }
            Files.send(app, zip)
        }.onFailure {
            android.os.Handler(android.os.Looper.getMainLooper()).post {
                Toast.makeText(app, R.string.file_unreadable, Toast.LENGTH_LONG).show()
            }
        }
    }
}
