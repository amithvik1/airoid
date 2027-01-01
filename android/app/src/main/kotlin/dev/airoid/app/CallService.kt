package dev.airoid.app

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.widget.Toast
import android.content.IntentFilter
import android.content.ClipboardManager
import android.content.ClipData
import android.content.BroadcastReceiver
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.net.Uri
import android.os.PersistableBundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.ContactsContract
import android.provider.ContactsContract.PhoneLookup
import android.telecom.TelecomManager
import android.telephony.TelephonyManager
import android.util.Log
import org.json.JSONObject
import kotlin.concurrent.thread

/**
 * Stays running once paired, so the Mac stays linked with the app closed. Android demands
 * a notification for that; it is the quietest kind there is.
 */
class CallService : Service() {
    companion object {
        fun start(context: Context, intent: Intent = Intent(context, CallService::class.java)) {
            runCatching { context.startForegroundService(intent) }
                .onFailure { Log.i("Airoid", "could not start: $it") }
        }
    }

    private val link by lazy { MacLink.get(this) }
    private val main = Handler(Looper.getMainLooper())
    private val texts by lazy { SmsMirror(this, link) }
    private var number = ""
    private var name = ""

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        link.onCommand = ::command
        registerReceiver(battery, IntentFilter(Intent.ACTION_BATTERY_CHANGED).apply {
            addAction(NotificationManager.ACTION_INTERRUPTION_FILTER_CHANGED) // Do Not Disturb
        })
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        startForeground(1, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
        if (!link.paired) {
            stopSelf()
            return START_NOT_STICKY
        }
        link.hold(this)
        if (intent?.getBooleanExtra(Find.STOP, false) == true) Find.stop(this)
        // No state: started to keep the link, not for a call.
        intent?.getStringExtra("state")?.let { call(it, intent.getStringExtra("number")) }
        return START_STICKY
    }

    private fun call(phoneState: String, incoming: String?) {
        // The ringing broadcast comes twice, only once with the number.
        incoming?.takeIf { it.isNotEmpty() && it != number }?.let {
            number = it
            name = contactName(it)
        }
        val state = when (phoneState) {
            TelephonyManager.EXTRA_STATE_RINGING -> "ringing"
            TelephonyManager.EXTRA_STATE_OFFHOOK -> "active"
            else -> "idle"
        }
        Log.i("Airoid", "call $state")
        if (state != "idle") if (link.state != R.string.connected) link.search()
        report(state)
        if (state == "idle") {
            CallMuter.wanted = false
            number = ""
            name = ""
        }
    }

    // Switched off, the Mac only ever hears that there is no call.
    private fun report(state: String) {
        val shared = Share.on(this, Share.CALLS)
        link.report(JSONObject().put("type", "call").put("state", if (shared) state else "idle")
            .put("name", if (shared && Share.on(this, Share.CONTACTS)) name else "").put("number", if (shared) number else ""))
    }

    override fun onDestroy() {
        Find.stop(this)
        link.onCommand = {}
        unregisterReceiver(battery)
        texts.close()
        Files.disconnected(this)
        link.release(this)
        super.onDestroy()
    }

    @Suppress("DEPRECATION") // the replacements are only for the default dialer
    private fun command(message: JSONObject) {
        val telecom = getSystemService(TelecomManager::class.java)
        val type = message.optString("type")
        if (!Share.on(this, Share.CALLS) && type in setOf("answer", "end", "dial", "dtmf", "mute", "hold")) {
            if (type == "dial") dialFailed()
            return
        }
        try {
            when (type) {
                "answer" -> telecom.acceptRingingCall()
                "clipboard" -> copy(message.optString("text"), message.optString("quiet") == "1", message.optString("sensitive") == "1")
                "open" -> offer(message.optString("url"))
                "photos" -> Browse.photos(this, message.optString("offset").toIntOrNull() ?: 0)
                "photo-get" -> Browse.sendPhoto(this, message.optString("id"))
                "dir" -> Browse.folder(this, message.optString("path"))
                "file-get" -> Browse.sendFile(this, message.optString("path"))
                "notification-reply" -> NotificationMirror.reply(this, message.optString("key"), message.optString("text"))
                "notification-clear" -> NotificationMirror.clear(message.optString("key"))
                "end" -> telecom.endCall()
                "dial" -> dial(telecom, message.optString("number"))
                "contacts" -> sendContacts()
                "sms" -> texts.send()
                "sms-send" -> texts.reply(message.optString("to"), message.optString("text"))
                "apps" -> sendApps()
                "file", "chunk", "file-end", "file-done", "file-failed" -> Files.receive(this, message)
                "disconnected" -> {
                    Files.disconnected(this)
                    texts.stop()
                    stopService(Intent(this, MirrorService::class.java))
                }
                "mirror-start" -> MirrorService.ask(this)
                "mirror-stop" -> stopService(Intent(this, MirrorService::class.java))
                "ring" -> if (message.optString("on") == "1") Find.start(this) else Find.stop(this)
                "hold" -> CallMuter.hold(message.optString("on") == "1")
                "media" -> Remote.media(this, message.optString("do"))
                "set-dnd" -> Remote.quiet(this, message.optString("on") == "1")
                "dtmf" -> CallMuter.tone(message.optString("digit"))
                "mute" -> CallMuter.wanted = message.optString("on") == "1"
            }
        } catch (e: SecurityException) {
            Log.i("Airoid", "not allowed to $type: $e")
            if (type == "dial") dialFailed()
        }
    }

    // Any app may write the clipboard from the background; only reading it is restricted.
    private fun copy(text: String, quiet: Boolean, sensitive: Boolean) {
        if (text.isEmpty()) return
        val clip = ClipData.newPlainText(getString(R.string.app_name), text)
        if (sensitive) clip.description.extras = PersistableBundle().apply { putBoolean(SENSITIVE, true) }
        getSystemService(ClipboardManager::class.java).setPrimaryClip(clip)
        if (!quiet) Toast.makeText(this, R.string.clip_received, Toast.LENGTH_SHORT).show()
    }

    // Android lets nothing open a page from the background, so it is offered in a notification.
    private fun offer(url: String) {
        if (!webAddress(url)) return
        val notices = getSystemService(NotificationManager::class.java)
        notices.createNotificationChannel(NotificationChannel("open", getString(R.string.open_link), NotificationManager.IMPORTANCE_HIGH))
        val open = PendingIntent.getActivity(this, 0, Intent(Intent.ACTION_VIEW, Uri.parse(url)),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        notices.notify(3, Notification.Builder(this, "open").setSmallIcon(R.drawable.ic_launcher_foreground)
            .setContentTitle(getString(R.string.open_link)).setContentText(url)
            .setContentIntent(open).setAutoCancel(true).build())
    }

    // Android repeats this for every small change; the Mac only needs new figures.
    private val battery = object : BroadcastReceiver() {
        private var last = ""
        override fun onReceive(context: Context, intent: Intent) {
            val status = phoneStatus(context)
            if (status.toString() != last) {
                last = status.toString()
                link.send(status)
            }
        }
    }

    private fun dial(telecom: TelecomManager, wanted: String) {
        val clean = dialable(wanted) ?: return dialFailed()
        // Throws without the permission.
        telecom.placeCall(Uri.fromParts("tel", clean, null), null)
    }

    private fun dialFailed() =
        link.send(JSONObject().put("type", "call").put("state", "idle").put("failed", "1"))

    private fun sendContacts() {
        val shared = Share.on(this, Share.CONTACTS)
        if (shared && checkSelfPermission(Manifest.permission.READ_CONTACTS) != PackageManager.PERMISSION_GRANTED) return
        thread {
            // Switched off: an empty list, so the Mac drops what it had.
            val parts = contactParts(if (shared) readContacts() else emptyList())
            main.post {
                parts.forEachIndexed { index, part ->
                    val message = JSONObject().put("type", "contacts").put("list", part)
                    if (index == 0) message.put("first", "1")
                    link.send(message)
                }
            }
        }
    }

    private fun sendApps() = thread {
        // Switched off: an empty list, so the Mac drops what it had.
        val parts = if (Share.on(this, Share.APPS)) appParts(this) else listOf("[]")
        main.post {
            parts.forEachIndexed { index, part ->
                val message = JSONObject().put("type", "apps").put("list", part)
                if (index == 0) message.put("first", "1")
                link.send(message)
            }
        }
    }

    private fun readContacts(): List<Pair<String, String>> {
        val phone = ContactsContract.CommonDataKinds.Phone.CONTENT_URI
        val columns = arrayOf(ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME, ContactsContract.CommonDataKinds.Phone.NUMBER)
        return contentResolver.query(phone, columns, null, null, "${columns[0]} COLLATE LOCALIZED")?.use {
            buildList { while (it.moveToNext()) add(it.getString(0).orEmpty() to it.getString(1).orEmpty()) }
        }.orEmpty()
    }

    private fun contactName(number: String): String {
        if (checkSelfPermission(Manifest.permission.READ_CONTACTS) != PackageManager.PERMISSION_GRANTED) return ""
        val uri = Uri.withAppendedPath(PhoneLookup.CONTENT_FILTER_URI, Uri.encode(number))
        return contentResolver.query(uri, arrayOf(PhoneLookup.DISPLAY_NAME), null, null, null)
            ?.use { if (it.moveToFirst()) it.getString(0) else null }.orEmpty()
    }

    private fun notification(): Notification {
        getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel("link", getString(R.string.link_channel), NotificationManager.IMPORTANCE_MIN)
        )
        return Notification.Builder(this, "link")
            .setSmallIcon(R.drawable.ic_launcher_foreground)
            .setContentTitle(getString(R.string.link_notice))
            .build()
    }
}
