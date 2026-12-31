package dev.airoid.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.telephony.TelephonyManager
import android.util.Log

/** Wakes the app when the phone rings; this broadcast reaches apps that are not running. */
class CallReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != TelephonyManager.ACTION_PHONE_STATE_CHANGED) return
        val state = intent.getStringExtra(TelephonyManager.EXTRA_STATE) ?: return
        // Only a ringing phone starts anything: outgoing calls stay on the phone.
        if (!CallService.running && state != TelephonyManager.EXTRA_STATE_RINGING) return
        if (!MacLink.get(context).paired) return

        @Suppress("DEPRECATION") // still how the number arrives without being the dialer
        val number = intent.getStringExtra(TelephonyManager.EXTRA_INCOMING_NUMBER)
        val service = Intent(context, CallService::class.java).putExtra("state", state).putExtra("number", number)
        runCatching { context.startForegroundService(service) }
            .onFailure { Log.i("Airoid", "could not start for the call: $it") }
    }
}
