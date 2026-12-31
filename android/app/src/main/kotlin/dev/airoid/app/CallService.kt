package dev.airoid.app

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.net.Uri
import android.os.IBinder
import android.provider.ContactsContract.PhoneLookup
import android.telecom.TelecomManager
import android.telephony.TelephonyManager
import android.util.Log
import org.json.JSONObject

/** Holds the Mac connection while a call lasts. Its notification goes when the call does. */
class CallService : Service() {
    companion object {
        var running = false
            private set
    }

    private val link by lazy { MacLink.get(this) }
    private var number = ""
    private var name = ""

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        running = true
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        startForeground(1, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
        // The ringing broadcast comes twice, only once with the number.
        intent?.getStringExtra("number")?.takeIf { it.isNotEmpty() && it != number }?.let {
            number = it
            name = contactName(it)
        }
        val state = when (intent?.getStringExtra("state")) {
            TelephonyManager.EXTRA_STATE_RINGING -> "ringing"
            TelephonyManager.EXTRA_STATE_OFFHOOK -> "active"
            else -> "idle"
        }
        Log.i("Airoid", "call $state")
        link.onCommand = ::command
        link.report(JSONObject().put("type", "call").put("state", state).put("name", name).put("number", number))
        link.hold(this)
        if (state == "idle") stopSelf()
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        running = false
        link.onCommand = {}
        link.release(this)
        super.onDestroy()
    }

    @Suppress("DEPRECATION") // the replacements are only for the default dialer
    private fun command(type: String) {
        val telecom = getSystemService(TelecomManager::class.java)
        try {
            if (type == "answer") telecom.acceptRingingCall()
            if (type == "end") telecom.endCall()
        } catch (e: SecurityException) {
            Log.i("Airoid", "not allowed to $type: $e")
        }
    }

    private fun contactName(number: String): String {
        if (checkSelfPermission(Manifest.permission.READ_CONTACTS) != PackageManager.PERMISSION_GRANTED) return ""
        val uri = Uri.withAppendedPath(PhoneLookup.CONTENT_FILTER_URI, Uri.encode(number))
        return contentResolver.query(uri, arrayOf(PhoneLookup.DISPLAY_NAME), null, null, null)
            ?.use { if (it.moveToFirst()) it.getString(0) else null }.orEmpty()
    }

    private fun notification(): Notification {
        getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel("call", getString(R.string.call_channel), NotificationManager.IMPORTANCE_LOW)
        )
        return Notification.Builder(this, "call")
            .setSmallIcon(R.drawable.ic_launcher_foreground)
            .setContentTitle(getString(R.string.call_notice))
            .build()
    }
}
