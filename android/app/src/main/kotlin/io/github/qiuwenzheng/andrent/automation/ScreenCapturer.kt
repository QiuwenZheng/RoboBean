package io.github.qiuwenzheng.andrent.automation

import android.accessibilityservice.AccessibilityService
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.view.Display
import io.github.qiuwenzheng.andrent.bridge.FlutterError
import io.github.qiuwenzheng.andrent.bridge.Screenshot
import io.github.qiuwenzheng.andrent.bridge.UiElement
import java.io.ByteArrayOutputStream
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext

/**
 * 截图，并按最近一次观察给可交互元素画框、标上和 UI 树相同的编号（设计文档 5.3 的 Set-of-Mark），
 * 这样模型看图后同样回答"点第几个"。
 */
class ScreenCapturer(private val service: AgentAccessibilityService) {
    companion object {
        private const val JPEG_QUALITY = 80

        /** 相邻的框用不同颜色，挤在一起时也分得清。都是能衬白字的深色。 */
        private val COLORS = intArrayOf(
            0xFFE53935.toInt(), 0xFF1E88E5.toInt(), 0xFF43A047.toInt(), 0xFF8E24AA.toInt(),
            0xFFEF6C00.toInt(), 0xFF00897B.toInt(), 0xFFD81B60.toInt(), 0xFF5D4037.toInt(),
        )
    }

    suspend fun capture(maxEdge: Int): Screenshot {
        val snapshot = service.collector.latest
        val result = takeScreenshot()
        // 系统给的是显存里的硬件位图，不能在上面画，所以复制一份普通位图。
        val full = result.hardwareBuffer.use { buffer ->
            val hardware = Bitmap.wrapHardwareBuffer(buffer, result.colorSpace)
                ?: throw FlutterError("screenshot_failed", "截图无法转换成位图")
            hardware.copy(Bitmap.Config.ARGB_8888, false).also { hardware.recycle() }
        }
        val scale = min(1f, maxEdge.toFloat() / max(full.width, full.height))
        val width = (full.width * scale).roundToInt()
        val height = (full.height * scale).roundToInt()
        val image = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(image)
        canvas.drawBitmap(full, null, RectF(0f, 0f, width.toFloat(), height.toFloat()), Paint(Paint.FILTER_BITMAP_FLAG))
        if (snapshot != null) mark(canvas, snapshot.elements, scale, max(width, height))
        val jpeg = ByteArrayOutputStream().use { out ->
            image.compress(Bitmap.CompressFormat.JPEG, JPEG_QUALITY, out)
            out.toByteArray()
        }
        return Screenshot(jpeg, width.toLong(), height.toLong(), snapshot?.observationId)
    }

    /** 截取整个屏幕，期间临时隐藏悬浮条。悬浮条只能在主线程操作。 */
    private suspend fun takeScreenshot(): AccessibilityService.ScreenshotResult = withContext(Dispatchers.Main) {
        val overlay = service.overlay
        val overlayShown = overlay.isShowing
        if (overlayShown) {
            overlay.setHidden(true)
            delay(50) // 等隐藏后的画面真正显示到屏幕上
        }
        try {
            suspendCancellableCoroutine { continuation ->
                // 回调只交回结果，转换放到协程里做：出了异常由 Pigeon 转给 Dart，原生层不会崩溃。
                service.takeScreenshot(
                    Display.DEFAULT_DISPLAY,
                    { it.run() },
                    object : AccessibilityService.TakeScreenshotCallback {
                        override fun onSuccess(screenshot: AccessibilityService.ScreenshotResult) =
                            continuation.resume(screenshot)

                        override fun onFailure(errorCode: Int) {
                            val reason = when (errorCode) {
                                AccessibilityService.ERROR_TAKE_SCREENSHOT_INTERVAL_TIME_SHORT -> "距离上次截图太近"
                                else -> "错误码 $errorCode"
                            }
                            continuation.resumeWithException(FlutterError("screenshot_failed", "截图失败：$reason"))
                        }
                    },
                )
            }
        } finally {
            if (overlayShown) overlay.setHidden(false)
        }
    }

    /** 只给可交互元素画框：滚动区域常常占满大半个屏幕，框上去只会挡住内容。 */
    private fun mark(canvas: Canvas, elements: List<UiElement>, scale: Float, longEdge: Int) {
        val marks = elements
            .filter { it.clickable || it.longClickable || it.editable || it.checkable }
            .map { it to RectF(it.left * scale, it.top * scale, it.right * scale, it.bottom * scale) }
        val stroke = Paint().apply {
            style = Paint.Style.STROKE
            strokeWidth = max(2f, longEdge / 500f)
        }
        val fill = Paint()
        val text = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            textSize = longEdge / 55f
            typeface = Typeface.DEFAULT_BOLD
        }
        val pad = text.textSize / 5

        // 先画完所有框再写编号，免得编号被别的框线压住。
        for ((element, box) in marks) {
            stroke.color = colorOf(element)
            canvas.drawRect(box, stroke)
        }
        for ((element, box) in marks) {
            val label = element.id.toString()
            fill.color = colorOf(element)
            canvas.drawRect(
                box.left,
                box.top,
                box.left + text.measureText(label) + pad * 2,
                box.top + text.descent() - text.ascent() + pad,
                fill,
            )
            canvas.drawText(label, box.left + pad, box.top + pad / 2 - text.ascent(), text)
        }
    }

    private fun colorOf(element: UiElement) = COLORS[(element.id % COLORS.size).toInt()]
}
