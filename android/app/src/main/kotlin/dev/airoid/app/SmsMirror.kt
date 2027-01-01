package dev.airoid.app

import android.Manifest
import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.database.ContentObserver
import android.os.Handler
import android.os.Looper
import android.provider.Telephony.Sms
import android.telephony.SmsManager
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import kotlin.concurrent.thread

private const val SENT = "dev.airoid.app.TEXT_SENT"

/** Sends the latest text messages to the Mac when it asks, and again when they change, until it leaves. */
class SmsMirror(private val context: Context, private val link: MacLink) {
    private val main = Handler(Looper.getMainLooper())
    private var watching = false
    private val refresh = Runnable { send() }
    private val observer = object : ContentObserver(main) {
        // One arriving text changes the store several times.
        override fun onChange(selfChange: Boolean) {
            main.removeCallbacks(refresh)
            main.postDelayed(refresh, 1_000)
        }
    }

    fun send() {
        if (!Share.on(context, Share.TEXTS) ||
            context.checkSelfPermission(Manifest.permission.READ_SMS) != PackageManager.PERMISSION_GRANTED) {
            stop()
            return link.send(JSONObject().put("type", "sms").put("denied", "1"))
        }
        if (!watching) {
            context.contentResolver.registerContentObserver(android.provider.Telephony.MmsSms.CONTENT_URI, true, observer)
            watching = true
        }
        thread {
            val parts = runCatching { read().chunked(10) }.onFailure { Log.i("Airoid", "texts: $it") }.getOrNull()
                ?: return@thread
            main.post {
                parts.ifEmpty { listOf(emptyList()) }.forEachIndexed { index, part ->
                    val message = JSONObject().put("type", "sms").put("list", JSONArray(part).toString())
                    if (index == 0) {
                        message.put("first", "1")
                        if (canSend()) message.put("send", "1")
                    }
                    link.send(message)
                }
            }
        }
    }

    private fun canSend() = Share.on(context, Share.REPLIES) &&
        context.checkSelfPermission(Manifest.permission.SEND_SMS) == PackageManager.PERMISSION_GRANTED

    private val results = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (resultCode != Activity.RESULT_OK) failed(intent.getStringExtra("to").orEmpty(), intent.getStringExtra("text").orEmpty())
        }
    }
    private var listening = false

    /** A text typed on the Mac. Android keeps a copy in the phone's messages app by itself. */
    fun reply(number: String, text: String) {
        val wanted = textToSend(number, text).takeIf { Share.on(context, Share.TEXTS) && canSend() }
            ?: return failed(number, text)
        val (to, body) = wanted
        if (!listening) {
            context.registerReceiver(results, IntentFilter(SENT), Context.RECEIVER_NOT_EXPORTED)
            listening = true
        }
        runCatching {
            val manager = context.getSystemService(SmsManager::class.java)
            val parts = manager.divideMessage(body)
            val done = PendingIntent.getBroadcast(context, body.hashCode(),
                Intent(SENT).setPackage(context.packageName).putExtra("to", to).putExtra("text", body),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            manager.sendMultipartTextMessage(to, null, parts, ArrayList(parts.map { done }), null)
        }.onFailure {
            Log.i("Airoid", "text not sent: $it")
            failed(to, body)
        }
    }

    // Say so rather than lose what was typed.
    private fun failed(number: String, text: String) = link.send(JSONObject().put("type", "notification").put("app", "Airoid")
        .put("title", context.getString(R.string.text_failed, number)).put("text", text))

    fun close() {
        stop()
        if (listening) context.unregisterReceiver(results)
        listening = false
    }

    // shortcut: the latest 200 SMS only; RCS chats and picture messages are not in this store.
    private fun read(): List<JSONObject> = context.contentResolver.query(
        Sms.CONTENT_URI, arrayOf(Sms.ADDRESS, Sms.BODY, Sms.DATE, Sms.TYPE),
        "${Sms.TYPE} IN (${Sms.MESSAGE_TYPE_INBOX}, ${Sms.MESSAGE_TYPE_SENT})", null, "${Sms.DATE} DESC",
    )?.use {
        buildList {
            while (size < 200 && it.moveToNext()) add(
                JSONObject().put("from", it.getString(0).orEmpty()).put("body", it.getString(1).orEmpty().take(2_000))
                    .put("date", it.getLong(2)).put("sent", it.getInt(3) == Sms.MESSAGE_TYPE_SENT)
            )
        }
    }.orEmpty()

    fun stop() {
        main.removeCallbacks(refresh)
        if (watching) context.contentResolver.unregisterContentObserver(observer)
        watching = false
    }
}
