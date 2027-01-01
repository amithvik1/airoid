package dev.airoid.app

import android.app.NotificationManager
import android.content.ComponentName
import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadata
import android.media.session.MediaSessionManager
import android.media.session.PlaybackState
import android.util.Base64
import org.json.JSONObject
import java.io.ByteArrayOutputStream

/** What the Mac may look at and press: what is playing, and Do Not Disturb. */
object Remote {
    /** `action`: empty to only look, "toggle", "next" or "previous". */
    fun media(context: Context, action: String) {
        val reply = JSONObject().put("type", "media")
        val link = MacLink.get(context)
        // Throws without Notification access, which is also what allows this.
        val players = runCatching {
            context.getSystemService(MediaSessionManager::class.java)
                .getActiveSessions(ComponentName(context, NotificationMirror::class.java))
        }.getOrNull()
        if (!Share.on(context, Share.MEDIA) || players == null) return link.send(reply.put("denied", "1"))
        val player = players.firstOrNull { it.playbackState?.state == PlaybackState.STATE_PLAYING } ?: players.firstOrNull()
            ?: return link.send(reply)
        val playing = player.playbackState?.state == PlaybackState.STATE_PLAYING
        when (action) {
            "toggle" -> player.transportControls.run { if (playing) pause() else play() }
            "next" -> player.transportControls.skipToNext()
            "previous" -> player.transportControls.skipToPrevious()
        }
        val about = player.metadata ?: return link.send(reply)
        val title = about.getText(MediaMetadata.METADATA_KEY_TITLE) ?: return link.send(reply)
        reply.put("title", title.toString())
            .put("artist", about.getText(MediaMetadata.METADATA_KEY_ARTIST)?.toString().orEmpty())
            .put("playing", if (playing) "1" else "0")
        (about.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART) ?: about.getBitmap(MediaMetadata.METADATA_KEY_ART))?.let {
            val small = Bitmap.createScaledBitmap(it, 128, 128, true)
            val jpeg = ByteArrayOutputStream().also { out -> small.compress(Bitmap.CompressFormat.JPEG, 70, out) }
            reply.put("art", Base64.encodeToString(jpeg.toByteArray(), Base64.NO_WRAP))
        }
        link.send(reply)
    }

    fun quiet(context: Context, on: Boolean) {
        val notices = context.getSystemService(NotificationManager::class.java)
        if (!Share.on(context, Share.CONTROL) || !notices.isNotificationPolicyAccessGranted) return
        notices.setInterruptionFilter(
            if (on) NotificationManager.INTERRUPTION_FILTER_PRIORITY else NotificationManager.INTERRUPTION_FILTER_ALL)
    }
}
