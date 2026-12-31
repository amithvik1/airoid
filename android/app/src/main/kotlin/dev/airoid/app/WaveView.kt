package dev.airoid.app

import android.animation.ValueAnimator
import android.content.Context
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Shader
import android.view.View
import android.view.animation.OvershootInterpolator

/** The waveform of the design: flat while there is no Mac, raised while connected. */
class WaveView(context: Context) : View(context) {
    private val dp = resources.displayMetrics.density
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)

    private var raised = 0f // 0 flat, 1 full height
    private val rise = ValueAnimator().apply {
        duration = 500
        interpolator = OvershootInterpolator()
        addUpdateListener { raised = it.animatedValue as Float; invalidate() }
    }

    var on = false
        set(value) {
            if (field != value) {
                rise.setFloatValues(raised, if (value) 1f else 0f)
                rise.start()
            }
            field = value
            paint.shader = if (value) LinearGradient(0f, 0f, 45 * dp, 44 * dp,
                context.getColor(R.color.teal), context.getColor(R.color.blue), Shader.TileMode.CLAMP) else null
            paint.color = context.getColor(R.color.line)
            invalidate()
        }

    override fun onMeasure(widthSpec: Int, heightSpec: Int) = setMeasuredDimension((45 * dp).toInt(), (44 * dp).toInt())

    override fun onDraw(canvas: Canvas) {
        listOf(14, 28, 44, 28, 14).forEachIndexed { i, tall ->
            val height = (5 + (tall - 5) * raised) * dp
            val x = i * 10 * dp
            val y = (44 * dp - height) / 2
            canvas.drawRoundRect(x, y, x + 5 * dp, y + height, 3 * dp, 3 * dp, paint)
        }
    }
}
