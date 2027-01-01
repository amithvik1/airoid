package dev.airoid.app

import android.Manifest
import android.app.Activity
import android.app.NotificationManager
import android.app.StatusBarManager
import android.content.ComponentName
import android.graphics.drawable.Icon
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Typeface
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import android.view.Gravity
import android.view.View
import android.widget.Button
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import androidx.drawerlayout.widget.DrawerLayout
import com.google.android.material.appbar.MaterialToolbar
import com.google.android.material.button.MaterialButton
import com.google.android.material.navigation.NavigationView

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
    private lateinit var side: NavigationView
    private lateinit var sideStatus: TextView

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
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
        side = NavigationView(this).apply {
            addHeaderView(sideHeader())
            setNavigationItemSelectedListener { choose(it.itemId); true }
        }
        drawer = DrawerLayout(this).apply {
            addView(screen, DrawerLayout.LayoutParams(DrawerLayout.LayoutParams.MATCH_PARENT, DrawerLayout.LayoutParams.MATCH_PARENT))
            addView(side, DrawerLayout.LayoutParams(DrawerLayout.LayoutParams.WRAP_CONTENT, DrawerLayout.LayoutParams.MATCH_PARENT, Gravity.START))
        }
        setContentView(drawer)
        link = MacLink.get(this)
        if (savedInstanceState == null) share(intent)
    }

    private fun sideHeader() = LinearLayout(this).apply {
        gravity = Gravity.CENTER_VERTICAL
        setPadding(dp(24), dp(24), dp(24), dp(16))
        addView(ImageView(context).apply { setImageResource(R.mipmap.ic_launcher) }, LinearLayout.LayoutParams(dp(40), dp(40)))
        addView(LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16), 0, 0, 0)
            addView(text(16f, R.color.text, bold = true).apply { setText(R.string.app_name) })
            sideStatus = text(13f, R.color.muted)
            addView(sideStatus)
        })
    }

    private fun choose(item: Int) {
        drawer.closeDrawers()
        when (item) {
            R.string.send_file -> pickFiles()
            R.string.send_clipboard -> startActivity(Intent(this, ClipActivity::class.java))
            R.string.search_again -> link.search()
            R.string.notices_on, R.string.notices_off -> startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
            R.string.add_tile -> if (Build.VERSION.SDK_INT >= 33) addTile()
            else -> scan()
        }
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
            connected -> link.macName
            unpaired -> getString(R.string.pair_detail)
            else -> getString(R.string.looking_detail)
        }
        access.visibility = if (!unpaired && (missing().isNotEmpty() || !unrestricted())) View.VISIBLE else View.GONE
        // Everything else is in the side menu; only the first pairing needs a button of its own.
        button.visibility = if (unpaired) View.VISIBLE else View.GONE
        if (unpaired) bar.navigationIcon = null else bar.setNavigationIcon(R.drawable.ic_menu)
        bar.navigationIcon?.setTint(getColor(R.color.teal))
        drawer.setDrawerLockMode(if (unpaired) DrawerLayout.LOCK_MODE_LOCKED_CLOSED else DrawerLayout.LOCK_MODE_UNLOCKED)
        sideStatus.text = if (connected) link.macName else getString(state)
        fillMenu(connected)
    }

    // Each item's id is its own label.
    private fun fillMenu(connected: Boolean) = side.menu.run {
        clear()
        fun item(label: Int, icon: Int) = add(0, label, 0, label).setIcon(icon)
        if (connected) {
            item(R.string.send_file, R.drawable.ic_send_file)
            item(R.string.send_clipboard, R.drawable.ic_clipboard)
        } else item(R.string.search_again, R.drawable.ic_search)
        val listening = getSystemService(NotificationManager::class.java)
            .isNotificationListenerAccessGranted(ComponentName(this@MainActivity, NotificationMirror::class.java))
        item(if (listening) R.string.notices_on else R.string.notices_off, R.drawable.ic_notices)
        if (Build.VERSION.SDK_INT >= 33) item(R.string.add_tile, R.drawable.ic_tile)
        item(if (connected) R.string.pair_other else R.string.scan_new, R.drawable.ic_scan)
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
        if (requestCode != 2) return
        if (missing().isEmpty() && !unrestricted()) allowCalls()
        else if (grantResults.any { it != PackageManager.PERMISSION_GRANTED }) {
            // Android stops asking after two refusals; the settings page still works.
            startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")))
        }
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
