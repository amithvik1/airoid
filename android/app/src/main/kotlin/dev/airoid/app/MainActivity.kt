package dev.airoid.app

import android.app.Activity
import android.content.Intent
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.widget.Button
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import com.google.zxing.integration.android.IntentIntegrator

/** The phone screens of docs/design/ui.html. */
class MainActivity : Activity() {
    private lateinit var link: MacLink
    private lateinit var wave: WaveView
    private lateinit var title: TextView
    private lateinit var detail: TextView
    private lateinit var button: Button

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val header = LinearLayout(this).apply {
            gravity = Gravity.CENTER_VERTICAL
            addView(ImageView(context).apply { setImageResource(R.mipmap.ic_launcher) }, LinearLayout.LayoutParams(dp(32), dp(32)))
            addView(text(16f, R.color.text, bold = true).apply { setText(R.string.app_name); setPadding(dp(10), 0, 0, 0) })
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
        button = Button(this).apply {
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
            addView(button, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(52)))
        })
        link = MacLink(applicationContext, ::show)
    }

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
        button.setText(if (connected) R.string.pair_other else if (unpaired) R.string.scan else R.string.scan_new)
        button.setTextColor(getColor(if (connected) R.color.muted else if (unpaired) R.color.on_signal else R.color.text))
        button.background = GradientDrawable().apply {
            cornerRadius = dp(26).toFloat()
            when {
                unpaired -> { orientation = GradientDrawable.Orientation.TL_BR; colors = intArrayOf(getColor(R.color.teal), getColor(R.color.blue)) }
                else -> setColor(getColor(if (connected) R.color.surface else R.color.raised))
            }
        }
    }

    private fun text(size: Float, color: Int, bold: Boolean = false) = TextView(this).apply {
        textSize = size
        setTextColor(getColor(color))
        if (bold) typeface = Typeface.DEFAULT_BOLD
    }

    private fun dp(value: Int) = (value * resources.displayMetrics.density).toInt()

    private fun scan() {
        IntentIntegrator(this)
            .setDesiredBarcodeFormats(IntentIntegrator.QR_CODE)
            .setBeepEnabled(false)
            .setOrientationLocked(false)
            .initiateScan()
    }

    override fun onStart() {
        super.onStart()
        link.start()
    }

    override fun onStop() {
        link.stop()
        super.onStop()
    }

    @Deprecated("The scanner library reports through this")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        val text = IntentIntegrator.parseActivityResult(requestCode, resultCode, data)?.contents ?: return
        val code = PairingCode.parse(text)
        if (code != null) link.pair(code) else Toast.makeText(this, R.string.bad_code, Toast.LENGTH_LONG).show()
    }
}
