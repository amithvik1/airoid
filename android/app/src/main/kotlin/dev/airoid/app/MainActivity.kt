package dev.airoid.app

import android.Manifest
import android.app.Activity
import android.app.StatusBarManager
import android.content.ComponentName
import android.graphics.drawable.Icon
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import android.view.Gravity
import android.view.View
import android.view.animation.DecelerateInterpolator
import android.widget.Button
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.PopupMenu
import android.widget.TextView
import android.widget.Toast

/** The phone screens of docs/design/ui.html. */
class MainActivity : Activity() {
    private lateinit var link: MacLink
    private lateinit var wave: WaveView
    private lateinit var title: TextView
    private lateinit var detail: TextView
    private lateinit var button: Button
    private lateinit var access: TextView
    private lateinit var menu: TextView
    private lateinit var center: LinearLayout
    private var shown = 0

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val header = LinearLayout(this).apply {
            gravity = Gravity.CENTER_VERTICAL
            addView(ImageView(context).apply { setImageResource(R.mipmap.ic_launcher) }, LinearLayout.LayoutParams(dp(32), dp(32)))
            addView(text(16f, R.color.text, bold = true).apply { setText(R.string.app_name); setPadding(dp(10), 0, 0, 0) },
                LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
            menu = text(24f, R.color.teal, bold = true).apply {
                text = "\u22EE"
                contentDescription = getString(R.string.menu)
                gravity = Gravity.CENTER
                setOnClickListener { showMenu(it) }
            }
            addView(menu, LinearLayout.LayoutParams(dp(48), dp(48)))
        }
        wave = WaveView(this)
        title = text(20f, R.color.text, bold = true)
        detail = text(14f, R.color.muted)
        center = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            addView(wave, LinearLayout.LayoutParams(dp(45), dp(44)))
            addView(title.apply { gravity = Gravity.CENTER; setPadding(0, dp(16), 0, dp(8)) })
            addView(detail.apply { gravity = Gravity.CENTER })
        }
        access = text(14f, R.color.teal, bold = true).apply {
            setText(R.string.allow_calls)
            gravity = Gravity.CENTER
            setPadding(0, dp(16), 0, dp(16))
            setOnClickListener { allowCalls() }
        }
        button = Button(this).apply {
            setText(R.string.scan)
            setTextColor(getColor(R.color.on_signal))
            background = GradientDrawable(GradientDrawable.Orientation.TL_BR, intArrayOf(getColor(R.color.teal), getColor(R.color.blue)))
                .apply { cornerRadius = dp(26).toFloat() }
            isAllCaps = false
            textSize = 15f
            typeface = Typeface.DEFAULT_BOLD
            stateListAnimator = null
            setOnClickListener { scan() }
        }
        setContentView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            fitsSystemWindows = true
            setPadding(dp(24), dp(24), dp(24), dp(24))
            addView(header)
            addView(center, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))
            addView(access)
            addView(button, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(52)))
        })
        link = MacLink.get(this)
        if (savedInstanceState == null) share(intent)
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
        // A new state rises into place. Android's "remove animations" setting switches this off.
        if (shown != 0 && shown != state) {
            center.alpha = 0f
            center.translationY = dp(16).toFloat()
            center.animate().alpha(1f).translationY(0f).setDuration(350).setInterpolator(DecelerateInterpolator())
        }
        shown = state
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
        // Everything else is in the menu; only the first pairing needs a button of its own.
        menu.visibility = if (unpaired) View.GONE else View.VISIBLE
        button.visibility = if (unpaired) View.VISIBLE else View.GONE
    }

    private fun showMenu(anchor: View) = PopupMenu(this, anchor).run {
        val connected = link.state == R.string.connected
        fun item(label: Int, action: () -> Unit) = menu.add(label).setOnMenuItemClickListener { action(); true }
        if (connected) item(R.string.send_file, ::pickFiles) else item(R.string.search_again) { link.search() }
        if (connected) item(R.string.send_clipboard) { startActivity(Intent(this@MainActivity, ClipActivity::class.java)) }
        if (Build.VERSION.SDK_INT >= 33) item(R.string.add_tile, ::addTile)
        item(if (connected) R.string.pair_other else R.string.scan_new, ::scan)
        show()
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
