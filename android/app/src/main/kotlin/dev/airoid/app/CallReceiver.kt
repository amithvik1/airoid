package dev.airoid.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.telephony.TelephonyManager

/** Wakes the app when the phone rings; this broadcast reaches apps that are not running. */
class CallReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != TelephonyManager.ACTION_PHONE_STATE_CHANGED) return
        val state = intent.getStringExtra(TelephonyManager.EXTRA_STATE) ?: return
        if (!MacLink.get(context).paired) return

        @Suppress("DEPRECATION") // still how the number arrives without being the dialer
        val number = intent.getStringExtra(TelephonyManager.EXTRA_INCOMING_NUMBER)
        CallService.start(context, Intent(context, CallService::class.java).putExtra("state", state).putExtra("number", number))
    }
}

/** Links to the Mac again after a restart or an update. */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED && intent.action != Intent.ACTION_MY_PACKAGE_REPLACED) return
        if (MacLink.get(context).paired) CallService.start(context)
    }
}
