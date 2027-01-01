package dev.airoid.app

import android.app.Notification
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import org.json.JSONObject

/**
 * Passes new notifications on to the Mac, once the user turns on "Notification access" for Airoid.
 * Nothing is kept or changed on the phone; without a Mac they are simply not sent.
 */
class NotificationMirror : NotificationListenerService() {
    private val sent = LinkedHashMap<String, String>() // apps re-post the same one on every update

    override fun onNotificationPosted(posted: StatusBarNotification) {
        val note = posted.notification
        val title = note.extras.getCharSequence(Notification.EXTRA_TITLE)
        val text = note.extras.getCharSequence(Notification.EXTRA_BIG_TEXT) ?: note.extras.getCharSequence(Notification.EXTRA_TEXT)
        if (!mirrored(posted.packageName == packageName, note.flags, note.category, title, text)) return
        val pipe = MacLink.get(this).pipe() ?: return
        val content = "$title\n$text"
        if (sent.put(posted.key, content) == content) return
        if (sent.size > 100) sent.remove(sent.keys.first())
        val app = runCatching { packageManager.getApplicationInfo(posted.packageName, 0).loadLabel(packageManager) }.getOrDefault("")
        pipe.send(JSONObject().put("type", "notification").put("app", app.toString())
            .put("title", title?.toString().orEmpty().take(100)).put("text", text?.toString().orEmpty().take(500)).toString())
    }

    override fun onNotificationRemoved(posted: StatusBarNotification) {
        sent.remove(posted.key)
    }
}
