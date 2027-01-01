package dev.airoid.app

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.content.res.Configuration
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.MediaCodec
import android.media.MediaCodecInfo.CodecCapabilities
import android.media.MediaFormat
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionConfig
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.util.Log
import android.view.Surface
import android.util.Size
import android.view.WindowManager
import okio.ByteString.Companion.toByteString
import org.json.JSONObject

private const val REQUEST = 7 // the "the Mac wants your screen" notification

/** Sends the screen to the Mac as H.264, after Android's own question has been answered yes. */
class MirrorService : Service() {
    companion object {
        private var live: MirrorService? = null

        /** The Mac asked. Android shows its question only over an app in front, hence the notification. */
        fun ask(context: Context) {
            live?.let { return it.wholePicture() }
            val open = Intent(context, ScreenShareActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            val notices = context.getSystemService(NotificationManager::class.java)
            notices.createNotificationChannel(NotificationChannel("mirror", context.getString(R.string.share_screen), NotificationManager.IMPORTANCE_HIGH))
            notices.notify(REQUEST, Notification.Builder(context, "mirror")
                .setSmallIcon(R.drawable.ic_launcher_foreground)
                .setContentTitle(context.getString(R.string.mirror_asked))
                .setContentText(context.getString(R.string.mirror_asked_detail))
                .setContentIntent(PendingIntent.getActivity(context, 0, open, PendingIntent.FLAG_IMMUTABLE))
                .setAutoCancel(true).setTimeoutAfter(60_000).build())
            runCatching { context.startActivity(open) } // works when Airoid is already on screen
        }

        fun refused(context: Context) = MacLink.get(context).send(JSONObject().put("type", "mirror-end"))
    }

    private var projection: MediaProjection? = null
    private var codec: MediaCodec? = null
    private var behind = false // pictures were dropped: nothing makes sense until a whole one

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        getSystemService(NotificationManager::class.java).run {
            createNotificationChannel(NotificationChannel("mirroring", getString(R.string.mirroring), NotificationManager.IMPORTANCE_LOW))
        }
        startForeground(2, Notification.Builder(this, "mirroring").setSmallIcon(R.drawable.ic_launcher_foreground)
            .setContentTitle(getString(R.string.mirroring)).build(), ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
        @Suppress("DEPRECATION") // the typed getter needs API 33
        val data = intent?.getParcelableExtra<Intent>("data")
        if (data == null || projection != null) {
            if (projection == null) stopSelf()
            return START_NOT_STICKY
        }
        live = this
        runCatching { start(data) }.onFailure {
            Log.i("Airoid", "mirror: $it")
            stopSelf()
        }
        return START_NOT_STICKY
    }

    private var display: VirtualDisplay? = null
    private var size = Size(0, 0)

    /** The screen's shape as it is held now, no longer than 1280 on a side. */
    private fun wanted(): Size {
        val screen = getSystemService(WindowManager::class.java).maximumWindowMetrics.bounds
        val scale = minOf(1f, 1280f / maxOf(screen.width(), screen.height()))
        return Size((screen.width() * scale).toInt() / 16 * 16, (screen.height() * scale).toInt() / 16 * 16)
    }

    private fun start(data: Intent) {
        val projection = getSystemService(MediaProjectionManager::class.java).getMediaProjection(Activity.RESULT_OK, data)!!
        this.projection = projection
        projection.registerCallback(object : MediaProjection.Callback() {
            override fun onStop() = stopSelf() // the user ended it from the status bar
        }, Handler(Looper.getMainLooper()))
        size = wanted()
        display = projection.createVirtualDisplay("Airoid", size.width, size.height, resources.displayMetrics.densityDpi,
            DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR, encode(size), null, null)
    }

    // The phone was turned: a new encoder of the new shape, on the same virtual display (Android allows only one).
    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        val display = display ?: return
        val now = wanted()
        if (now == size) return
        size = now
        runCatching {
            val old = codec
            val surface = encode(now)
            display.resize(now.width, now.height, resources.displayMetrics.densityDpi)
            display.surface = surface
            old?.stop()
            old?.release()
        }.onFailure {
            Log.i("Airoid", "mirror: $it")
            stopSelf()
        }
    }

    /** Starts an encoder and returns the surface to draw on. */
    private fun encode(size: Size): Surface {
        val format = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, size.width, size.height).apply {
            setInteger(MediaFormat.KEY_COLOR_FORMAT, CodecCapabilities.COLOR_FormatSurface)
            setInteger(MediaFormat.KEY_BIT_RATE, 4_000_000)
            setInteger(MediaFormat.KEY_FRAME_RATE, 30)
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 2)
            setLong(MediaFormat.KEY_REPEAT_PREVIOUS_FRAME_AFTER, 200_000) // a still screen must still arrive
            setInteger(MediaFormat.KEY_PREPEND_HEADER_TO_SYNC_FRAMES, 1)
        }
        val encoder = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
        codec = encoder
        encoder.setCallback(object : MediaCodec.Callback() {
            override fun onInputBufferAvailable(codec: MediaCodec, index: Int) {}
            override fun onOutputFormatChanged(codec: MediaCodec, format: MediaFormat) {}
            override fun onError(codec: MediaCodec, e: MediaCodec.CodecException) { stopSelf() }
            override fun onOutputBufferAvailable(codec: MediaCodec, index: Int, info: MediaCodec.BufferInfo) {
                if (codec !== this@MirrorService.codec) return // a late picture from before a turn
                runCatching {
                    val whole = info.flags and MediaCodec.BUFFER_FLAG_KEY_FRAME != 0
                    // The settings come again ahead of each whole picture.
                    if (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0) send(codec, index, info, whole)
                    codec.releaseOutputBuffer(index, false)
                }
            }
        })
        encoder.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        val surface = encoder.createInputSurface()
        encoder.start()
        return surface
    }

    private fun send(codec: MediaCodec, index: Int, info: MediaCodec.BufferInfo, whole: Boolean) {
        val pipe = MacLink.get(this).pipe() ?: return
        // A slow network must not pile up delay: calls and the rest share this connection.
        if (pipe.queueSize() > 1_000_000) {
            behind = true
            return
        }
        if (behind && !whole) return wholePicture()
        behind = false
        val picture = codec.getOutputBuffer(index) ?: return
        picture.position(info.offset)
        picture.limit(info.offset + info.size)
        pipe.send(picture.toByteString())
    }

    private fun wholePicture() {
        runCatching { codec?.setParameters(Bundle().apply { putInt(MediaCodec.PARAMETER_KEY_REQUEST_SYNC_FRAME, 0) }) }
    }

    override fun onDestroy() {
        live = null
        projection?.stop()
        runCatching { codec?.stop() }
        codec?.release()
        refused(this) // closes the Mac's window
        super.onDestroy()
    }
}

/** Invisible: puts up Android's "share your screen?" question. */
class ScreenShareActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        getSystemService(NotificationManager::class.java).cancel(REQUEST)
        if (savedInstanceState != null) return
        val projections = getSystemService(MediaProjectionManager::class.java)
        startActivityForResult(
            if (Build.VERSION.SDK_INT >= 34) projections.createScreenCaptureIntent(MediaProjectionConfig.createConfigForDefaultDisplay())
            else projections.createScreenCaptureIntent(), 1,
        )
    }

    @Deprecated("Fine for a plain Activity")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (resultCode == RESULT_OK && data != null) startForegroundService(Intent(this, MirrorService::class.java).putExtra("data", data))
        else MirrorService.refused(this)
        finish()
    }
}
