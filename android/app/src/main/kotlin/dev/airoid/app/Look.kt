package dev.airoid.app

import android.app.Activity
import android.app.Application
import android.app.UiModeManager
import android.content.Context
import android.content.res.Configuration
import android.os.Bundle
import com.google.android.material.color.ColorResourcesOverride
import kotlin.math.pow
import kotlin.math.roundToInt

/** Light or dark, and the accent, as the owner picked them. */
object Look {
    val presets = listOf(
        R.string.lime to 0xB0E298, R.string.mint to 0x9ED4C3, R.string.sage to 0xAFC8A4, R.string.sky to 0xA9C8E8,
        R.string.lavender to 0xBFB3E3, R.string.rose to 0xE8B4C0, R.string.peach to 0xEFC3A4,
    )

    private fun prefs(context: Context) = context.getSharedPreferences("look", Context.MODE_PRIVATE)
    fun accent(context: Context) = prefs(context).getInt("accent", presets[0].second)
    fun setAccent(context: Context, color: Int) = prefs(context).edit().putInt("accent", color and 0xFFFFFF).apply()
    fun mode(context: Context) = prefs(context).getInt("mode", UiModeManager.MODE_NIGHT_AUTO)

    /** Android remembers this for the app and redraws its screens. AUTO follows the phone. */
    fun setMode(context: Context, mode: Int) {
        prefs(context).edit().putInt("mode", mode).apply()
        context.getSystemService(UiModeManager::class.java).setApplicationNightMode(mode)
    }

    /** Puts the accent over the colours in res, before a screen is built. */
    fun apply(activity: Activity) {
        if (activity is ClipActivity || activity is ScreenShareActivity) return // nothing to see, and they must stay see-through
        val night = activity.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
        val surface = activity.getColor(R.color.surface) and 0xFFFFFF
        val raised = activity.getColor(R.color.raised) and 0xFFFFFF
        val picked = accent(activity)
        val accent = legible(picked, raised)
        val colors = mapOf(
            R.color.accent to accent,
            R.color.on_accent to inkOn(accent),
            R.color.tonal to mix(surface, picked, if (night) 0.16 else 0.28),
        ).mapValues { it.value or 0xFF000000.toInt() }
        if (ColorResourcesOverride.getInstance()?.applyIfPossible(activity, colors) != true) return
        // That call also puts Material's own white placeholders into the theme; ours goes back on top.
        activity.theme.applyStyle(R.style.Airoid, true)
    }
}

class App : Application() {
    override fun onCreate() {
        super.onCreate()
        registerActivityLifecycleCallbacks(object : ActivityLifecycleCallbacks {
            override fun onActivityPreCreated(activity: Activity, state: Bundle?) = Look.apply(activity)
            override fun onActivityCreated(activity: Activity, state: Bundle?) {}
            override fun onActivityStarted(activity: Activity) {}
            override fun onActivityResumed(activity: Activity) {}
            override fun onActivityPaused(activity: Activity) {}
            override fun onActivityStopped(activity: Activity) {}
            override fun onActivitySaveInstanceState(activity: Activity, state: Bundle) {}
            override fun onActivityDestroyed(activity: Activity) {}
        })
    }
}

// The same sums as Tint.swift on the Mac. Colours are 0xRRGGBB.

/** `color`, moved towards white or black only as far as it takes to read on `ground` (WCAG 4.5:1). */
fun legible(color: Int, ground: Int): Int {
    val end = if (luminance(ground) < 0.2) 0xFFFFFF else 0x000000
    var step = 0
    var result = color
    while (contrast(result, ground) < 4.5 && step < 20) result = mix(color, end, ++step * 0.05)
    return result
}

/** Text to put on a fill of `color`. */
fun inkOn(color: Int): Int {
    val dark = mix(color, 0x000000, 0.8)
    return if (contrast(dark, color) >= 4.5) dark else 0xFFFFFF
}

fun mix(a: Int, b: Int, share: Double): Int = listOf(16, 8, 0).fold(0) { result, shift ->
    val from = a shr shift and 0xFF
    val to = b shr shift and 0xFF
    result or ((from + (to - from) * share.coerceAtMost(1.0)).roundToInt() shl shift)
}

fun contrast(a: Int, b: Int): Double {
    val x = luminance(a)
    val y = luminance(b)
    return (maxOf(x, y) + 0.05) / (minOf(x, y) + 0.05)
}

private fun luminance(color: Int): Double {
    val (r, g, b) = listOf(16, 8, 0).map { shift ->
        val v = (color shr shift and 0xFF) / 255.0
        if (v <= 0.03928) v / 12.92 else ((v + 0.055) / 1.055).pow(2.4)
    }
    return 0.2126 * r + 0.7152 * g + 0.0722 * b
}
