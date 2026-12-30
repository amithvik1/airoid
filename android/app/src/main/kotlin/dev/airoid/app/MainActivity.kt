package dev.airoid.app

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.view.Gravity
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import com.google.zxing.integration.android.IntentIntegrator

class MainActivity : Activity() {
    private lateinit var link: MacLink

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val status = TextView(this).apply { textSize = 20f; gravity = Gravity.CENTER }
        val scan = Button(this).apply {
            setText(R.string.scan)
            setOnClickListener {
                IntentIntegrator(this@MainActivity)
                    .setDesiredBarcodeFormats(IntentIntegrator.QR_CODE)
                    .setBeepEnabled(false)
                    .setOrientationLocked(false)
                    .initiateScan()
            }
        }
        setContentView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(48, 48, 48, 48)
            addView(status)
            addView(scan)
        })
        link = MacLink(applicationContext) { status.setText(it) }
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
