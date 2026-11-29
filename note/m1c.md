这段范围一共 9 个提交，34 个文件，+755 / −65。其中 `*.g.dart` / `*.g.kt` 是 Pigeon 生成的代码（约 176 行），还有图标 PNG，都不用读，实际要读的代码大约 500 行。

**先说一个关键点：直接读整段的净 diff，不要一个提交一个提交地看。** `3ca3adf` 加进来的"按坐标点击"，在 `3e036aa` 里又被删掉了。逐个提交读，会花时间去读已经不存在的代码。

```bash
git diff 186df43..HEAD -- . ':!*.g.dart' ':!*.g.kt' ':!*.png'
```

也可以在 GitHub 上看左右对比：<https://github.com/QiuwenZheng/andrent/compare/186df43...3e036aa>

阅读顺序沿着"一张截图从产生到交给模型"的路径走，预计总共 2.5 小时左右，可以分三次读完：第 1–2 站、第 3–4 站、第 5–7 站。

---


## 第 1 站：接口约定（10 分钟）

[pigeons/automation_api.dart:204](pigeons/automation_api.dart:204) 是 `Screenshot` 这个数据结构，[:248](pigeons/automation_api.dart:248) 是 `screenshot()` 方法。

- 要想清楚：截图为什么要带 `observationId`？提示：图上画的编号来自某一次读屏，需要知道是哪一次。

## 第 2 站：原生截图（30 分钟，重点）

[ScreenCapturer.kt](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/ScreenCapturer.kt) 是这次新增的核心文件，建议按这个顺序读：

1. [`capture()` :37](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/ScreenCapturer.kt:37)：整体流程是"截图 → 复制成可修改的位图 → 画框 → 存 PNG"。
   - 要想清楚：为什么系统给的位图不能直接在上面画？[:42](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/ScreenCapturer.kt:42) 那里为什么要 `copy` 一份？
2. [`takeScreenshot()` :55](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/ScreenCapturer.kt:55)：截图前先隐藏悬浮条。系统的截图 API 是"回调"风格的，这里用 `suspendCancellableCoroutine` 把它包装成协程可以等待的样子。
3. [`mark()` :88](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/ScreenCapturer.kt:88)：用 Canvas 画框和编号。
   - 要想清楚：为什么只给可交互元素画框？为什么要先画完所有框，再统一写编号？

然后是 4 处小改动，配合起来读：

- [OverlayController.kt:48](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/service/OverlayController.kt:48) `setHidden`：为什么用透明度隐藏，而不用 `INVISIBLE`？读提交 `323bf9b` 的说明。
- [UiTreeCollector.kt:40](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/UiTreeCollector.kt:40)：读屏快照里多存了一份元素列表，截图时按它画框。
- [AutomationApiImpl.kt:56](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/bridge/AutomationApiImpl.kt:56)：截图放到单独的工作线程里执行。
- [AgentAccessibilityService.kt:40](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/AgentAccessibilityService.kt:40)、[:48](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/AgentAccessibilityService.kt:48)：服务连上时创建截图器。

概念参考：
- [AccessibilityService.takeScreenshot](https://developer.android.com/reference/android/accessibilityservice/AccessibilityService#takeScreenshot(int,%20java.util.concurrent.Executor,%20android.accessibilityservice.AccessibilityService.TakeScreenshotCallback))
- [Bitmap.wrapHardwareBuffer](https://developer.android.com/reference/android/graphics/Bitmap#wrapHardwareBuffer(android.hardware.HardwareBuffer,%20android.graphics.ColorSpace))
- [Canvas](https://developer.android.com/reference/android/graphics/Canvas)
- [suspendCancellableCoroutine](https://kotlinlang.org/api/kotlinx.coroutines/kotlinx-coroutines-core/kotlinx.coroutines/suspend-cancellable-coroutine.html)

## 第 3 站：把图片发给模型（10 分钟）

[chat_types.dart:20](lib/core/llm/chat_types.dart:20) `UserMessage`：有图片时，消息内容变成"文字 + 图片"的数组，图片用 base64 的 data URL 表示；没有图片时仍然发纯文本。对照测试 [chat_types_test.dart:45](test/llm/chat_types_test.dart:45) 一起看。

- 要想清楚：没有图片时，为什么不也统一发数组？
- 概念参考：[data URL](https://developer.mozilla.org/en-US/docs/Web/URI/Reference/Schemes/data)

## 第 4 站：Agent 什么时候附图（30 分钟，重点）

[phone_agent.dart](lib/core/agent/phone_agent.dart)：

1. [`ScreenshotMode` :28](lib/core/agent/phone_agent.dart:28)：三种附图模式 `never` / `auto` / `always`。
2. [:98](lib/core/agent/phone_agent.dart:98)、[:101](lib/core/agent/phone_agent.dart:101)：两个状态，分别是"下一步要附图"和"这一步已经附了图"。
3. [:170](lib/core/agent/phone_agent.dart:170)：每一步决定附不附图。这里用了两个 Dart 新语法：
   - [switch 表达式](https://dart.dev/language/branches#switch-expressions)
   - `[?image]`，它的意思是"image 不为空才放进列表"（[null-aware element](https://dart.dev/language/collections#null-aware-element)，Dart 3.8 加入）

   要想清楚：截完图之后为什么要再检查一次"是否已停止"？
4. [:298](lib/core/agent/phone_agent.dart:298) `look_at_screen` 和 [:318](lib/core/agent/phone_agent.dart:318) "界面没变化就附图"，这是 `auto` 模式的两条触发规则。
5. [:502](lib/core/agent/phone_agent.dart:502) 是附图时提示词里多出来的说明；[:546](lib/core/agent/phone_agent.dart:546) `_screenshot()` 截图失败时只记日志、不中断任务。
6. 工具定义这边：[phone_tools.dart:16](lib/core/agent/phone_tools.dart:16) 是系统提示词里关于截图的规则，[:141](lib/core/agent/phone_tools.dart:141) 是 `look_at_screen` 工具。

要想清楚：图片为什么放在用户消息的最后？提示：和"前缀不变才能命中缓存"有关，见设计文档 6.2。

## 第 5 站：调试脚本（20 分钟）

- [script.dart:55–60](lib/features/debug/script.dart:55)：新增的三个命令 `screenshot` / `ask` / `vision`。
- [script_runner.dart](lib/features/debug/script_runner.dart)：
  - [:17](lib/features/debug/script_runner.dart:17)、[:23](lib/features/debug/script_runner.dart:23)：这里做了一处重构。以前调试页把创建好的 Agent 交给脚本执行器；现在改成交一个"创建模型客户端"的函数，由脚本执行器自己组装 Agent。原因是 `ask` 命令只需要模型、不需要 Agent。对照 [debug_page.dart:133](lib/features/debug/debug_page.dart:133)、[:150](lib/features/debug/debug_page.dart:150) 看。
  - [:198](lib/features/debug/script_runner.dart:198) `_screenshot`：截图前先等界面稳定并重新读屏，原因见提交 `669aa4d` 的说明（真机上画出了旧页面的编号）。
  - [:227](lib/features/debug/script_runner.dart:227) `_ask`，[:144](lib/features/debug/script_runner.dart:144) `vision`，[:150](lib/features/debug/script_runner.dart:150) `agent`。

## 第 6 站：测试（20 分钟）

建议先只读测试名字，把它们当成功能说明。

- [fake_host.dart:72](test/support/fake_host.dart:72)：假的截图实现，`onScreenshot` 可以替换成"永远不返回"或"返回错误"。
- [phone_agent_test.dart:19](test/agent/phone_agent_test.dart:19)：`FakeModel` 记录每次请求附了几张图。
- [phone_agent_test.dart:283–353](test/agent/phone_agent_test.dart:283)：6 个截图相关的测试，分别覆盖：look_at_screen、界面没变化时自动附图、强制视觉模式、截图期间按停止、截图失败、关闭截图。


---

**选读：坐标方案的来龙去脉**。想了解它为什么加了又删，可以依次看：

```bash
git show 3ca3adf -- lib/core/agent/phone_agent.dart
```

```bash
git show 3e036aa -- lib/core/agent/phone_agent.dart
```

前者是加坐标点击，后者是删掉它，再配合两个提交的说明文字一起看。

**读完后建议动手验证一次**：用 `screenshot` 命令截一张图，按设计文档第 15 节的方法取回电脑看，把画出来的框和 `mark()` 的代码对照起来理解。