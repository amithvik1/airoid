package dev.airoid.app

import android.content.Context

/** What the owner has switched on to share with the Mac. Android's permissions are asked for apart from this. */
object Share {
    const val CALLS = "calls"
    const val CONTACTS = "contacts"
    const val TEXTS = "texts"
    const val NOTICES = "notices"
    const val APPS = "apps"
    const val REPLIES = "replies" // sending texts for the Mac: costs money, so off until switched on

    const val PHOTOS = "photos"
    const val STORAGE = "storage"
    const val MEDIA = "media"
    const val CONTROL = "control" // the Mac may change Do Not Disturb and the wallpaper
    // Costly or wide open, so off until switched on.
    private val off = setOf(REPLIES, PHOTOS, STORAGE, CONTROL)

    fun prefs(context: Context) = context.getSharedPreferences("share", Context.MODE_PRIVATE)
    fun on(context: Context, what: String) = prefs(context).getBoolean(what, what !in off)
    fun set(context: Context, what: String, on: Boolean) = prefs(context).edit().putBoolean(what, on).apply()

    // Each way of choosing keeps its own list, so changing over never turns a blocked app into the only one.
    fun onlyChosen(context: Context) = prefs(context).getBoolean("only_chosen", false)
    fun chosen(context: Context, only: Boolean = onlyChosen(context)): Set<String> =
        prefs(context).getStringSet(if (only) "allowed" else "blocked", null).orEmpty()

    fun showsApp(context: Context, app: String) = appShown(app, onlyChosen(context), chosen(context))
}

/** `chosen` lists the only apps to show, or else the ones to leave out. */
fun appShown(app: String, onlyChosen: Boolean, chosen: Set<String>) = (app in chosen) == onlyChosen
