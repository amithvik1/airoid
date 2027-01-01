package dev.airoid.app

import android.app.Activity
import android.app.UiModeManager
import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.widget.GridLayout
import android.widget.LinearLayout
import android.widget.SeekBar
import android.widget.TextView
import com.google.android.material.appbar.MaterialToolbar
import com.google.android.material.button.MaterialButton
import com.google.android.material.button.MaterialButtonToggleGroup
import com.google.android.material.dialog.MaterialAlertDialogBuilder

/** Light or dark, and the accent colour. */
class ThemeActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val modes = listOf(
            R.string.mode_system to UiModeManager.MODE_NIGHT_AUTO,
            R.string.mode_light to UiModeManager.MODE_NIGHT_NO,
            R.string.mode_dark to UiModeManager.MODE_NIGHT_YES,
        )
        val mode = MaterialButtonToggleGroup(this).apply {
            isSingleSelection = true
            isSelectionRequired = true
            val ids = modes.map { (label, value) ->
                val way = MaterialButton(context, null, com.google.android.material.R.attr.materialButtonOutlinedStyle).apply {
                    id = View.generateViewId()
                    setText(label)
                }
                addView(way, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
                way.id to value
            }.toMap()
            check(ids.entries.first { it.value == Look.mode(context) }.key)
            addOnButtonCheckedListener { _, id, checked -> if (checked) Look.setMode(context, ids.getValue(id)) }
        }
        val swatches = GridLayout(this).apply {
            columnCount = 3
            Look.presets.forEach { (name, color) -> addView(swatch(name, color), GridLayout.LayoutParams().apply {
                width = 0
                columnSpec = GridLayout.spec(GridLayout.UNDEFINED, 1f)
            }) }
        }
        val own = MaterialButton(this, null, com.google.android.material.R.attr.materialButtonOutlinedStyle).apply {
            setText(R.string.own_color)
            setOnClickListener { mixOwn() }
        }
        setContentView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            addView(MaterialToolbar(context).apply {
                setTitle(R.string.theme)
                setNavigationIcon(com.google.android.material.R.drawable.abc_ic_ab_back_material)
                navigationIcon?.setTint(getColor(R.color.accent))
                setNavigationOnClickListener { finish() }
            })
            addView(LinearLayout(context).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(dp(20), dp(8), dp(20), dp(20))
                addView(heading(R.string.appearance))
                addView(mode)
                addView(heading(R.string.accent))
                addView(swatches)
                addView(own, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(56)).apply { topMargin = dp(16) })
            })
        })
    }

    private fun pick(color: Int) {
        Look.setAccent(this, color)
        recreate()
    }

    private fun swatch(name: Int, color: Int) = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        gravity = Gravity.CENTER_HORIZONTAL
        setPadding(0, dp(12), 0, dp(4))
        isFocusable = true
        isSelected = Look.accent(context) == color
        contentDescription = getString(name)
        addView(View(context).apply { background = dot(color, isChosen = Look.accent(context) == color) },
            LinearLayout.LayoutParams(dp(56), dp(56)))
        addView(TextView(context).apply {
            setText(name)
            textSize = 13f
            setTextColor(getColor(R.color.muted))
            gravity = Gravity.CENTER
            setPadding(0, dp(6), 0, 0)
        })
        setOnClickListener { pick(color) }
    }

    private fun dot(color: Int, isChosen: Boolean) = GradientDrawable().apply {
        shape = GradientDrawable.OVAL
        setColor(color or 0xFF000000.toInt())
        if (isChosen) setStroke(dp(3), getColor(R.color.text))
    }

    /** Hue, strength and brightness. Look.apply keeps whatever comes out readable. */
    private fun mixOwn() {
        val hsv = FloatArray(3).also { Color.colorToHSV(Look.accent(this) or 0xFF000000.toInt(), it) }
        val preview = View(this)
        fun show() { preview.background = dot(Color.HSVToColor(hsv), false) }
        val body = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(24), dp(12), dp(24), 0)
            addView(preview, LinearLayout.LayoutParams(dp(72), dp(72)))
            listOf(R.string.hue to 360f, R.string.strength to 1f, R.string.brightness to 1f).forEachIndexed { i, (label, top) ->
                addView(heading(label), LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
                addView(SeekBar(context).apply {
                    max = 360
                    progress = (hsv[i] / top * 360).toInt()
                    contentDescription = getString(label)
                    progressTintList = ColorStateList.valueOf(getColor(R.color.accent))
                    thumbTintList = progressTintList
                    setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                        override fun onProgressChanged(bar: SeekBar, value: Int, byUser: Boolean) {
                            hsv[i] = value / 360f * top
                            show()
                        }
                        override fun onStartTrackingTouch(bar: SeekBar) {}
                        override fun onStopTrackingTouch(bar: SeekBar) {}
                    })
                }, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(40)))
            }
        }
        show()
        MaterialAlertDialogBuilder(this).setTitle(R.string.own_color).setView(body)
            .setNegativeButton(R.string.cancel, null)
            .setPositiveButton(R.string.use_color) { _, _ -> pick(Color.HSVToColor(hsv)) }
            .show()
    }

    private fun heading(label: Int) = TextView(this).apply {
        setText(label)
        textSize = 13f
        setTextColor(getColor(R.color.muted))
        setPadding(0, dp(16), 0, dp(8))
    }

    private fun dp(value: Int) = (value * resources.displayMetrics.density).toInt()
}
