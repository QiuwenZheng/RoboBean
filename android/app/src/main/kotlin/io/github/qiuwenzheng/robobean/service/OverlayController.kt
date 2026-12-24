package io.github.qiuwenzheng.robobean.service

import android.accessibilityservice.AccessibilityService
import android.annotation.SuppressLint
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.text.TextUtils
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.view.WindowInsets
import android.view.WindowManager
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.TextView
import io.github.qiuwenzheng.robobean.R
import io.github.qiuwenzheng.robobean.bridge.AutomationBridge
import kotlin.coroutines.Continuation
import kotlin.coroutines.resume
import kotlinx.coroutines.delay
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeoutOrNull

/**
 * 带停止按钮的悬浮状态条，以及向用户提问的面板。由无障碍服务以无障碍浮层的方式添加，所以不需要"显示在其他应用上层"权限。
 * 显示期间还会保持屏幕常亮：屏幕熄灭后任务既看不到也点不了。只能在主线程调用。
 */
class OverlayController(private val service: AccessibilityService) {
    private companion object {
        const val RED = 0xFFD93025.toInt()
        const val GREEN = 0xFF188038.toInt()
    }

    private val windowManager = service.getSystemService(WindowManager::class.java)
    private var root: View? = null
    private var label: TextView? = null
    private var panel: View? = null
    private var reply: Continuation<String?>? = null

    fun show(text: String) {
        if (root == null) attach()
        label?.text = text
    }

    fun hide() {
        closePanel(null)
        root?.let(windowManager::removeView)
        root = null
        label = null
    }

    /**
     * 截图 [block] 期间临时隐藏：悬浮条会被截进去，挡住下面的内容（实测）。
     * 用透明度而不是 INVISIBLE：实测 INVISIBLE 后等 50 ms，截图里有时还是有悬浮条，推测是它要经过
     * 窗口管理器隐藏整个窗口，耗时不固定；改透明度只要重画一帧。
     */
    suspend fun <T> whileHidden(block: suspend () -> T): T =
        whileChanged({ hidden -> root?.alpha = if (hidden) 0f else 1f }, block)

    /** 注入手势 [block] 期间让触摸穿透悬浮条，以防手势正好落在悬浮条下面。 */
    suspend fun <T> whilePassThrough(block: suspend () -> T): T = whileChanged(::setPassThrough, block)

    private suspend fun <T> whileChanged(change: (Boolean) -> Unit, block: suspend () -> T): T {
        if (root == null) return block()
        change(true)
        delay(50) // 等改动真正显示到屏幕上
        return try {
            block()
        } finally {
            change(false)
        }
    }

    private fun setPassThrough(passThrough: Boolean) {
        val view = root ?: return
        val layout = view.layoutParams as WindowManager.LayoutParams
        val notTouchable = WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE
        layout.flags = if (passThrough) layout.flags or notTouchable else layout.flags and notTouchable.inv()
        windowManager.updateViewLayout(view, layout)
    }

    /** 弹出面板等用户回应，返回值见 Pigeon 接口。 */
    suspend fun prompt(text: String, takeOver: Boolean, timeoutMs: Long): String? {
        closePanel(null)
        return withTimeoutOrNull(timeoutMs) {
            suspendCancellableCoroutine { continuation ->
                reply = continuation
                // 超时后任务会接着做，面板不能留在屏幕上。
                continuation.invokeOnCancellation { removePanel() }
                // 状态条会挡着下面的内容，用户要看、要操作，先收起来。
                root?.visibility = View.GONE
                attachPanel(text, takeOver)
            }
        }
    }

    private fun closePanel(answer: String?) {
        val waiting = reply
        removePanel()
        waiting?.resume(answer)
    }

    private fun removePanel() {
        reply = null
        panel?.let(windowManager::removeView)
        panel = null
        root?.visibility = View.VISIBLE
    }

    /**
     * 放在屏幕偏上的位置，标题和底部的按钮都露在外面；挡到东西时可以上下拖。
     * 面板外面的触摸照常交给下面的应用，用户可以先去处理。
     */
    @SuppressLint("ClickableViewAccessibility")
    private fun attachPanel(text: String, takeOver: Boolean) {
        val metrics = service.resources.displayMetrics
        val layout = WindowManager.LayoutParams(
            (metrics.widthPixels * 0.92).toInt(),
            WRAP_CONTENT,
            WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                WindowManager.LayoutParams.FLAG_WATCH_OUTSIDE_TOUCH or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
            y = (metrics.heightPixels * 0.16).toInt()
        }
        val container = LinearLayout(service).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(18), dp(16), dp(18), dp(12))
            background = rounded(20, 0xF2202124.toInt())
            elevation = dp(8).toFloat()
        }
        fun setFocusable(focusable: Boolean) {
            val flag = WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE
            layout.flags = if (focusable) layout.flags and flag.inv() else layout.flags or flag
            windowManager.updateViewLayout(container, layout)
        }
        var lastY = 0f
        container.setOnTouchListener { _, event ->
            when (event.action) {
                MotionEvent.ACTION_DOWN -> lastY = event.rawY
                MotionEvent.ACTION_MOVE -> {
                    layout.y += (event.rawY - lastY).toInt()
                    lastY = event.rawY
                    windowManager.updateViewLayout(container, layout)
                }
                // 点到下面的应用里，把输入焦点还给它，否则用户在那边打不了字。
                MotionEvent.ACTION_OUTSIDE -> setFocusable(false)
            }
            true
        }

        container.addView(TextView(service).apply {
            this.text = text
            setTextColor(Color.WHITE)
            textSize = 15f
            maxLines = 12
            ellipsize = TextUtils.TruncateAt.END
        })
        val input = EditText(service)
        input.setHint(R.string.prompt_answer_hint)
        input.setTextColor(Color.WHITE)
        input.setHintTextColor(0x99FFFFFF.toInt())
        input.textSize = 14f
        // 平时不占输入焦点，点了输入框才要，并弹出键盘。
        input.setOnTouchListener { view, event ->
            if (event.action == MotionEvent.ACTION_UP) {
                setFocusable(true)
                view.requestFocus()
                view.post { service.getSystemService(InputMethodManager::class.java).showSoftInput(view, 0) }
            }
            false
        }
        if (!takeOver) container.addView(input, LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT))
        val buttons = LinearLayout(service).apply { gravity = Gravity.END }
        fun addButton(label: Int, color: Int, onClick: () -> Unit) = buttons.addView(
            button(label, color).apply { setOnClickListener { onClick() } },
            LinearLayout.LayoutParams(WRAP_CONTENT, WRAP_CONTENT).apply { marginStart = dp(10) },
        )
        addButton(R.string.stop, RED) { AutomationBridge.requestStop() }
        addButton(if (takeOver) R.string.prompt_handled else R.string.prompt_continue, GREEN) {
            closePanel(input.text.toString().trim())
        }
        container.addView(buttons, LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT).apply { topMargin = dp(12) })
        windowManager.addView(container, layout)
        panel = container
    }

    private fun dp(value: Int) = (value * service.resources.displayMetrics.density).toInt()

    private fun rounded(radius: Int, color: Int) = GradientDrawable().apply {
        cornerRadius = dp(radius).toFloat()
        setColor(color)
    }

    private fun button(label: Int, color: Int) = TextView(service).apply {
        setText(label)
        setTextColor(Color.WHITE)
        textSize = 13f
        typeface = Typeface.DEFAULT_BOLD
        setPadding(dp(14), dp(6), dp(14), dp(6))
        background = rounded(14, color)
    }

    private fun attach() {
        val text = TextView(service).apply {
            setTextColor(Color.WHITE)
            textSize = 13f
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            // 宽度固定：窗口大小随文字变化会触发 TYPE_WINDOWS_CHANGED，推迟界面稳定的判断（设计文档 16.9）。
            setWidth((service.resources.displayMetrics.widthPixels * 0.6).toInt())
        }
        val stop = button(R.string.stop, RED).apply { setOnClickListener { AutomationBridge.requestStop() } }
        val container = LinearLayout(service).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(14), dp(6), dp(6), dp(6))
            background = rounded(18, 0xCC202124.toInt())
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
    }
}
