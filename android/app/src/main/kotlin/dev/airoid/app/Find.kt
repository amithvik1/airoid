package dev.airoid.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.drawable.Icon
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.os.Handler
import android.os.Looper
import org.json.JSONObject

/** "Ring Phone" on the Mac: rings as an alarm, so silent mode does not hide it, for half a minute. */
object Find {
    const val STOP = "stop_ring"
    private var player: MediaPlayer? = null
    private var volume = 0
    private val main = Handler(Looper.getMainLooper())
    private var timeout: Runnable? = null

    fun start(context: Context) {
        val audio = context.getSystemService(AudioManager::class.java)
        if (player != null) return tell(context, true)
        // Not over a call.
        if (audio.mode != AudioManager.MODE_NORMAL) return tell(context, false)
        val sound = RingtoneManager.getActualDefaultRingtoneUri(context, RingtoneManager.TYPE_RINGTONE)
            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
        player = runCatching {
            MediaPlayer().apply {
                setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build())
                setDataSource(context, sound)
                isLooping = true
                prepare()
                start()
            }
        }.getOrNull() ?: return tell(context, false)
        volume = audio.getStreamVolume(AudioManager.STREAM_ALARM)
        runCatching { audio.setStreamVolume(AudioManager.STREAM_ALARM, audio.getStreamMaxVolume(AudioManager.STREAM_ALARM), 0) }
        timeout = Runnable { stop(context) }.also { main.postDelayed(it, 30_000) }
        notify(context)
        tell(context, true)
    }

    fun stop(context: Context) {
        val ringing = player ?: return tell(context, false)
        player = null
        ringing.release()
        timeout?.let { main.removeCallbacks(it) }
        val audio = context.getSystemService(AudioManager::class.java)
        runCatching { audio.setStreamVolume(AudioManager.STREAM_ALARM, volume, 0) }
        context.getSystemService(NotificationManager::class.java).cancel(NOTICE)
        tell(context, false)
    }

    private const val NOTICE = 5

    private fun notify(context: Context) {
        val notices = context.getSystemService(NotificationManager::class.java)
        notices.createNotificationChannel(NotificationChannel("find", context.getString(R.string.ringing), NotificationManager.IMPORTANCE_HIGH)
            .apply { setSound(null, null) })
        val stop = PendingIntent.getService(context, 0, Intent(context, CallService::class.java).putExtra(STOP, true),
            PendingIntent.FLAG_IMMUTABLE)
        notices.notify(NOTICE, Notification.Builder(context, "find").setSmallIcon(R.drawable.ic_launcher_foreground)
            .setContentTitle(context.getString(R.string.ringing))
            .setContentIntent(stop).setDeleteIntent(stop)
            .addAction(Notification.Action.Builder(null as Icon?, context.getString(R.string.stop), stop).build())
            .build())
    }

    private fun tell(context: Context, on: Boolean) =
        MacLink.get(context).send(JSONObject().put("type", "ring").put("on", if (on) "1" else "0"))
}
