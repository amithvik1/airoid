package dev.airoid.app

import android.app.Activity
import android.content.Intent
import android.content.pm.ResolveInfo
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.BaseAdapter
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ListView
import android.widget.TextView
import com.google.android.material.appbar.MaterialToolbar
import com.google.android.material.button.MaterialButton
import com.google.android.material.button.MaterialButtonToggleGroup
import com.google.android.material.materialswitch.MaterialSwitch
import kotlin.concurrent.thread

/** Which apps' notifications the Mac gets: all but the ones switched off, or only the ones switched on. */
class NotificationAppsActivity : Activity() {
    private class App(val id: String, val name: String, val info: ResolveInfo)

    private var apps = listOf<App>()
    private val list = object : BaseAdapter() {
        override fun getCount() = apps.size
        override fun getItem(position: Int) = apps[position]
        override fun getItemId(position: Int) = position.toLong()
        override fun getView(position: Int, convert: View?, parent: ViewGroup) = row(apps[position])
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val only = Share.onlyChosen(this)
        val ways = MaterialButtonToggleGroup(this).apply {
            isSingleSelection = true
            isSelectionRequired = true
            val except = way(R.string.apps_all_except)
            val chosen = way(R.string.apps_only)
            addView(except, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
            addView(chosen, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
            check(if (only) chosen.id else except.id)
            addOnButtonCheckedListener { _, id, checked ->
                if (!checked) return@addOnButtonCheckedListener
                Share.set(context, "only_chosen", id == chosen.id)
                list.notifyDataSetChanged()
            }
        }
        setContentView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            addView(MaterialToolbar(context).apply {
                setTitle(R.string.choose_apps)
                setNavigationIcon(com.google.android.material.R.drawable.abc_ic_ab_back_material)
                navigationIcon?.setTint(getColor(R.color.teal))
                setNavigationOnClickListener { finish() }
            })
            addView(ways, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
                .apply { setMargins(dp(16), 0, dp(16), dp(8)) })
            addView(ListView(context).apply {
                adapter = list
                divider = null
                isVerticalScrollBarEnabled = false
            })
        })
        thread {
            val found = packageManager.queryIntentActivities(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER), 0)
                .filter { it.activityInfo.packageName != packageName }
                .distinctBy { it.activityInfo.packageName }
                .map { App(it.activityInfo.packageName, it.loadLabel(packageManager).toString(), it) }
                .sortedBy { it.name.lowercase() }
            runOnUiThread {
                apps = found
                list.notifyDataSetChanged()
            }
        }
    }

    private fun MaterialButtonToggleGroup.way(label: Int) =
        MaterialButton(context, null, com.google.android.material.R.attr.materialButtonOutlinedStyle).apply {
            id = View.generateViewId()
            setText(label)
        }

    // shortcut: builds a new row each time; recycle them if a long app list ever stutters.
    private fun row(app: App) = LinearLayout(this).apply {
        gravity = Gravity.CENTER_VERTICAL
        setPadding(dp(20), dp(10), dp(20), dp(10))
        val toggle = MaterialSwitch(context).apply {
            isChecked = Share.showsApp(context, app.id)
            isClickable = false
            isFocusable = false
        }
        addView(ImageView(context).apply { setImageDrawable(app.info.loadIcon(packageManager)) }, LinearLayout.LayoutParams(dp(36), dp(36)))
        addView(TextView(context).apply {
            text = app.name
            textSize = 16f
            setTextColor(getColor(R.color.text))
            setPadding(dp(16), 0, dp(12), 0)
        }, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        addView(toggle)
        setOnClickListener {
            val only = Share.onlyChosen(context)
            val show = !toggle.isChecked
            val chosen = Share.chosen(context, only).toMutableSet()
            if (show == only) chosen.add(app.id) else chosen.remove(app.id)
            Share.prefs(context).edit().putStringSet(if (only) "allowed" else "blocked", chosen).apply()
            toggle.isChecked = show
        }
    }

    private fun dp(value: Int) = (value * resources.displayMetrics.density).toInt()
}
