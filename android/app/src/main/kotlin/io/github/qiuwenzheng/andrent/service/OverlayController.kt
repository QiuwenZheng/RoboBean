package io.github.qiuwenzheng.andrent.service

import android.accessibilityservice.AccessibilityService
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.text.TextUtils
import android.view.Gravity
import android.view.View
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.view.WindowInsets
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.TextView
import io.github.qiuwenzheng.andrent.R
import io.github.qiuwenzheng.andrent.bridge.AutomationBridge

/**
 * Floating status pill with a stop button. Added by the accessibility service as an
 * accessibility overlay, so it needs no "draw over other apps" permission. While it shows,
 * it also keeps the screen on: a task cannot see or touch a sleeping screen. Main thread only.
 */
class OverlayController(private val service: AccessibilityService) {
    private val windowManager = service.getSystemService(WindowManager::class.java)
    private var root: View? = null
    private var label: TextView? = null
    private var params: WindowManager.LayoutParams? = null

    val isShowing: Boolean get() = root != null

    fun show(text: String) {
        if (root == null) attach()
        label?.text = text
    }

    fun hide() {
        root?.let(windowManager::removeView)
        root = null
        label = null
        params = null
    }

    /** Lets touches fall through while an injected gesture runs, in case it lands under the pill. */
    fun setPassThrough(passThrough: Boolean) {
        val view = root ?: return
        val layout = params ?: return
        val notTouchable = WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE
        layout.flags = if (passThrough) layout.flags or notTouchable else layout.flags and notTouchable.inv()
        windowManager.updateViewLayout(view, layout)
    }

    private fun attach() {
        val density = service.resources.displayMetrics.density
        fun dp(value: Int) = (value * density).toInt()

        val text = TextView(service).apply {
            setTextColor(Color.WHITE)
            textSize = 13f
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            maxWidth = (service.resources.displayMetrics.widthPixels * 0.6).toInt()
        }
        val stop = TextView(service).apply {
            setText(R.string.stop)
            setTextColor(Color.WHITE)
            textSize = 13f
            typeface = Typeface.DEFAULT_BOLD
            setPadding(dp(12), dp(4), dp(12), dp(4))
            background = GradientDrawable().apply {
                cornerRadius = dp(12).toFloat()
                setColor(0xFFD93025.toInt())
            }
            setOnClickListener { AutomationBridge.requestStop() }
        }
        val container = LinearLayout(service).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(14), dp(6), dp(6), dp(6))
            background = GradientDrawable().apply {
                cornerRadius = dp(18).toFloat()
                setColor(0xCC202124.toInt())
            }
            addView(text)
            addView(stop, LinearLayout.LayoutParams(WRAP_CONTENT, WRAP_CONTENT).apply { marginStart = dp(10) })
        }

        val statusBar = windowManager.currentWindowMetrics.windowInsets
            .getInsets(WindowInsets.Type.statusBars()).top
        val layout = WindowManager.LayoutParams(
            WRAP_CONTENT,
            WRAP_CONTENT,
            WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
            y = statusBar + dp(8)
        }

        windowManager.addView(container, layout)
        root = container
        label = text
        params = layout
    }
}
