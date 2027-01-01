package dev.airoid.app

import android.content.Context
import android.content.Intent
import android.content.pm.ResolveInfo
import android.graphics.Bitmap
import android.graphics.Canvas
import android.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream

/** The apps in the launcher, one entry each, without Airoid itself. */
fun launchable(context: Context): List<ResolveInfo> = context.packageManager
    .queryIntentActivities(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER), 0)
    .filter { it.activityInfo.packageName != context.packageName }
    .distinctBy { it.activityInfo.packageName }

/** What the Mac's Apps page shows, in parts small enough for one message each. Slow: draws every icon. */
fun appParts(context: Context): List<String> = launchable(context)
    .map { it to it.loadLabel(context.packageManager).toString() }
    .sortedBy { it.second.lowercase() }
    .chunked(25)
    .map { part ->
        JSONArray(part.map { (info, name) ->
            val icon = Bitmap.createBitmap(96, 96, Bitmap.Config.ARGB_8888)
            info.loadIcon(context.packageManager).run {
                setBounds(0, 0, 96, 96)
                draw(Canvas(icon))
            }
            val png = ByteArrayOutputStream().also { icon.compress(Bitmap.CompressFormat.PNG, 100, it) }
            JSONObject().put("id", info.activityInfo.packageName).put("name", name)
                .put("icon", Base64.encodeToString(png.toByteArray(), Base64.NO_WRAP))
        }).toString()
    }
