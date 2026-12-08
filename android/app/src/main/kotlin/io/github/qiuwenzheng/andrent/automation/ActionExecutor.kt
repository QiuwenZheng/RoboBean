package io.github.qiuwenzheng.andrent.automation

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.app.KeyguardManager
import android.graphics.Path
import android.graphics.Rect
import android.os.Bundle
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityNodeInfo.AccessibilityAction
import io.github.qiuwenzheng.andrent.bridge.ActionRequest
import io.github.qiuwenzheng.andrent.bridge.ActionResult
import io.github.qiuwenzheng.andrent.bridge.ActionType
import io.github.qiuwenzheng.andrent.bridge.ScrollDirection

/**
 * 执行单个动作。针对元素的动作先尝试无障碍节点动作，失败后退回到在元素边界上做手势（设计文档 5.4）。
 */
class ActionExecutor(private val service: AgentAccessibilityService) {
    private class Target(val node: AccessibilityNodeInfo, val rect: Rect)

    private class ActionError(message: String) : Exception(message)

    suspend fun perform(request: ActionRequest): ActionResult = try {
        // 锁屏时什么都不做：所有调用方（Agent、调试脚本、以后的其他入口）都在这里统一拦下，
        // 免得点到密码键盘上。解锁只能由用户自己来。
        if (service.getSystemService(KeyguardManager::class.java).isKeyguardLocked) {
            throw ActionError("手机处于锁屏状态，不执行任何操作，请用户先解锁")
        }
        service.collector.sensitiveApp()?.let { throw ActionError("屏幕上是「$it」，Andrent 不操作这类应用") }
        when (request.type) {
            ActionType.TAP -> tap(request, longPress = false)
            ActionType.LONG_PRESS -> tap(request, longPress = true)
            ActionType.SET_TEXT -> setText(request)
            ActionType.IME_ENTER -> imeEnter(request)
            ActionType.SCROLL -> scroll(request)
            ActionType.SWIPE -> swipe(request)
            ActionType.BACK -> global(AccessibilityService.GLOBAL_ACTION_BACK)
            ActionType.HOME -> global(AccessibilityService.GLOBAL_ACTION_HOME)
            ActionType.RECENTS -> global(AccessibilityService.GLOBAL_ACTION_RECENTS)
        }
    } catch (e: ActionError) {
        fail(e.message)
    }

    private suspend fun tap(request: ActionRequest, longPress: Boolean): ActionResult {
        val target = target(request)
        if (target != null) {
            val action = if (longPress) AccessibilityNodeInfo.ACTION_LONG_CLICK else AccessibilityNodeInfo.ACTION_CLICK
            val actionable = ancestorOrSelf(target.node) { if (longPress) it.isLongClickable else it.isClickable }
            if (actionable?.performAction(action) == true) return ok("node")
            return gesture(tapGesture(target.rect.exactCenterX(), target.rect.exactCenterY(), longPress))
        }
        val x = request.x ?: throw ActionError("点击需要元素编号或坐标")
        val y = request.y ?: throw ActionError("点击需要元素编号或坐标")
        return gesture(tapGesture(x.toFloat(), y.toFloat(), longPress))
    }

    /** 输入目标只能是指定的输入框或当前有焦点的输入框；确定不了就失败，不去猜。 */
    private fun setText(request: ActionRequest): ActionResult {
        val text = request.text ?: throw ActionError("输入需要 text")
        val node = target(request)?.let(::requireEditable)
            ?: service.findFocus(AccessibilityNodeInfo.FOCUS_INPUT)?.takeIf { it.isEditable }
            ?: throw ActionError("没有指定输入框，也没有获得焦点的输入框")
        // 密码一律不代输（设计文档 9.1 的 L3）。
        if (node.isPassword) throw ActionError("这是密码输入框，Andrent 不会代为输入，请交给用户")

        val args = Bundle().apply {
            putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, text)
        }
        return if (node.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, args)) ok("node") else fail("输入框不接受文本")
    }

    private fun imeEnter(request: ActionRequest): ActionResult {
        val node = target(request)?.let(::requireEditable)
            ?: service.findFocus(AccessibilityNodeInfo.FOCUS_INPUT)
            ?: throw ActionError("没有获得焦点的输入框")
        return if (node.performAction(AccessibilityAction.ACTION_IME_ENTER.id)) ok("node") else fail("输入框不支持回车")
    }

    private suspend fun scroll(request: ActionRequest): ActionResult {
        val direction = request.direction ?: ScrollDirection.DOWN
        val target = target(request)
        // 指定了元素就只滚它所在的区域；只有没指定时才找屏幕上最大的可滚动区域。
        val node = if (target != null) ancestorOrSelf(target.node) { it.isScrollable } else largestScrollable()

        if (node != null) {
            val directional = when (direction) {
                ScrollDirection.UP -> AccessibilityAction.ACTION_SCROLL_UP
                ScrollDirection.DOWN -> AccessibilityAction.ACTION_SCROLL_DOWN
                ScrollDirection.LEFT -> AccessibilityAction.ACTION_SCROLL_LEFT
                ScrollDirection.RIGHT -> AccessibilityAction.ACTION_SCROLL_RIGHT
            }
            if (node.actionList.contains(directional) && node.performAction(directional.id)) return ok("node")
            val forward = direction == ScrollDirection.DOWN || direction == ScrollDirection.RIGHT
            val sequential = if (forward) AccessibilityNodeInfo.ACTION_SCROLL_FORWARD else AccessibilityNodeInfo.ACTION_SCROLL_BACKWARD
            if (node.performAction(sequential)) return ok("node")
        }

        val area = target?.rect ?: node?.let { Rect().also(it::getBoundsInScreen) } ?: service.collector.screenBounds()
        return gesture(scrollGesture(area, direction))
    }

    private suspend fun swipe(request: ActionRequest): ActionResult {
        val x1 = request.x
        val y1 = request.y
        val x2 = request.x2
        val y2 = request.y2
        if (x1 == null || y1 == null || x2 == null || y2 == null) throw ActionError("滑动需要起点和终点坐标")
        val path = Path().apply {
            moveTo(clampX(x1.toFloat()), clampY(y1.toFloat()))
            lineTo(clampX(x2.toFloat()), clampY(y2.toFloat()))
        }
        return gesture(stroke(path, request.durationMs ?: 300))
    }

    private fun global(action: Int): ActionResult =
        if (service.performGlobalAction(action)) ok("global") else fail("系统拒绝了全局动作")

    /**
     * [request] 在最近一次观察里指向的元素；没有指定元素时返回 null。
     * 元素在观察之后已经消失或移出屏幕时报错，交给下一轮重新观察（设计文档 5.2）。
     */
    private fun target(request: ActionRequest): Target? {
        val id = request.elementId ?: return null
        val snapshot = service.collector.latest ?: throw ActionError("还没有读取过屏幕")
        val observationId = request.observationId
        if (observationId != null && observationId != snapshot.observationId) {
            throw ActionError("元素编号来自过期的观察 #$observationId，当前是 #${snapshot.observationId}")
        }
        val node = snapshot.nodes[id] ?: throw ActionError("没有编号为 $id 的元素")
        // 视图已消失说明观察之后界面变了，旧坐标上可能已经换成别的控件（比如弹窗里的"删除"），绝不能盲点。
        if (!node.refresh()) throw ActionError("元素 [$id] 已经不在了，界面已变化，请重新观察")
        // 列表行被复用时节点还在、refresh() 也成功，但内容已经换成了别的条目，点下去就点错了。
        val expected = snapshot.labels[id]
        if (expected != null) {
            val current = service.collector.labelOf(node)
            if (current != expected) {
                throw ActionError("元素 [$id] 的内容变了（观察时是「$expected」，现在是「${current ?: "无"}」），请重新观察")
            }
        }
        // 用刷新后的位置做手势：元素可能已经移动，比如列表滚动了一点。
        val rect = Rect().also(node::getBoundsInScreen)
        if (!rect.intersect(service.collector.screenBounds()) || rect.isEmpty) {
            throw ActionError("元素 [$id] 已移出屏幕，请重新观察")
        }
        return Target(node, rect)
    }

    /** 指定元素本身或它内部 3 层以内的输入框；都不是就报错，免得把字输进别的输入框。 */
    private fun requireEditable(target: Target): AccessibilityNodeInfo =
        editableWithin(target.node) ?: throw ActionError("指定的元素不是输入框")

    private fun ancestorOrSelf(node: AccessibilityNodeInfo, predicate: (AccessibilityNodeInfo) -> Boolean): AccessibilityNodeInfo? {
        var current: AccessibilityNodeInfo? = node
        repeat(6) {
            val candidate = current ?: return null
            if (predicate(candidate)) return candidate
            current = candidate.parent
        }
        return null
    }

    private fun editableWithin(node: AccessibilityNodeInfo): AccessibilityNodeInfo? {
        if (node.isEditable) return node
        val queue = ArrayDeque(listOf(node to 0))
        while (queue.isNotEmpty()) {
            val (current, depth) = queue.removeFirst()
            if (current.isEditable) return current
            if (depth >= 3) continue
            for (i in 0 until current.childCount) current.getChild(i)?.let { queue.addLast(it to depth + 1) }
        }
        return null
    }

    private fun largestScrollable(): AccessibilityNodeInfo? {
        val snapshot = service.collector.latest ?: return null
        return snapshot.nodes.entries
            .filter { it.value.refresh() && it.value.isScrollable }
            .maxByOrNull { snapshot.bounds.getValue(it.key).let { r -> r.width() * r.height() } }
            ?.value
    }

    private suspend fun gesture(description: GestureDescription): ActionResult =
        if (service.performGesture(description)) ok("gesture") else fail("手势被取消")

    private fun tapGesture(x: Float, y: Float, longPress: Boolean): GestureDescription =
        stroke(Path().apply { moveTo(clampX(x), clampY(y)) }, if (longPress) 700 else 60)

    /** 滑动使 [direction] 方向的内容进入视野：向下滚动时手指往上划。 */
    private fun scrollGesture(area: Rect, direction: ScrollDirection): GestureDescription {
        val cx = area.exactCenterX()
        val cy = area.exactCenterY()
        val dx = area.width() * 0.3f
        val dy = area.height() * 0.3f
        val (from, to) = when (direction) {
            ScrollDirection.DOWN -> (cx to cy + dy) to (cx to cy - dy)
            ScrollDirection.UP -> (cx to cy - dy) to (cx to cy + dy)
            ScrollDirection.RIGHT -> (cx + dx to cy) to (cx - dx to cy)
            ScrollDirection.LEFT -> (cx - dx to cy) to (cx + dx to cy)
        }
        val path = Path().apply {
            moveTo(clampX(from.first), clampY(from.second))
            lineTo(clampX(to.first), clampY(to.second))
        }
        return stroke(path, 300)
    }

    private fun stroke(path: Path, durationMs: Long): GestureDescription =
        GestureDescription.Builder()
            .addStroke(GestureDescription.StrokeDescription(path, 0, durationMs))
            .build()

    private fun clampX(x: Float): Float = x.coerceIn(0f, service.collector.screenBounds().width() - 1f)

    private fun clampY(y: Float): Float = y.coerceIn(0f, service.collector.screenBounds().height() - 1f)

    private fun ok(method: String) = ActionResult(success = true, method = method)

    private fun fail(error: String?) = ActionResult(success = false, method = "none", error = error)
}
