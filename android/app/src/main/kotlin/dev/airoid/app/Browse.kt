package dev.airoid.app

import android.Manifest
import android.content.ContentUris
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.util.Base64
import android.util.Log
import android.util.Size
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import kotlin.concurrent.thread

/** What the Mac's Photos and Phone files add-ons look at. Each needs its switch and Android's permission. */
object Browse {
    private const val PAGE = 60

    val photoPermission = if (Build.VERSION.SDK_INT >= 33) Manifest.permission.READ_MEDIA_IMAGES
        else Manifest.permission.READ_EXTERNAL_STORAGE

    private fun photosAllowed(context: Context) = Share.on(context, Share.PHOTOS) &&
        context.checkSelfPermission(photoPermission) == PackageManager.PERMISSION_GRANTED

    private fun filesAllowed(context: Context) = Share.on(context, Share.STORAGE) && Environment.isExternalStorageManager()

    fun photos(context: Context, offset: Int) {
        val link = MacLink.get(context)
        if (!photosAllowed(context)) return link.send(JSONObject().put("type", "photos").put("denied", "1"))
        thread {
            runCatching {
                val found = newest(context, offset.coerceAtLeast(0))
                val more = found.size > PAGE
                val parts = found.take(PAGE).chunked(20).ifEmpty { listOf(emptyList()) }
                parts.forEachIndexed { index, part ->
                    val message = JSONObject().put("type", "photos")
                        .put("list", JSONArray(part.map { (id, name) -> photo(context, id, name) }).toString())
                    if (index == 0 && offset == 0) message.put("first", "1")
                    if (more) message.put("more", "1")
                    android.os.Handler(android.os.Looper.getMainLooper()).post { link.send(message) }
                }
            }.onFailure { Log.i("Airoid", "photos: $it") }
        }
    }

    /** One more than a page, to tell whether there is another. */
    private fun newest(context: Context, offset: Int): List<Pair<Long, String>> {
        val query = Bundle().apply {
            putStringArray(android.content.ContentResolver.QUERY_ARG_SORT_COLUMNS, arrayOf(MediaStore.Images.Media.DATE_ADDED))
            putInt(android.content.ContentResolver.QUERY_ARG_SORT_DIRECTION, android.content.ContentResolver.QUERY_SORT_DIRECTION_DESCENDING)
            putInt(android.content.ContentResolver.QUERY_ARG_LIMIT, PAGE + 1)
            putInt(android.content.ContentResolver.QUERY_ARG_OFFSET, offset)
        }
        val columns = arrayOf(MediaStore.Images.Media._ID, MediaStore.Images.Media.DISPLAY_NAME)
        return context.contentResolver.query(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, columns, query, null)?.use {
            buildList { while (size <= PAGE && it.moveToNext()) add(it.getLong(0) to it.getString(1).orEmpty()) }
        }.orEmpty()
    }

    private fun photoUri(id: Long) = ContentUris.withAppendedId(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, id)

    private fun photo(context: Context, id: Long, name: String): JSONObject {
        val photo = JSONObject().put("id", id.toString()).put("name", name)
        runCatching {
            val bitmap = context.contentResolver.loadThumbnail(photoUri(id), Size(256, 256), null)
            val jpeg = ByteArrayOutputStream().also { bitmap.compress(android.graphics.Bitmap.CompressFormat.JPEG, 75, it) }
            photo.put("thumb", Base64.encodeToString(jpeg.toByteArray(), Base64.NO_WRAP))
        }
        return photo
    }

    fun sendPhoto(context: Context, id: String) {
        val number = id.toLongOrNull() ?: return
        if (photosAllowed(context)) Files.send(context, listOf(photoUri(number)))
    }

    private fun root() = Environment.getExternalStorageDirectory()

    fun folder(context: Context, path: String) {
        val link = MacLink.get(context)
        val reply = JSONObject().put("type", "dir")
        val folder = if (filesAllowed(context)) inside(root(), path)?.takeIf { it.isDirectory } else null
        if (folder == null) return link.send(reply.put(if (filesAllowed(context)) "path" else "denied", if (filesAllowed(context)) "" else "1"))
        // shortcut: the first 1000 entries; page them like photos if a folder that big matters.
        val entries = folder.listFiles().orEmpty().filter { !it.name.startsWith(".") }
            .sortedWith(compareBy<File>({ !it.isDirectory }, { it.name.lowercase() })).take(1_000)
            .map { JSONObject().put("name", it.name).put("dir", it.isDirectory).put("size", if (it.isDirectory) 0 else it.length()) }
        link.send(reply.put("path", path).put("list", JSONArray(entries).toString()))
    }

    fun sendFile(context: Context, path: String) {
        if (!filesAllowed(context)) return
        inside(root(), path)?.takeIf { it.isFile }?.let { Files.send(context, it) }
    }
}

/** `path` under `root`, or null if it would lead out of it. */
fun inside(root: File, path: String): File? {
    val file = File(root, path).canonicalFile
    val top = root.canonicalFile
    return file.takeIf { it == top || it.path.startsWith(top.path + File.separator) }
}
