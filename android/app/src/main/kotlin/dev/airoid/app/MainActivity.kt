package dev.airoid.app

import android.Manifest
import android.app.Activity
import android.app.NotificationManager
import android.app.StatusBarManager
import android.content.ComponentName
import android.graphics.drawable.Icon
import android.content.Intent
import android.content.res.ColorStateList
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.content.pm.PackageManager
import android.graphics.Typeface
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.PowerManager
import android.provider.Settings
import android.view.Gravity
import android.view.View
import android.widget.Button
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import androidx.drawerlayout.widget.DrawerLayout
import com.google.android.material.appbar.MaterialToolbar
import com.google.android.material.button.MaterialButton
import com.google.android.material.materialswitch.MaterialSwitch
import org.json.JSONObject

/** The phone screens of docs/design/ui.html. */
class MainActivity : Activity() {
    private lateinit var link: MacLink
    private lateinit var wave: WaveView
    private lateinit var title: TextView
    private lateinit var detail: TextView
    private lateinit var button: Button
    private lateinit var access: Button
    private lateinit var bar: MaterialToolbar
    private lateinit var drawer: DrawerLayout
    private lateinit var side: LinearLayout

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        accent = Look.accent(this)
        bar = MaterialToolbar(this).apply {
            setTitle(R.string.app_name)
            setNavigationContentDescription(R.string.menu)
            setNavigationOnClickListener { drawer.openDrawer(Gravity.START) }
        }
        wave = WaveView(this)
        title = text(20f, R.color.text, bold = true)
        detail = text(14f, R.color.muted)
        val center = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            addView(wave, LinearLayout.LayoutParams(dp(45), dp(44)))
            addView(title.apply { gravity = Gravity.CENTER; setPadding(0, dp(16), 0, dp(8)) })
            addView(detail.apply { gravity = Gravity.CENTER })
        }
        access = MaterialButton(this, null, com.google.android.material.R.attr.materialButtonOutlinedStyle).apply {
            setText(R.string.allow_calls)
            setOnClickListener { allowCalls() }
        }
        button = MaterialButton(this).apply {
            setText(R.string.scan)
            setOnClickListener { scan() }
        }
        val body = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(24), 0, dp(24), dp(24))
            addView(center, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))
            addView(access, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(56)))
            addView(button, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(56)))
        }
        val screen = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            addView(bar)
            addView(body, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))
        }
        side = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(12), dp(20), dp(12), dp(20))
        }
        val sheet = ScrollView(this).apply {
            background = GradientDrawable().apply {
                setColor(getColor(R.color.surface))
                cornerRadii = floatArrayOf(0f, 0f, dp(28).toFloat(), dp(28).toFloat(), dp(28).toFloat(), dp(28).toFloat(), 0f, 0f)
            }
            clipToOutline = true
            isVerticalScrollBarEnabled = false
            addView(side)
        }
        drawer = DrawerLayout(this).apply {
            addView(screen, DrawerLayout.LayoutParams(DrawerLayout.LayoutParams.MATCH_PARENT, DrawerLayout.LayoutParams.MATCH_PARENT))
            addView(sheet, DrawerLayout.LayoutParams(dp(320), DrawerLayout.LayoutParams.MATCH_PARENT, Gravity.START))
        }
        setContentView(drawer)
        link = MacLink.get(this)
        if (savedInstanceState == null) share(intent)
    }

    @Deprecated("Fine while targetSdk is below 36")
    override fun onBackPressed() {
        if (drawer.isDrawerOpen(Gravity.START)) drawer.closeDrawers() else @Suppress("DEPRECATION") super.onBackPressed()
    }

    /** Files handed over by another app's share menu. */
    @Suppress("DEPRECATION") // the typed replacements need API 33
    private fun share(intent: Intent) {
        val uris = when (intent.action) {
            Intent.ACTION_SEND -> listOfNotNull(intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM))
            Intent.ACTION_SEND_MULTIPLE -> intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM).orEmpty()
            else -> return
        }
        if (uris.isEmpty() || !link.paired) return Toast.makeText(this, R.string.file_no_mac, Toast.LENGTH_LONG).show()
        CallService.start(this)
        Files.send(this, uris)
    }

    private fun pickFiles() = startActivityForResult(
        Intent(Intent.ACTION_OPEN_DOCUMENT).setType("*/*").addCategory(Intent.CATEGORY_OPENABLE)
            .putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true), 3)

    private fun show(state: Int) {
        val connected = state == R.string.connected
        val unpaired = state == R.string.pair_title
        wave.on = connected
        title.setText(state)
        detail.text = when {
            connected -> listOfNotNull(link.macName, macBattery()).joinToString("\n")
            unpaired -> getString(R.string.pair_detail)
            else -> getString(R.string.looking_detail)
        }
        access.visibility = if (!unpaired && (missing().isNotEmpty() || !unrestricted())) View.VISIBLE else View.GONE
        // Everything else is in the side menu; only the first pairing needs a button of its own.
        button.visibility = if (unpaired) View.VISIBLE else View.GONE
        if (unpaired) bar.navigationIcon = null else bar.setNavigationIcon(R.drawable.ic_menu)
        bar.navigationIcon?.setTint(getColor(R.color.accent))
        drawer.setDrawerLockMode(if (unpaired) DrawerLayout.LOCK_MODE_LOCKED_CLOSED else DrawerLayout.LOCK_MODE_UNLOCKED)
        fillMenu(state, connected)
    }

    private fun macBattery() = link.macPower?.let { (level, plugged) ->
        getString(if (plugged) R.string.mac_battery_plugged else R.string.mac_battery, level)
    }

    private class Entry(val icon: Int, val title: Int, val detail: Int, val on: Boolean? = null, val action: () -> Unit)

    private fun fillMenu(state: Int, connected: Boolean) = side.run {
        removeAllViews()
        // Who it is linked to, on its own tinted card.
        addView(LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(20), dp(20), dp(20), dp(20))
            background = card(R.color.tonal, dp(28), dp(28))
            addView(WaveView(context).also { it.on = connected }, LinearLayout.LayoutParams(dp(45), dp(44)))
            addView(text(22f, R.color.text, bold = true).apply {
                text = if (connected) link.macName else getString(R.string.app_name)
                setPadding(0, dp(12), 0, dp(2))
            })
            addView(text(14f, R.color.accent).apply { setText(state) })
            if (connected) macBattery()?.let { battery -> addView(text(14f, R.color.muted).apply { text = battery }) }
        })
        if (connected) group(R.string.group_send,
            Entry(R.drawable.ic_send_file, R.string.send_file, R.string.send_file_detail) { pickFiles() },
            Entry(R.drawable.ic_clipboard, R.string.send_clipboard, R.string.send_clipboard_detail) {
                startActivity(Intent(this@MainActivity, ClipActivity::class.java))
            },
            Entry(R.drawable.ic_send_file, R.string.send_folder, R.string.send_folder_detail) {
                startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE), 8)
            },
            Entry(R.drawable.ic_screen, R.string.share_screen, R.string.share_screen_detail) {
                startActivity(Intent(this@MainActivity, ScreenShareActivity::class.java))
            })
        val listening = getSystemService(NotificationManager::class.java)
            .isNotificationListenerAccessGranted(ComponentName(this@MainActivity, NotificationMirror::class.java))
        val notices = listening && Share.on(context, Share.NOTICES)
        group(R.string.group_share, *listOfNotNull(
            toggle(R.drawable.ic_calls, R.string.calls, R.string.calls_detail, Share.on(context, Share.CALLS), Share.CALLS) {
                if (missing().isNotEmpty()) allowCalls()
            },
            toggle(R.drawable.ic_contacts, R.string.contacts, R.string.contacts_detail,
                Share.on(context, Share.CONTACTS) && granted(Manifest.permission.READ_CONTACTS), Share.CONTACTS, "contacts") {
                if (!granted(Manifest.permission.READ_CONTACTS)) requestPermissions(arrayOf(Manifest.permission.READ_CONTACTS), 5)
            },
            toggle(R.drawable.ic_messages, R.string.texts, R.string.texts_detail,
                Share.on(context, Share.TEXTS) && granted(Manifest.permission.READ_SMS), Share.TEXTS, "sms") {
                if (!granted(Manifest.permission.READ_SMS)) requestPermissions(arrayOf(Manifest.permission.READ_SMS), 4)
            },
            if (Share.on(context, Share.TEXTS) && granted(Manifest.permission.READ_SMS))
                toggle(R.drawable.ic_send_file, R.string.replies, R.string.replies_detail,
                    Share.on(context, Share.REPLIES) && granted(Manifest.permission.SEND_SMS), Share.REPLIES, "sms") {
                    if (!granted(Manifest.permission.SEND_SMS)) requestPermissions(arrayOf(Manifest.permission.SEND_SMS), 6)
                } else null,
            toggle(R.drawable.ic_notices, R.string.notices, if (notices) R.string.notices_on else R.string.notices_off, notices, Share.NOTICES) {
                if (!listening) startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
            },
            toggle(R.drawable.ic_tile, R.string.apps, R.string.apps_detail, Share.on(context, Share.APPS), Share.APPS, "apps") {},
            if (notices) Entry(R.drawable.ic_tile, R.string.choose_apps, R.string.choose_apps_detail) {
                startActivity(Intent(this@MainActivity, NotificationAppsActivity::class.java))
            } else null,
        ).toTypedArray())
        val photos = Share.on(context, Share.PHOTOS) && granted(Browse.photoPermission)
        val storage = Share.on(context, Share.STORAGE) && Environment.isExternalStorageManager()
        val policy = getSystemService(NotificationManager::class.java).isNotificationPolicyAccessGranted
        group(R.string.group_addons,
            toggle(R.drawable.ic_notices, R.string.media, R.string.media_detail, Share.on(context, Share.MEDIA), Share.MEDIA) {},
            toggle(R.drawable.ic_tile, R.string.control, R.string.control_detail, Share.on(context, Share.CONTROL) && policy, Share.CONTROL) {
                if (!policy) startActivity(Intent(Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS))
            },
            toggle(R.drawable.ic_screen, R.string.photos, R.string.photos_detail, photos, Share.PHOTOS) {
                if (!granted(Browse.photoPermission)) requestPermissions(arrayOf(Browse.photoPermission), 7)
            },
            toggle(R.drawable.ic_send_file, R.string.storage, R.string.storage_detail, storage, Share.STORAGE) {
                if (!Environment.isExternalStorageManager()) startActivity(
                    Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION, Uri.parse("package:$packageName")))
            })
        group(R.string.group_setup, *listOfNotNull(
            Entry(R.drawable.ic_theme, R.string.theme, R.string.theme_detail) {
                startActivity(Intent(this@MainActivity, ThemeActivity::class.java))
            },
            if (connected) null else Entry(R.drawable.ic_search, R.string.search_again, R.string.looking_detail) { link.search() },
            if (Build.VERSION.SDK_INT >= 33) Entry(R.drawable.ic_tile, R.string.add_tile, R.string.add_tile_detail) { addTile() } else null,
            Entry(R.drawable.ic_scan, if (connected) R.string.pair_other else R.string.scan_new, R.string.pair_detail_short) { scan() },
        ).toTypedArray())
    }

    private fun granted(permission: String) = checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    /** A row with a switch. `push` is what to send the Mac again so that it follows. */
    private fun toggle(icon: Int, title: Int, detail: Int, on: Boolean, what: String, push: String? = null, allow: () -> Unit) =
        Entry(icon, title, detail, on) {
            Share.set(this, what, !on)
            if (!on) allow()
            push?.let { link.onCommand(JSONObject().put("type", it)) }
            show(link.state)
        }

    /** A titled stack of rows: round at the ends of the stack, nearly square where they meet. */
    private fun LinearLayout.group(title: Int, vararg entries: Entry) {
        addView(text(13f, R.color.muted, bold = true).apply { setText(title); setPadding(dp(16), dp(24), 0, dp(10)) })
        entries.forEachIndexed { i, entry ->
            val row = LinearLayout(context).apply {
                gravity = Gravity.CENTER_VERTICAL
                setPadding(dp(16), dp(14), dp(16), dp(14))
                background = RippleDrawable(ColorStateList.valueOf(getColor(R.color.line)),
                    card(R.color.raised, if (i == 0) dp(24) else dp(6), if (i == entries.lastIndex) dp(24) else dp(6)), null)
                isFocusable = true
                // A switch stays where it can be seen to change.
                setOnClickListener { if (entry.on == null) drawer.closeDrawers(); entry.action() }
                addView(ImageView(context).apply {
                    setImageResource(entry.icon)
                    setPadding(dp(9), dp(9), dp(9), dp(9))
                    background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(getColor(R.color.tonal)) }
                }, LinearLayout.LayoutParams(dp(40), dp(40)))
                addView(LinearLayout(context).apply {
                    orientation = LinearLayout.VERTICAL
                    setPadding(dp(14), 0, 0, 0)
                    addView(text(16f, R.color.text).apply { setText(entry.title) })
                    addView(text(13f, R.color.muted).apply { setText(entry.detail) })
                }, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
                entry.on?.let { on ->
                    addView(MaterialSwitch(context).apply {
                        isChecked = on
                        isClickable = false
                        isFocusable = false
                        contentDescription = getString(entry.title)
                    })
                }
            }
            addView(row, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
                .apply { topMargin = if (i == 0) 0 else dp(2) })
        }
    }

    private fun card(color: Int, top: Int, bottom: Int) = GradientDrawable().apply {
        setColor(getColor(color))
        val t = top.toFloat()
        val b = bottom.toFloat()
        cornerRadii = floatArrayOf(t, t, t, t, b, b, b, b)
    }

    @androidx.annotation.RequiresApi(33)
    private fun addTile() = getSystemService(StatusBarManager::class.java).requestAddTileService(
        ComponentName(this, ClipTile::class.java), getString(R.string.send_clipboard),
        Icon.createWithResource(this, R.drawable.ic_launcher_foreground), mainExecutor) {}

    private fun text(size: Float, color: Int, bold: Boolean = false) = TextView(this).apply {
        textSize = size
        setTextColor(getColor(color))
        if (bold) typeface = Typeface.DEFAULT_BOLD
    }

    private fun dp(value: Int) = (value * resources.displayMetrics.density).toInt()

    private fun scan() = startActivityForResult(Intent(this, ScanActivity::class.java), 1)

    private fun missing() = buildList {
        add(Manifest.permission.READ_PHONE_STATE)
        add(Manifest.permission.READ_CALL_LOG) // for the caller's number
        add(Manifest.permission.ANSWER_PHONE_CALLS)
        add(Manifest.permission.CALL_PHONE) // to dial from the Mac
        add(Manifest.permission.READ_CONTACTS)
        if (Build.VERSION.SDK_INT >= 33) add(Manifest.permission.POST_NOTIFICATIONS)
    }.filter { checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }

    // Without this Android may not let a call wake the app.
    private fun unrestricted() = getSystemService(PowerManager::class.java).isIgnoringBatteryOptimizations(packageName)

    private fun allowCalls() {
        val needed = missing()
        if (needed.isNotEmpty()) requestPermissions(needed.toTypedArray(), 2)
        else startActivity(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:$packageName")))
    }

    // Asks for one thing after the other; a refusal stops there and the row stays.
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        if (requestCode == 7) { // photos
            if (grantResults.any { it != PackageManager.PERMISSION_GRANTED }) openAppSettings()
            return
        }
        if (requestCode in 4..6) {
            // Refused, or blocked for a sideloaded app: only the settings page can allow it then.
            if (grantResults.any { it != PackageManager.PERMISSION_GRANTED }) openAppSettings()
            else link.onCommand(JSONObject().put("type", if (requestCode == 5) "contacts" else "sms"))
            return
        }
        if (requestCode != 2) return
        if (missing().isEmpty() && !unrestricted()) allowCalls()
        else if (grantResults.any { it != PackageManager.PERMISSION_GRANTED }) {
            // Android stops asking after two refusals; the settings page still works.
            openAppSettings()
        }
    }

    private fun openAppSettings() =
        startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")))

    private var accent = 0

    override fun onRestart() {
        super.onRestart()
        if (Look.accent(this) != accent) recreate() // changed on the Theme screen
    }

    override fun onStart() {
        super.onStart()
        link.onState = ::show
        link.hold(this)
        if (link.paired) CallService.start(this)
        show(link.state)
    }

    override fun onResume() {
        super.onResume()
        show(link.state) // back from a permission or settings screen
    }

    override fun onStop() {
        link.onState = {}
        link.release(this)
        super.onStop()
    }

    @Deprecated("Fine for a plain Activity")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == 8) {
            data?.data?.let { sendFolder(this, it) }
            return
        }
        if (requestCode == 3) {
            val clip = data?.clipData
            val uris = if (clip != null) (0 until clip.itemCount).map { clip.getItemAt(it).uri } else listOfNotNull(data?.data)
            return Files.send(this, uris)
        }
        val text = data?.getStringExtra("text") ?: return
        val code = PairingCode.parse(text)
        if (code != null) {
            link.pair(code)
            CallService.start(this)
        } else Toast.makeText(this, R.string.bad_code, Toast.LENGTH_LONG).show()
    }
}
