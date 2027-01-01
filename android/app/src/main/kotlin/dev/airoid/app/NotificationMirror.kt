package dev.airoid.app

import android.app.Notification
import android.app.RemoteInput
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import org.json.JSONObject

/**
 * Passes new notifications on to the Mac, once the user turns on "Notification access" for Airoid.
 * Nothing is kept or changed on the phone; without a Mac they are simply not sent.
 */
class NotificationMirror : NotificationListenerService() {
    companion object {
        private var live: NotificationMirror? = null

        /** The reply typed on the Mac, put into the notification's own reply box. */
        fun reply(context: Context, key: String, text: String) {
            val action = live?.find(key)?.let(::replyAction)
            val sent = action != null && runCatching {
                val results = Bundle().apply { action.remoteInputs.forEach { putCharSequence(it.resultKey, text) } }
                val filled = Intent()
                RemoteInput.addResultsToIntent(action.remoteInputs, filled, results)
                action.actionIntent.send(context, 0, filled)
            }.isSuccess
            // Say so rather than lose what was typed.
            if (!sent) MacLink.get(context).send(JSONObject().put("type", "notification").put("app", "Airoid")
                .put("title", context.getString(R.string.reply_failed)).put("text", text))
        }

        fun clear(key: String) {
            live?.cancelNotification(key)
        }

        private fun replyAction(note: Notification) =
            note.actions?.firstOrNull { action -> action.remoteInputs?.any { it.allowFreeFormInput } == true }
    }

    private fun find(key: String) = runCatching { getActiveNotifications(arrayOf(key)) }.getOrNull()?.firstOrNull()?.notification

    override fun onListenerConnected() {
        live = this
    }

    override fun onListenerDisconnected() {
        live = null
    }


    private val sent = LinkedHashMap<String, String>() // apps re-post the same one on every update

    override fun onNotificationPosted(posted: StatusBarNotification) {
        if (!Share.on(this, Share.NOTICES) || !Share.showsApp(this, posted.packageName)) return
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
            .put("title", title?.toString().orEmpty().take(100)).put("text", text?.toString().orEmpty().take(500))
            .put("key", posted.key).put("reply", if (replyAction(note) != null) "1" else "0").toString())
    }

    override fun onNotificationRemoved(posted: StatusBarNotification) {
        sent.remove(posted.key)
    }
}
