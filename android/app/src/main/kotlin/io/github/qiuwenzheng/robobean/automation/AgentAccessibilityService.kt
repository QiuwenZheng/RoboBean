package io.github.qiuwenzheng.robobean.automation

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.content.Intent
import android.os.SystemClock
import android.view.accessibility.AccessibilityEvent
import io.github.qiuwenzheng.robobean.bridge.AutomationBridge
import io.github.qiuwenzheng.robobean.service.OverlayController
import io.github.qiuwenzheng.robobean.system.AccessibilityRestorer
import kotlin.coroutines.resume
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext

class AgentAccessibilityService : AccessibilityService() {
    companion object {
        @Volatile
        var instance: AgentAccessibilityService? = null
            private set

        private const val SYSTEM_UI = "com.android.systemui"
        private const val SCREEN_CHANGE_EVENTS =
            AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED or
                AccessibilityEvent.TYPE_WINDOW_CONTENT_CHANGED or
                AccessibilityEvent.TYPE_WINDOWS_CHANGED or
                AccessibilityEvent.TYPE_VIEW_SCROLLED
    }

    /** 最近一次表明屏幕仍在变化的事件发生的时间（开机以来的毫秒数）。 */
    @Volatile
    var lastEventAt: Long = SystemClock.uptimeMillis()
        private set

    lateinit var collector: UiTreeCollector
        private set
    lateinit var executor: ActionExecutor
        private set
    lateinit var capturer: ScreenCapturer
        private set
    lateinit var overlay: OverlayController
        private set

    override fun onServiceConnected() {
        collector = UiTreeCollector(this)
        executor = ActionExecutor(this)
        capturer = ScreenCapturer(this)
        overlay = OverlayController(this)
        instance = this
        AccessibilityRestorer.setWanted(this, true)
        AutomationBridge.notifyServiceState(true)
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent) {
        if ((event.eventType and SCREEN_CHANGE_EVENTS) == 0) return
        val pkg = event.packageName?.toString()
        // 状态栏时钟和我们自己的悬浮条一直在变，它们都不是要观察的页面。
        if (pkg == packageName || pkg == SYSTEM_UI) return
        lastEventAt = SystemClock.uptimeMillis()
    }

    override fun onInterrupt() = Unit

    override fun onUnbind(intent: Intent?): Boolean {
        // 只有正常解绑（用户在设置里关掉）才会走到这里；被强行停止或崩溃时进程直接被杀。
        AccessibilityRestorer.setWanted(this, false)
        instance = null
        if (::overlay.isInitialized) overlay.hide()
        AutomationBridge.notifyServiceState(false)
        return super.onUnbind(intent)
    }

    /**
     * 挂起，直到 [quietMs] 内没有屏幕变化事件，或者超过 [timeoutMs]。
     * 静默计时从调用这一刻重新开始，上一个动作之前的安静不算数。
     */
    suspend fun waitForIdle(quietMs: Long, timeoutMs: Long): Boolean {
        val start = SystemClock.uptimeMillis()
        lastEventAt = start
        while (true) {
            delay(50)
            val now = SystemClock.uptimeMillis()
            if (now - lastEventAt >= quietMs) return true
            if (now - start >= timeoutMs) return false
        }
    }

    /** 让悬浮条暂时不拦截触摸，派发 [gesture]，并挂起直到手势结束。 */
    suspend fun performGesture(gesture: GestureDescription): Boolean = withContext(Dispatchers.Main) {
        val overlayShown = overlay.isShowing
        if (overlayShown) {
            overlay.setPassThrough(true)
            delay(50)
        }
        try {
            suspendCancellableCoroutine { continuation ->
                val callback = object : GestureResultCallback() {
                    override fun onCompleted(gestureDescription: GestureDescription) {
                        if (continuation.isActive) continuation.resume(true)
                    }

                    override fun onCancelled(gestureDescription: GestureDescription) {
                        if (continuation.isActive) continuation.resume(false)
                    }
                }
                if (!dispatchGesture(gesture, callback, null)) continuation.resume(false)
            }
        } finally {
            if (overlayShown) overlay.setPassThrough(false)
        }
    }
}
