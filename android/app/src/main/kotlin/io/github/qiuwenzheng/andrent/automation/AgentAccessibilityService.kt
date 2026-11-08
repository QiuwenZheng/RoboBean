package io.github.qiuwenzheng.andrent.automation

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.content.Intent
import android.os.SystemClock
import android.view.accessibility.AccessibilityEvent
import io.github.qiuwenzheng.andrent.bridge.AutomationBridge
import io.github.qiuwenzheng.andrent.service.OverlayController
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

    /** Uptime of the last event suggesting the screen is still changing. */
    @Volatile
    var lastEventAt: Long = SystemClock.uptimeMillis()
        private set

    lateinit var collector: UiTreeCollector
        private set
    lateinit var executor: ActionExecutor
        private set
    lateinit var overlay: OverlayController
        private set

    override fun onServiceConnected() {
        collector = UiTreeCollector(this)
        executor = ActionExecutor(this)
        overlay = OverlayController(this)
        instance = this
        AutomationBridge.notifyServiceState(true)
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent) {
        if ((event.eventType and SCREEN_CHANGE_EVENTS) == 0) return
        val pkg = event.packageName?.toString()
        // The status bar clock and our own overlay change all the time; neither is the page under test.
        if (pkg == packageName || pkg == SYSTEM_UI) return
        lastEventAt = SystemClock.uptimeMillis()
    }

    override fun onInterrupt() = Unit

    override fun onUnbind(intent: Intent?): Boolean {
        instance = null
        if (::overlay.isInitialized) overlay.hide()
        AutomationBridge.notifyServiceState(false)
        return super.onUnbind(intent)
    }

    /**
     * Suspends until no screen-change event arrived for [quietMs], or [timeoutMs] passed.
     * The quiet period restarts now, so silence from before the last action does not count.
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

    /** Dispatches [gesture] with the overlay made click-through, and suspends until it ends. */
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
