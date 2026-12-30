package dev.airoid.app

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Shader
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.widget.Button
import android.widget.FrameLayout
import android.widget.TextView
import com.google.zxing.BarcodeFormat
import com.journeyapps.barcodescanner.BarcodeView
import com.journeyapps.barcodescanner.DefaultDecoderFactory

/** Full-screen camera with a rounded window to hold the Mac's code in. Returns its text. */
class ScanActivity : Activity() {
    private lateinit var camera: BarcodeView

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val dp = resources.displayMetrics.density
        camera = BarcodeView(this).apply { decoderFactory = DefaultDecoderFactory(listOf(BarcodeFormat.QR_CODE)) }
        val hint = TextView(this).apply {
            setText(R.string.scan_hint)
            textSize = 16f
            gravity = Gravity.CENTER
            setTextColor(getColor(R.color.text))
        }
        val cancel = Button(this).apply {
            setText(R.string.cancel)
            isAllCaps = false
            textSize = 15f
            setTextColor(getColor(R.color.text))
            background = null
            setOnClickListener { finish() }
        }
        val wrap = FrameLayout.LayoutParams.WRAP_CONTENT
        val match = FrameLayout.LayoutParams.MATCH_PARENT
        setContentView(FrameLayout(this).apply {
            setBackgroundColor(Color.BLACK)
            fitsSystemWindows = true
            addView(camera, match, match)
            addView(Window(context), match, match)
            addView(hint, FrameLayout.LayoutParams(match, wrap, Gravity.TOP).apply { setMargins((32 * dp).toInt(), (96 * dp).toInt(), (32 * dp).toInt(), 0) })
            addView(cancel, FrameLayout.LayoutParams(match, (52 * dp).toInt(), Gravity.BOTTOM).apply { bottomMargin = (32 * dp).toInt() })
        })
        camera.decodeSingle { result ->
            setResult(RESULT_OK, Intent().putExtra("text", result.text))
            finish()
        }
        if (checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED)
            requestPermissions(arrayOf(Manifest.permission.CAMERA), 1)
    }

    override fun onResume() {
        super.onResume()
        if (checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) camera.resume()
    }

    override fun onPause() {
        camera.pause()
        super.onPause()
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, results: IntArray) {
        // Granted resumes by itself once the dialog closes; without the camera there is nothing to show.
        if (results.firstOrNull() != PackageManager.PERMISSION_GRANTED) finish()
    }

    /** Dims everything but a rounded square, and marks its corners in the signal gradient. */
    private class Window(context: Context) : View(context) {
        private val dp = resources.displayMetrics.density
        private val paint = Paint(Paint.ANTI_ALIAS_FLAG)

        override fun onDraw(canvas: Canvas) {
            val side = width * 0.7f
            val box = RectF((width - side) / 2, (height - side) / 2, (width + side) / 2, (height + side) / 2)
            val radius = 24 * dp
            val outside = Path().apply {
                addRect(0f, 0f, width.toFloat(), height.toFloat(), Path.Direction.CW)
                addRoundRect(box, radius, radius, Path.Direction.CCW)
            }
            paint.style = Paint.Style.FILL
            paint.shader = null
            paint.color = 0xC0000000.toInt()
            canvas.drawPath(outside, paint)

            paint.style = Paint.Style.STROKE
            paint.strokeWidth = 4 * dp
            paint.strokeCap = Paint.Cap.ROUND
            paint.color = Color.WHITE
            paint.shader = LinearGradient(box.left, box.top, box.right, box.bottom,
                context.getColor(R.color.teal), context.getColor(R.color.blue), Shader.TileMode.CLAMP)
            val arm = 36 * dp
            // One rounded corner, turned four times.
            for ((x, y, turn) in listOf(Triple(box.left, box.top, 0f), Triple(box.right, box.top, 90f),
                    Triple(box.right, box.bottom, 180f), Triple(box.left, box.bottom, 270f))) {
                val corner = Path().apply {
                    moveTo(0f, arm); lineTo(0f, radius); quadTo(0f, 0f, radius, 0f); lineTo(arm, 0f)
                    transform(android.graphics.Matrix().apply { postRotate(turn); postTranslate(x, y) })
                }
                canvas.drawPath(corner, paint)
            }
        }
    }
}
