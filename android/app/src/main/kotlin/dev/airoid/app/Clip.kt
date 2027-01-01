package dev.airoid.app

import android.annotation.SuppressLint
import android.app.Activity
import android.app.PendingIntent
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.service.quicksettings.TileService
import android.widget.Toast
import org.json.JSONObject

/**
 * Sends text to the Mac's clipboard: the text selected or shared, or else what is on the phone's.
 * Always on a tap, because Android hides the clipboard from apps in the background.
 */
class ClipActivity : Activity() {
    private var done = false

    // The clipboard can only be read once this window has focus.
    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (!hasFocus || done) return
        done = true
        // Some apps share a file as "text/plain": that is a file, not clipboard text.
        if (intent.hasExtra(Intent.EXTRA_STREAM)) {
            startActivity(Intent(intent).setClass(this, MainActivity::class.java))
            return finish()
        }
        val given = intent.getCharSequenceExtra(Intent.EXTRA_PROCESS_TEXT) ?: intent.getCharSequenceExtra(Intent.EXTRA_TEXT)
        val clip = if (given != null) null else getSystemService(ClipboardManager::class.java).primaryClip
        val item = clip?.takeIf { it.description.hasMimeType("image/*") }?.getItemAt(0)?.uri
        if (item != null) {
            CallService.start(this)
            Files.send(this, listOf(item), clip = true) // reads it now, while this window may
            return finish()
        }
        val text = clipText(given ?: clip?.takeIf { it.description.hasMimeType("text/*") }?.getItemAt(0)?.coerceToText(this))
        if (text == null) toast(applicationContext, R.string.clip_empty)
        else {
            CallService.start(this)
            // "Open on Mac" in the share sheet is this screen under another name.
            val link = text.trim().takeIf { intent.component?.className?.endsWith("OpenOnMac") == true && webAddress(it) }
            // Password managers mark what they copy, and the Mac must not keep that.
            val sensitive = clip?.description?.extras?.getBoolean(SENSITIVE) == true
            send(applicationContext, if (link == null) JSONObject().put("type", "clipboard").put("text", text)
                .apply { if (sensitive) put("sensitive", "1") }
                else JSONObject().put("type", "open").put("url", link), 50)
        }
        finish()
    }

    /** The link may still be coming up: try for 5 seconds. */
    private fun send(context: Context, message: JSONObject, tries: Int) {
        when {
            MacLink.get(context).pipe()?.send(message.toString()) == true -> toast(context, R.string.clip_sent)
            tries > 0 -> Handler(Looper.getMainLooper()).postDelayed({ send(context, message, tries - 1) }, 100)
            else -> toast(context, R.string.file_no_mac)
        }
    }

    private fun toast(context: Context, text: Int) = Toast.makeText(context, text, Toast.LENGTH_SHORT).show()
}

/** `ClipDescription.EXTRA_IS_SENSITIVE`, by its value: the constant is newer than Android 12. */
const val SENSITIVE = "android.content.extra.IS_SENSITIVE"

/** The button in Quick Settings. */
class ClipTile : TileService() {
    @SuppressLint("StartActivityAndCollapseDeprecated") // the replacement needs API 34
    @Suppress("DEPRECATION")
    override fun onClick() {
        val intent = Intent(this, ClipActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (Build.VERSION.SDK_INT >= 34) {
            startActivityAndCollapse(PendingIntent.getActivity(this, 0, intent, PendingIntent.FLAG_IMMUTABLE))
        } else startActivityAndCollapse(intent)
    }
}
