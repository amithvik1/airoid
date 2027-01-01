package dev.airoid.app

import android.os.Handler
import android.os.Looper
import android.telecom.Call
import android.telecom.CallAudioState
import android.telecom.InCallService

/**
 * Presses the phone's own mute while the Mac is the microphone, so the caller does not hear
 * themselves; also presses keys during the call. Android binds this during calls if the app has MANAGE_ONGOING_CALLS, which the
 * Mac grants over adb.
 */
class CallMuter : InCallService() {
    companion object {
        private var service: CallMuter? = null

        /** True while the Mac is carrying the call's sound. */
        var wanted = false
            set(value) {
                if (field == value) return
                field = value
                service?.setMuted(value)
            }

        private val main = Handler(Looper.getMainLooper())
        private var sounding: Call? = null
        private val quiet = Runnable { sounding?.stopDtmfTone(); sounding = null }

        /** Puts the call on hold, or takes it off. */
        fun hold(on: Boolean) {
            @Suppress("DEPRECATION")
            val call = service?.calls?.firstOrNull { it.state == Call.STATE_ACTIVE || it.state == Call.STATE_HOLDING } ?: return
            if (on) call.hold() else call.unhold()
        }

        /** A key pressed on the Mac, for "press 1 for..." menus. */
        @Suppress("DEPRECATION") // Call.details.state needs API 31, which is the minimum, but reads the same
        fun tone(digit: String) {
            val key = toneKey(digit) ?: return
            val call = service?.calls?.firstOrNull { it.state == Call.STATE_ACTIVE } ?: return
            main.removeCallbacks(quiet)
            quiet.run()
            call.playDtmfTone(key)
            sounding = call
            main.postDelayed(quiet, 200)
        }
    }

    private val callback = object : Call.Callback() {
        override fun onStateChanged(call: Call, state: Int) = apply()
    }

    private fun apply() {
        if (wanted) setMuted(true)
    }

    override fun onCreate() {
        super.onCreate()
        service = this
    }

    override fun onCallAdded(call: Call) {
        call.registerCallback(callback)
        apply()
    }

    override fun onCallRemoved(call: Call) = call.unregisterCallback(callback)

    // Android unmutes on its own when a call is answered.
    @Deprecated("Its replacement needs API 34")
    override fun onCallAudioStateChanged(audio: CallAudioState) {
        if (!audio.isMuted) apply()
    }

    override fun onDestroy() {
        service = null
        wanted = false
        super.onDestroy()
    }
}
