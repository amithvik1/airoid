package dev.airoid.app

import android.content.Context
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Shader
import android.view.View

/** The waveform of the design: flat while there is no Mac, raised while connected. */
class WaveView(context: Context) : View(context) {
    private val dp = resources.displayMetrics.density
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)

    var on = false
        set(value) {
            field = value
            paint.shader = if (value) LinearGradient(0f, 0f, 45 * dp, 44 * dp,
                context.getColor(R.color.teal), context.getColor(R.color.blue), Shader.TileMode.CLAMP) else null
            paint.color = context.getColor(R.color.line)
            invalidate()
        }

    override fun onMeasure(widthSpec: Int, heightSpec: Int) = setMeasuredDimension((45 * dp).toInt(), (44 * dp).toInt())

    override fun onDraw(canvas: Canvas) {
        listOf(14, 28, 44, 28, 14).forEachIndexed { i, tall ->
            val height = (if (on) tall else 5) * dp
            val x = i * 10 * dp
            val y = (44 * dp - height) / 2
            canvas.drawRoundRect(x, y, x + 5 * dp, y + height, 3 * dp, 3 * dp, paint)
        }
    }
}
