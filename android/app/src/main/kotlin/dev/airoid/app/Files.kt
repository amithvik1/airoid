package dev.airoid.app

import android.app.WallpaperManager
import android.content.ClipData
import android.content.ClipboardManager
import androidx.core.content.FileProvider
import java.io.File
import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.util.Base64
import android.widget.Toast
import org.json.JSONObject
import java.io.InputStream
import java.io.OutputStream
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors

/** Files to and from the Mac; the messages are described in the Mac's FileShare.swift. */
object Files {
    private const val PIECE = 32 * 1024
    private const val MOST_QUEUED = 512 * 1024L // more would hold up call messages

    /** `use`: "clip" or "wall" for a picture that goes to the clipboard or wallpaper instead of Downloads. */
    private class Incoming(val uri: Uri, val out: OutputStream, val name: String, val size: Long,
        val use: String = "", var done: Long = 0)

    private val main = Handler(Looper.getMainLooper())
    private val receiver = Executors.newSingleThreadExecutor()
    private val sender = Executors.newSingleThreadExecutor()
    private val incoming = HashMap<String, Incoming>() // used on `receiver` only
    private val sent = ConcurrentHashMap<String, String>() // id to name, until the Mac has saved it
    private val refused = ConcurrentHashMap.newKeySet<String>()

    private fun toast(context: Context, text: String) {
        main.post { Toast.makeText(context.applicationContext, text, Toast.LENGTH_LONG).show() }
    }

    private fun reply(context: Context, type: String, id: String) {
        val message = JSONObject().put("type", type).put("id", id)
        main.post { MacLink.get(context).send(message) }
    }

    fun receive(context: Context, message: JSONObject) {
        val app = context.applicationContext
        val id = message.optString("id").ifEmpty { return }
        val type = message.optString("type")
        if (type == "file-done") return sent.remove(id)?.let { toast(app, app.getString(R.string.file_sent, it)) } ?: Unit
        if (type == "file-failed" && sent.containsKey(id)) return refused.add(id).let {
            sent.remove(id)?.let { toast(app, app.getString(R.string.file_not_sent, it)) } ?: Unit
        }
        receiver.execute {
            try {
                when (type) {
                    "file" -> begin(app, id, message)
                    "chunk" -> incoming[id]?.let {
                        val data = Base64.decode(message.getString("data"), Base64.NO_WRAP)
                        check(it.done + data.size <= it.size) { "more than announced" }
                        it.out.write(data)
                        it.done += data.size
                    }
                    "file-end" -> incoming[id]?.let {
                        check(it.done == it.size) { "incomplete" }
                        it.out.close()
                        if (it.use.isEmpty()) app.contentResolver.update(it.uri, ContentValues().apply { put(MediaStore.Downloads.IS_PENDING, 0) }, null, null)
                        incoming.remove(id)
                        reply(app, "file-done", id)
                        if (it.use == "wall") applyWallpaper(app, it.uri)
                        if (it.use == "clip") main.post {
                            app.getSystemService(ClipboardManager::class.java)
                                .setPrimaryClip(ClipData.newUri(app.contentResolver, it.name, it.uri))
                        }
                        toast(app, when (it.use) {
                            "clip" -> app.getString(R.string.clip_received)
                            "wall" -> app.getString(R.string.wall_received)
                            else -> app.getString(R.string.file_received, it.name)
                        })
                    }
                    "file-failed" -> discard(app, id)
                }
            } catch (e: Exception) {
                discard(app, id)
                reply(app, "file-failed", id)
                toast(app, app.getString(R.string.file_not_received))
            }
        }
    }

    private fun begin(context: Context, id: String, message: JSONObject) {
        val name = safeName(message.optString("name"))
        val use = message.optString("use")
        if (use == "clip" || use == "wall") {
            check(use == "clip" || Share.on(context, Share.CONTROL)) { "not allowed to change the wallpaper" }
            // One at a time is all a clipboard or a wallpaper holds.
            val folder = File(context.cacheDir, "clip").apply { deleteRecursively(); mkdirs() }
            val file = File(folder, name)
            val uri = FileProvider.getUriForFile(context, "${context.packageName}.files", file)
            incoming[id] = Incoming(uri, file.outputStream(), name, message.getString("size").toLong(), use)
            return
        }
        val values = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, name) // Android renames rather than overwrites
            put(MediaStore.Downloads.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/Airoid")
            put(MediaStore.Downloads.IS_PENDING, 1)
        }
        val uri = checkNotNull(context.contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values))
        val out = checkNotNull(context.contentResolver.openOutputStream(uri))
        incoming[id] = Incoming(uri, out, name, message.getString("size").toLong())
    }

    private fun applyWallpaper(context: Context, uri: Uri) {
        context.contentResolver.openInputStream(uri)?.use { WallpaperManager.getInstance(context).setStream(it) }
    }

    private fun discard(context: Context, id: String) {
        val file = incoming.remove(id) ?: return
        runCatching { file.out.close() }
        runCatching { context.contentResolver.delete(file.uri, null, null) }
    }

    fun disconnected(context: Context) {
        val app = context.applicationContext
        receiver.execute { incoming.keys.toList().forEach { discard(app, it) } }
        sent.values.forEach { toast(app, app.getString(R.string.file_not_sent, it)) }
        sent.clear()
    }

    /** Sends to the Mac's Downloads. Opens the files now: the permission to read them may not last. */
    /** A file from the phone's storage, which the caller has checked may go. */
    fun send(context: Context, file: File) {
        val app = context.applicationContext
        sender.execute {
            val stream = runCatching { file.inputStream() }.getOrNull()
            if (stream == null) toast(app, app.getString(R.string.file_unreadable))
            else push(app, safeName(file.name), file.length(), stream)
        }
    }

    fun send(context: Context, uris: List<Uri>, clip: Boolean = false) {
        val app = context.applicationContext
        // Only content other apps hand over, never a path to this app's own files.
        for (uri in uris.filter { it.scheme == "content" }) {
            val opened = runCatching { open(app, uri) }.getOrNull()
            if (opened == null) toast(app, app.getString(R.string.file_unreadable))
            else sender.execute { push(app, opened.first, opened.second, opened.third, clip) }
        }
    }

    private fun open(context: Context, uri: Uri): Triple<String, Long, InputStream> {
        var name = "file"
        var size = -1L
        context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE), null, null, null)?.use {
            if (it.moveToFirst()) {
                it.getString(0)?.let { found -> name = found }
                if (!it.isNull(1)) size = it.getLong(1)
            }
        }
        if (size < 0) size = context.contentResolver.openFileDescriptor(uri, "r")!!.use { it.statSize }
        check(size >= 0)
        return Triple(safeName(name), size, context.contentResolver.openInputStream(uri)!!)
    }

    private fun push(context: Context, name: String, size: Long, stream: InputStream, clip: Boolean = false): Unit = stream.use {
        val link = MacLink.get(context)
        // Just opened from another app's share menu: the link may still be coming up.
        var tries = 0
        while (link.pipe() == null && tries++ < 100) Thread.sleep(100)
        val socket = link.pipe()
        if (socket == null) return toast(context, context.getString(R.string.file_no_mac))
        val id = UUID.randomUUID().toString()
        fun message(type: String) = JSONObject().put("type", type).put("id", id)
        sent[id] = name
        toast(context, context.getString(R.string.file_sending, name))
        val ok = runCatching {
            check(socket.send(message("file").put("name", name).put("size", size.toString()).put("use", if (clip) "clip" else "").toString()))
            val buffer = ByteArray(PIECE)
            var total = 0L
            while (true) {
                val count = stream.read(buffer)
                if (count < 0) break
                while (socket.queueSize() > MOST_QUEUED) {
                    check(link.pipe() === socket && id !in refused)
                    Thread.sleep(10)
                }
                check(link.pipe() === socket && id !in refused)
                check(socket.send(message("chunk").put("data", Base64.encodeToString(buffer, 0, count, Base64.NO_WRAP)).toString()))
                total += count
            }
            check(total == size && socket.send(message("file-end").toString()))
        }.isSuccess
        if (!ok) {
            socket.send(message("file-failed").toString())
            sent.remove(id)?.let { toast(context, context.getString(R.string.file_not_sent, it)) }
        }
        refused.remove(id)
    }
}
