package io.github.qiuwenzheng.robobean.automation

import android.accessibilityservice.AccessibilityService
import android.app.KeyguardManager
import android.graphics.Rect
import android.view.WindowManager
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityNodeInfo.AccessibilityAction
import android.view.accessibility.AccessibilityWindowInfo
import io.github.qiuwenzheng.robobean.bridge.Observation
import io.github.qiuwenzheng.robobean.bridge.UiElement
import io.github.qiuwenzheng.robobean.bridge.WindowSummary
import io.github.qiuwenzheng.robobean.system.SensitiveApps
import kotlin.math.min

private const val MAX_TEXT = 80
private const val MAX_ABSORBED_PARTS = 6
private const val MAX_ABSORBED_DEPTH = 4
private val WHITESPACE = Regex("\\s+")

/** 高德把高亮的标签原样放在文字里：`<font color=…>北京站</font>`。 */
private val HTML_TAG = Regex("</?(font|b|strong)\\b[^<>]*>")

/** 把可见窗口读成精简后的扁平元素列表（设计文档 5.2）。 */
class UiTreeCollector(private val service: AccessibilityService) {
    companion object {
        private const val SYSTEM_UI = "com.android.systemui"
        private const val MAX_DEPTH = 60
        private const val MAX_ELEMENTS = 400

        private val IGNORED_WINDOW_TYPES = setOf(
            AccessibilityWindowInfo.TYPE_ACCESSIBILITY_OVERLAY,
            AccessibilityWindowInfo.TYPE_INPUT_METHOD,
            AccessibilityWindowInfo.TYPE_SPLIT_SCREEN_DIVIDER,
        )
    }

    /** 输出的一个元素，连同它的节点和在屏幕上的位置。 */
    class Item(val element: UiElement, val node: AccessibilityNodeInfo, val rect: Rect) {
        /** 展示给模型的标签，执行前用来核对元素有没有被换成别的内容；输入框为 null，不核对。 */
        val label: String? get() = if (element.editable) null else element.text ?: element.description
    }

    /** 最近一次观察。动作凭编号找到元素：编号从 1 开始，[items] 里第 n 个就是 n + 1 号。 */
    class Snapshot(val observationId: Long, val items: List<Item>)

    @Volatile
    var latest: Snapshot? = null
        private set

    private var nextObservationId = 1L

    fun screenBounds(): Rect = service.getSystemService(WindowManager::class.java).currentWindowMetrics.bounds

    /**
     * 按读屏时的同一套规则，算出节点现在的标签（见 [Item.label]）。
     * 列表行被复用后节点还在、refresh() 也成功，但内容已经换成别的条目，只能靠比对标签发现。
     * 输入框返回 null：它的文字本来就会变。
     */
    fun labelOf(node: AccessibilityNodeInfo): String? =
        if (node.isEditable) null else ownLabelOf(node) ?: absorbedContent(node)?.text

    /** 要读的窗口和它的根节点，最上层的排在最前面。 */
    private fun windows(): List<Pair<AccessibilityWindowInfo, AccessibilityNodeInfo>> =
        service.windows.sortedByDescending { it.layer }.mapNotNull { window ->
            if (window.type in IGNORED_WINDOW_TYPES) return@mapNotNull null
            val root = window.root ?: return@mapNotNull null
            // 跳过状态栏和导航栏，除非用户拉下了通知栏或者弹出了系统对话框。
            if (root.packageName == SYSTEM_UI && !window.isActive && !window.isFocused) return@mapNotNull null
            window to root
        }

    /** 屏幕上有密码管理类应用时返回它的名字。 */
    fun sensitiveApp(visible: List<Pair<AccessibilityWindowInfo, AccessibilityNodeInfo>> = windows()): String? =
        visible.firstNotNullOfOrNull { (_, root) -> SensitiveApps.nameOf(service, root.packageName?.toString().orEmpty()) }

    fun collect(): Observation {
        // 只取一次：判断有没有敏感应用和读内容，看到的必须是同一批窗口。
        val visible = windows()
        val sensitiveApp = sensitiveApp(visible)
        val builder = Builder(screenBounds())
        if (sensitiveApp == null) {
            visible.forEachIndexed { index, (_, root) ->
                builder.walk(root, parentId = -1, windowIndex = index.toLong(), depth = 0, textAbsorbed = false, inClickable = false)
            }
        }
        val summaries = visible.map { (window, root) ->
            WindowSummary(root.packageName?.toString().orEmpty(), window.title?.toString(), window.isActive)
        }

        val observationId = nextObservationId++
        latest = Snapshot(observationId, builder.items)
        return Observation(
            observationId = observationId,
            packageName = (summaries.find { it.active } ?: summaries.firstOrNull())?.packageName.orEmpty(),
            windows = summaries,
            elements = builder.items.map { it.element },
            locked = service.getSystemService(KeyguardManager::class.java).isKeyguardLocked,
            sensitiveApp = sensitiveApp,
        )
    }

    private class Builder(private val screen: Rect) {
        val items = mutableListOf<Item>()

        /**
         * 输出可交互的节点、带文字的节点和没有文字的图片。自身没有标签的可点击节点，在子节点文字不多时会把
         * 它们吸收为自己的标签（典型的是列表行），这些只有文字的子节点随后就不再单独输出。
         */
        fun walk(
            node: AccessibilityNodeInfo,
            parentId: Long,
            windowIndex: Long,
            depth: Int,
            textAbsorbed: Boolean,
            inClickable: Boolean,
        ) {
            if (depth > MAX_DEPTH || items.size >= MAX_ELEMENTS) return
            if (!node.isVisibleToUser) return
            val rect = Rect()
            node.getBoundsInScreen(rect)
            if (!rect.intersect(screen) || rect.isEmpty) return

            val interactive = node.isClickable || node.isLongClickable || node.isScrollable ||
                node.isEditable || node.isCheckable

            var id = parentId
            var absorbChildren = textAbsorbed
            if (interactive) {
                val content = absorbedContent(node)
                // 没有标签、只包着其他控件的容器没有信息量，里面的控件反正会单独列出。
                val wrapper = content != null && !content.hasText && content.hasInteractive &&
                    !node.isScrollable && !node.isCheckable
                if (!wrapper) {
                    id = emit(node, rect, parentId, windowIndex, content?.text)
                    // 只有完整吸收了子节点的文字，才跳过这些子节点。
                    absorbChildren = content?.text != null
                }
            } else if (!textAbsorbed && ownLabelOf(node) != null || !inClickable && isPicture(node, rect)) {
                id = emit(node, rect, parentId, windowIndex, null)
            }

            val clickable = inClickable || node.isClickable || node.isLongClickable
            val children = (0 until node.childCount).mapNotNull(node::getChild)
            // 两个全屏页面叠在同一个窗口里时（例如聊天页盖在列表上），下面那层也算 isVisibleToUser，
            // 但看不到、点不着，不输出。
            val cover = children.filter { children.size > 1 && coversScreen(it) }.maxOfOrNull { it.drawingOrder }
            for (child in children) {
                if (cover != null && child.drawingOrder < cover) continue
                walk(child, id, windowIndex, depth + 1, absorbChildren, clickable)
            }
        }

        /**
         * 相册里的缩略图：没有文字，也不说自己能点，但点得开，看截图能认出来（设计文档 5.2）。
         * 太小的多半是装饰；在可点击容器里的不用单独列，点容器就行。
         */
        private fun isPicture(node: AccessibilityNodeInfo, rect: Rect): Boolean =
            isImage(node) && min(rect.width(), rect.height()) >= screen.width() / 8

        /** 铺满屏幕、会接住触摸的页面：自己或里面某一层可点击、有内容。 */
        private fun coversScreen(node: AccessibilityNodeInfo): Boolean {
            if (!node.isVisibleToUser || !Rect().also(node::getBoundsInScreen).contains(screen)) return false
            if (node.childCount > 0 && node.isClickable) return true
            return (0 until node.childCount).any { i -> node.getChild(i)?.let(::coversScreen) == true }
        }

        @Suppress("DEPRECATION") // isChecked 已弃用，但替代它的三态 getChecked() 需要 API 36。
        private fun emit(
            node: AccessibilityNodeInfo,
            rect: Rect,
            parentId: Long,
            windowIndex: Long,
            absorbedText: String?,
        ): Long {
            val id = items.size + 1L
            val range = node.rangeInfo
            val element = UiElement(
                id = id,
                parentId = parentId,
                windowIndex = windowIndex,
                role = roleOf(node),
                text = textOf(node) ?: absorbedText,
                description = clean(node.contentDescription),
                hint = clean(node.hintText),
                viewId = node.viewIdResourceName?.substringAfter(":id/"),
                clickable = node.isClickable,
                longClickable = node.isLongClickable,
                scrollable = node.isScrollable,
                canScrollForward = AccessibilityAction.ACTION_SCROLL_FORWARD in node.actionList,
                canScrollBackward = AccessibilityAction.ACTION_SCROLL_BACKWARD in node.actionList,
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
            )
            items += Item(element, node, rect)
            return id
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
                isImage(node) && (node.isClickable || node.isLongClickable) -> "button"
                isImage(node) -> "image"
                node.isClickable || node.isLongClickable -> "item"
                node.isScrollable -> "scroll"
                else -> "text"
            }
        }
    }
}

/** Drawee 是图片库 Fresco 的控件，荣耀图库的缩略图用的就是它。 */
private fun isImage(node: AccessibilityNodeInfo): Boolean =
    node.className?.let { "Image" in it || "Drawee" in it } == true

private class Content(
    /** 完整收集到的文字；没有文字，或者文字多到收不全时为 null。 */
    val text: String?,
    val hasText: Boolean,
    val hasInteractive: Boolean,
)

/**
 * 收集不可交互后代节点的文字，作为该节点的标签。可交互的后代保留自己的文字，
 * 因为它们会作为独立元素列出。文字超过 [MAX_ABSORBED_PARTS] 段、[MAX_TEXT] 字或者藏得太深时
 * 不做吸收，子节点照常单独列出：宁可多几行，也不能把信息丢掉。
 */
private fun descendantContent(node: AccessibilityNodeInfo): Content {
    val parts = mutableListOf<String>()
    var hasInteractive = false
    var complete = true
    fun visit(current: AccessibilityNodeInfo, depth: Int) {
        for (i in 0 until current.childCount) {
            if (!complete) return
            val child = current.getChild(i) ?: continue
            if (!child.isVisibleToUser) continue
            if (child.isClickable || child.isLongClickable || child.isEditable || child.isCheckable) {
                hasInteractive = true
                continue
            }
            ownLabelOf(child)?.let(parts::add)
            when {
                parts.size > MAX_ABSORBED_PARTS -> complete = false
                child.childCount == 0 -> Unit
                depth >= MAX_ABSORBED_DEPTH -> complete = false
                else -> visit(child, depth + 1)
            }
        }
    }
    visit(node, 1)
    // 单段文字超过 MAX_TEXT 时已被 clean() 截断，拼起来必然也超长，同样算收不全。
    val joined = parts.distinct().joinToString(" ")
    if (joined.length > MAX_TEXT) complete = false
    return Content(
        text = joined.takeIf { complete && it.isNotEmpty() },
        hasText = parts.isNotEmpty(),
        hasInteractive = hasInteractive,
    )
}

/** 自己没有标签的可点击节点，用里面的文字当标签；其他节点返回 null。 */
private fun absorbedContent(node: AccessibilityNodeInfo): Content? =
    if ((node.isClickable || node.isLongClickable) && !node.isEditable && ownLabelOf(node) == null) {
        descendantContent(node)
    } else {
        null
    }

/** 节点自己的标签：文字，没有时用描述。 */
private fun ownLabelOf(node: AccessibilityNodeInfo): String? = textOf(node) ?: clean(node.contentDescription)

/** 节点的文字；如果显示的只是提示文字（hint），返回 null。 */
private fun textOf(node: AccessibilityNodeInfo): String? =
    if (node.isShowingHintText) null else clean(node.text)

private fun clean(value: CharSequence?): String? =
    value?.toString()?.replace(HTML_TAG, "")?.replace(WHITESPACE, " ")?.trim()?.takeIf { it.isNotEmpty() }?.let(::truncate)

private fun truncate(value: String): String =
    if (value.length > MAX_TEXT) value.take(MAX_TEXT) + "…" else value
