package io.github.qiuwenzheng.andrent.automation

import android.accessibilityservice.AccessibilityService
import android.graphics.Rect
import android.view.WindowManager
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityWindowInfo
import io.github.qiuwenzheng.andrent.bridge.Observation
import io.github.qiuwenzheng.andrent.bridge.UiElement
import io.github.qiuwenzheng.andrent.bridge.WindowSummary

/** Reads the visible windows into a pruned, flat element list (design doc 5.2). */
class UiTreeCollector(private val service: AccessibilityService) {
    companion object {
        private const val SYSTEM_UI = "com.android.systemui"
        private const val MAX_DEPTH = 60
        private const val MAX_ELEMENTS = 400
        private const val MAX_TEXT = 80

        private val IGNORED_WINDOW_TYPES = setOf(
            AccessibilityWindowInfo.TYPE_ACCESSIBILITY_OVERLAY,
            AccessibilityWindowInfo.TYPE_INPUT_METHOD,
            AccessibilityWindowInfo.TYPE_SPLIT_SCREEN_DIVIDER,
        )
    }

    /** The nodes behind the latest observation, so actions can refer to elements by id. */
    class Snapshot(
        val observationId: Long,
        val nodes: Map<Long, AccessibilityNodeInfo>,
        val bounds: Map<Long, Rect>,
    )

    @Volatile
    var latest: Snapshot? = null
        private set

    private var nextObservationId = 1L

    fun screenBounds(): Rect = service.getSystemService(WindowManager::class.java).currentWindowMetrics.bounds

    fun collect(): Observation {
        val screen = screenBounds()
        val builder = Builder(screen)
        val summaries = mutableListOf<WindowSummary>()
        var activePackage: String? = null

        for (window in service.windows.sortedByDescending { it.layer }) {
            if (window.type in IGNORED_WINDOW_TYPES) continue
            val root = window.root ?: continue
            val pkg = root.packageName?.toString().orEmpty()
            // Status and navigation bars, unless the user pulled down the shade or a system dialog is up.
            if (pkg == SYSTEM_UI && !window.isActive && !window.isFocused) continue

            val index = summaries.size.toLong()
            summaries += WindowSummary(index, pkg, window.title?.toString(), window.isActive)
            if (window.isActive) activePackage = pkg
            builder.walk(root, parentId = -1, windowIndex = index, depth = 0, textAbsorbed = false)
        }

        val observationId = nextObservationId++
        latest = Snapshot(observationId, builder.nodes, builder.bounds)
        return Observation(
            observationId = observationId,
            packageName = activePackage ?: summaries.firstOrNull()?.packageName.orEmpty(),
            screenWidth = screen.width().toLong(),
            screenHeight = screen.height().toLong(),
            windows = summaries,
            elements = builder.elements,
            timestampMs = System.currentTimeMillis(),
        )
    }

    private class Builder(private val screen: Rect) {
        val elements = mutableListOf<UiElement>()
        val nodes = HashMap<Long, AccessibilityNodeInfo>()
        val bounds = HashMap<Long, Rect>()

        /**
         * Emits interactive nodes and nodes with text. A clickable node without its own label takes the
         * text of its children (typical list rows); those text-only children are then skipped.
         */
        fun walk(node: AccessibilityNodeInfo, parentId: Long, windowIndex: Long, depth: Int, textAbsorbed: Boolean) {
            if (depth > MAX_DEPTH || elements.size >= MAX_ELEMENTS) return
            if (!node.isVisibleToUser) return
            val rect = Rect()
            node.getBoundsInScreen(rect)
            if (!rect.intersect(screen) || rect.isEmpty) return

            val interactive = node.isClickable || node.isLongClickable || node.isScrollable ||
                node.isEditable || node.isCheckable
            val ownLabel = textOf(node) ?: clean(node.contentDescription)

            var id = parentId
            var absorbChildren = textAbsorbed
            if (interactive) {
                val content = if (ownLabel == null && (node.isClickable || node.isLongClickable) && !node.isEditable) {
                    descendantContent(node)
                } else {
                    null
                }
                // A label-less wrapper around other controls adds nothing; its controls are listed anyway.
                val wrapper = content != null && content.text == null && content.hasInteractive &&
                    !node.isScrollable && !node.isCheckable
                if (!wrapper) {
                    id = emit(node, rect, parentId, windowIndex, content?.text)
                    absorbChildren = content?.text != null
                }
            } else if (ownLabel != null && !textAbsorbed) {
                id = emit(node, rect, parentId, windowIndex, null)
            }

            for (i in 0 until node.childCount) {
                val child = node.getChild(i) ?: continue
                walk(child, id, windowIndex, depth + 1, absorbChildren)
            }
        }

        @Suppress("DEPRECATION") // isChecked: the tri-state getChecked() needs API 36.
        private fun emit(
            node: AccessibilityNodeInfo,
            rect: Rect,
            parentId: Long,
            windowIndex: Long,
            absorbedText: String?,
        ): Long {
            val id = elements.size + 1L
            val range = node.rangeInfo
            elements += UiElement(
                id = id,
                parentId = parentId,
                windowIndex = windowIndex,
                role = roleOf(node),
                text = textOf(node) ?: absorbedText,
                description = clean(node.contentDescription),
                hint = clean(node.hintText),
                viewId = node.viewIdResourceName?.substringAfter(":id/"),
                className = node.className?.toString().orEmpty(),
                clickable = node.isClickable,
                longClickable = node.isLongClickable,
                scrollable = node.isScrollable,
                editable = node.isEditable,
                checkable = node.isCheckable,
                checked = node.isChecked,
                enabled = node.isEnabled,
                focused = node.isFocused,
                selected = node.isSelected,
                password = node.isPassword,
                rangeCurrent = range?.current?.toDouble(),
                rangeMin = range?.min?.toDouble(),
                rangeMax = range?.max?.toDouble(),
                left = rect.left.toLong(),
                top = rect.top.toLong(),
                right = rect.right.toLong(),
                bottom = rect.bottom.toLong(),
            )
            nodes[id] = node
            bounds[id] = Rect(rect)
            return id
        }

        private class Content(val text: String?, val hasInteractive: Boolean)

        /**
         * Text of the non-interactive descendants, which the node absorbs as its label. Interactive
         * descendants keep their own text, since they are listed as elements of their own.
         */
        private fun descendantContent(node: AccessibilityNodeInfo): Content {
            val parts = mutableListOf<String>()
            var hasInteractive = false
            fun visit(current: AccessibilityNodeInfo, depth: Int) {
                if (depth > 4 || parts.size >= 6) return
                for (i in 0 until current.childCount) {
                    val child = current.getChild(i) ?: continue
                    if (!child.isVisibleToUser) continue
                    if (child.isClickable || child.isLongClickable || child.isEditable || child.isCheckable) {
                        hasInteractive = true
                        continue
                    }
                    (textOf(child) ?: clean(child.contentDescription))?.let(parts::add)
                    visit(child, depth + 1)
                }
            }
            visit(node, 1)
            val text = parts.distinct().joinToString(" ").takeIf { it.isNotEmpty() }?.let(::truncate)
            return Content(text, hasInteractive)
        }

        private fun roleOf(node: AccessibilityNodeInfo): String {
            val cls = node.className?.toString().orEmpty()
            val interactive = node.isClickable || node.isLongClickable || node.isScrollable
            return when {
                node.isEditable || cls.endsWith("EditText") -> "edit"
                cls.contains("Switch") || cls.contains("ToggleButton") -> "switch"
                cls.contains("RadioButton") -> "radio"
                cls.contains("CheckBox") || node.isCheckable -> "checkbox"
                cls.contains("SeekBar") || cls.contains("Slider") || (node.rangeInfo != null && interactive) -> "slider"
                cls.endsWith("Button") -> "button"
                cls.contains("Image") && (node.isClickable || node.isLongClickable) -> "button"
                cls.contains("Image") -> "image"
                node.isClickable || node.isLongClickable -> "item"
                node.isScrollable -> "scroll"
                else -> "text"
            }
        }

        /** The node's text, unless it is only showing its hint. */
        private fun textOf(node: AccessibilityNodeInfo): String? =
            if (node.isShowingHintText) null else clean(node.text)

        private fun clean(value: CharSequence?): String? =
            value?.toString()?.replace(WHITESPACE, " ")?.trim()?.takeIf { it.isNotEmpty() }?.let(::truncate)

        private fun truncate(value: String): String =
            if (value.length > MAX_TEXT) value.take(MAX_TEXT) + "…" else value

        companion object {
            private val WHITESPACE = Regex("\\s+")
        }
    }
}
