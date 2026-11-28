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
 * 带停止按钮的悬浮状态条。由无障碍服务以无障碍浮层的方式添加，所以不需要"显示在其他应用上层"权限。
 * 显示期间还会保持屏幕常亮：屏幕熄灭后任务既看不到也点不了。只能在主线程调用。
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

    /**
     * 截图期间临时隐藏：悬浮条会被截进去，挡住下面的内容（实测）。
     * 用透明度而不是 INVISIBLE：实测 INVISIBLE 后等 50 ms，截图里有时还是有悬浮条，推测是它要经过
     * 窗口管理器隐藏整个窗口，耗时不固定；改透明度只要重画一帧。
     */
    fun setHidden(hidden: Boolean) {
        root?.alpha = if (hidden) 0f else 1f
    }

    /** 注入的手势执行期间让触摸穿透悬浮条，以防手势正好落在悬浮条下面。 */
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
