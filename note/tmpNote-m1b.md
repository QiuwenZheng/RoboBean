这份笔记覆盖 `0003550` 之后的 8 个提交（到 `5d97eb2`）。新写的代码：Dart 约 1,350 行（7 个新文件）、Kotlin 约 145 行（2 个新文件）、测试约 600 行；另外改了约 400 行已有代码。自动生成的代码变化约 270 行，不用读。

这一轮做了四件事：手机 Agent 接入模型（M1 第 8、9 项）、无障碍被清理后自动恢复、锁屏保护、两轮代码审查的修复。

| 提交 | 内容 | 要不要读 |
| --- | --- | --- |
| `32af03f` style: 代码注释改为中文 | 改动遍布几乎所有文件，但只动了注释 | 跳过 |
| `4436bbd` chore: 简化 .gitignore | | 跳过 |
| `b15cd93` fix: 修复代码审查发现的问题 | 另一个会话做的审查修复：前台服务停止方式、元素消失时不盲点、文字吸收不丢信息等 | 第 7、8 站会读到 |
| `563e418` 项目内的临时笔记 | 就是 `tmpNote-m1.md` | 跳过 |
| `203dba1` feat: 无障碍服务被系统清理后自动恢复 | | 第 8 站 |
| `c90e106` feat: 手机 Agent 接入模型 | 这一轮的主体 | 第 3–6 站 |
| `ce56a5f` docs: 记录 B 站和相册的读屏实测结果 | 只有文档 | 第 1 站 |
| `5d97eb2` fix: 修复代码审查发现的执行安全问题 | | 第 7、8 站 |

**小提示**：`git diff 0003550` 会把注释翻译和真正的改动混在一起，很难看。建议直接读文件的当前版本，或者用 `git show <提交号>` 一个提交一个提交地看（跳过 `32af03f`）。

## 一、可以跳过的

- **自动生成的**：`lib/core/platform/automation_api.g.dart`、`bridge/AutomationApi.g.kt`。它们的变化全部来自 pigeons 文件，第 2 站看 pigeons 就够了。
- **只改了注释的**：`styles.xml`、`launch_background.xml`、`gradle.properties`、`analysis_options.yaml`、profile 清单、`.gitignore`。
- **文档**：`docs/design.md`、`docs/plan.md`、`CLAUDE.md` 的改动会在第 1 站按需读。

## 二、配置改动（几行，知道为什么就行）

| 文件 | 改了什么 | 为什么 |
| --- | --- | --- |
| [AndroidManifest.xml](android/app/src/main/AndroidManifest.xml) | `INTERNET`（[:4](android/app/src/main/AndroidManifest.xml:4)） | Flutter 模板只在 debug/profile 清单里有它，release 包原来连不上网 |
| | `SET_ALARM`（[:10](android/app/src/main/AndroidManifest.xml:10)） | `set_alarm` 工具要用 |
| | `WRITE_SECURE_SETTINGS`（[:13](android/app/src/main/AndroidManifest.xml:13)） | 自动恢复无障碍要用，只能由你用 adb 授予 |
| | `allowBackup="false"`（[:22](android/app/src/main/AndroidManifest.xml:22)） | 调试日志里有读屏内容，不能随备份离开手机 |
| [debug/AndroidManifest.xml](android/app/src/debug/AndroidManifest.xml) | `DebugScriptEntry` 入口（[:10](android/app/src/debug/AndroidManifest.xml:10)） | adb 下发脚本的专用入口，要求只有 adb 才有的 `DUMP` 权限 |

## 三、阅读顺序

和上一份笔记一样：先看文档和接口，再读不依赖手机的纯 Dart 逻辑（配着测试读），最后读 Android 原生层。

### 第 1 站：先看文档（15 分钟）

[design.md](docs/design.md)：

- **6.1–6.3 节**：主 Agent 和手机子 Agent 的分工、每一步怎么组装请求、什么时候停下。这是第 4 站的说明书。
- **第 16 节**：M1 实测记录。先知道实测发现了哪些问题（越权、兜圈子、锁屏、把凌晨当中午），读代码时就能看懂很多"为什么要这样写"。
- **第 12 节"无障碍自动恢复"那一条**、**第 15 节**（adb 入口改成了 `DebugScriptEntry`）。

### 第 2 站：接口的变化（约 40 行）

[pigeons/automation_api.dart](pigeons/automation_api.dart)

- `ServiceStatus.autoRestoreGranted`（[:33](pigeons/automation_api.dart:33)）：是否已授权自动恢复。
- `Observation.locked`（[:141](pigeons/automation_api.dart:141)）：读屏时顺带带回锁屏状态。
- 三个系统能力：`setAlarm`、`openSettings`、`insertCalendarEvent`（[:243](pigeons/automation_api.dart:243)–[:249](pigeons/automation_api.dart:249)）。
- `onDebugScriptReady`（[:265](pigeons/automation_api.dart:265)）：App 已在运行时通知 Dart 来取脚本。

### 第 3 站：模型层，纯 Dart，配测试读（约 380 行）

1. [chat_types.dart](lib/core/llm/chat_types.dart) 配 [chat_types_test.dart](test/llm/chat_types_test.dart)
   - 消息类型 `ChatMessage`（[:4](lib/core/llm/chat_types.dart:4)）、工具调用 `ToolCall`（[:51](lib/core/llm/chat_types.dart:51)）、工具定义 `ToolSpec`（[:79](lib/core/llm/chat_types.dart:79)）。
   - **`ChatModel` 接口**（[:145](lib/core/llm/chat_types.dart:145)）：Agent 只依赖这个接口，所以测试里能换成假模型。
   - 请求怎么拼 `buildChatRequest`（[:157](lib/core/llm/chat_types.dart:157)），响应怎么拆 `parseChatResponse`（[:170](lib/core/llm/chat_types.dart:170)）。测试里有真实格式的响应样例。
2. [openai_compatible_client.dart](lib/core/llm/openai_compatible_client.dart)：`chat`（[:46](lib/core/llm/openai_compatible_client.dart:46)），以及服务商不支持 `tool_choice: required` 时自动退回（[:68](lib/core/llm/openai_compatible_client.dart:68)）。
3. [model_settings.dart](lib/core/llm/model_settings.dart)：Base URL、Key、模型 ID 存进加密存储（[:25](lib/core/llm/model_settings.dart:25)）。

- **为什么放在这一站**：这部分只是"拼 JSON、发请求、拆 JSON"，不碰手机，测试就是现成的输入输出样例。
- **新概念**：`sealed class` 和 `abstract interface class`（Dart 的类修饰符）、HTTP 请求、工具调用（function calling）。
  - [Dart 类修饰符](https://dart.dev/language/class-modifiers)
  - [dio](https://pub.dev/packages/dio)
  - [flutter_secure_storage](https://pub.dev/packages/flutter_secure_storage)
  - [DeepSeek API 文档](https://api-docs.deepseek.com/)（看 Function Calling 一节）

### 第 4 站：Agent 循环，这一轮的核心（约 790 行，最重要）

先读 [phone_tools.dart](lib/core/agent/phone_tools.dart)：

- 系统提示词 `phoneAgentSystemPrompt`（[:4](lib/core/agent/phone_tools.dart:4)）：每条规则基本都对应设计文档第 16 节里的一个实测问题。
- 工具清单 `phoneTools`（[:49](lib/core/agent/phone_tools.dart:49)）：每个工具就是"名字 + 说明 + 参数的 JSON Schema"。

再读 [phone_agent.dart](lib/core/agent/phone_agent.dart)，建议先跑一遍 [phone_agent_test.dart](test/agent/phone_agent_test.dart)，把每个测试的名字当作一个场景：

1. **主循环 `run`**（[:89](lib/core/agent/phone_agent.dart:89)）：
   - 每一步开头先查锁屏（[:125](lib/core/agent/phone_agent.dart:125)）。这一步由代码强制，不交给模型判断。
   - 组装请求后清空上一轮的提醒（[:151](lib/core/agent/phone_agent.dart:151)），然后请求模型、要求必须调用工具（[:160](lib/core/agent/phone_agent.dart:160)）。
   - 取出第一个工具调用（[:178](lib/core/agent/phone_agent.dart:178)），交给 `_runTool`（[:206](lib/core/agent/phone_agent.dart:206)）。
2. **执行一个工具 `_runTool`**（[:221](lib/core/agent/phone_agent.dart:221)）：
   - 动作签名（[:228](lib/core/agent/phone_agent.dart:228)）用来做两种重复检测：连续 3 次界面没变化（[:290](lib/core/agent/phone_agent.dart:290)），以及在同一个界面上反复做同一件事（[:294](lib/core/agent/phone_agent.dart:294)）。
   - 等悬浮条更新期间可能已经按了停止，所以执行前再查一次（[:233](lib/core/agent/phone_agent.dart:233)）。
3. **每一步发给模型的提示词**：`_buildPrompt`（[:437](lib/core/agent/phone_agent.dart:437)），对照第 1 站设计文档 6.2 节的示意图读。
4. **细节**：`_typeText`（[:320](lib/core/agent/phone_agent.dart:320)）里回车为什么要带上同一个输入框编号；`_perform`（[:428](lib/core/agent/phone_agent.dart:428)）开头的停止检查；`formatAgentTime`（[:554](lib/core/agent/phone_agent.dart:554)）为什么要加"凌晨/上午"。

测试用的两个假替身：[FakeModel](test/agent/phone_agent_test.dart:13)（按顺序给出预先写好的回复）、[FakeHost](test/support/fake_host.dart:6)（假的原生层，可以排好一串屏幕依次返回）。

- **为什么测试这么重要**：Agent 的逻辑全在 Dart 里，有了这两个假替身，不连手机、不花 token 就能验证"兜圈子会不会被抓到""按停止后会不会还发动作"这类行为。
- **新概念**：`Completer` 和 `Future.any`（"可以被打断的等待"就靠它们，见 `_unlessCancelled`）、record 返回值（`(AgentOutcome, String)?`）、带字段的枚举（`AgentOutcome` 的 `label`）。
  - [Completer](https://api.dart.dev/dart-async/Completer-class.html)
  - [Dart records](https://dart.dev/language/records)
  - [Dart 枚举](https://dart.dev/language/enums)

### 第 5 站：接进调试页（约 250 行）

[script.dart](lib/features/debug/script.dart)（新增 `agent` 命令）→ [script_runner.dart](lib/features/debug/script_runner.dart) → [running_script.dart](lib/features/debug/running_script.dart) → [debug_page.dart](lib/features/debug/debug_page.dart) → [model_settings_card.dart](lib/features/debug/model_settings_card.dart)

- **`script_runner.dart`**：
  - `agent` 命令（[:131](lib/features/debug/script_runner.dart:131)）创建 Agent 并运行它。停止请求会转给 Agent（[:35](lib/features/debug/script_runner.dart:35)）。
  - 收到停止请求时先停、再写日志（[:44](lib/features/debug/script_runner.dart:44)）；每条命令执行前再检查一次是否已停止（[:61](lib/features/debug/script_runner.dart:61)）。
- **`running_script.dart`**：只有 16 行。为什么"正在运行"要放在全局而不是页面里，看文件开头的注释。
- **`debug_page.dart`**：`_run`（[:128](lib/features/debug/debug_page.dart:128)）开头怎么防止同时跑两个；`_createAgent`（[:150](lib/features/debug/debug_page.dart:150)）怎么把配置、模型客户端和 Agent 组装起来；`build` 里用 `ref.watch`（[:178](lib/features/debug/debug_page.dart:178)），所以运行状态变了界面会自动刷新。
- **新概念**：Riverpod 的 `ref.watch` 和 `ref.read` 的区别，以及 `Notifier`。
  - [Riverpod](https://riverpod.dev/)

### 第 6 站：原生侧的系统能力（约 90 行）

[SystemActions.kt](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/system/SystemActions.kt) → [AutomationApiImpl.kt](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/bridge/AutomationApiImpl.kt)

- 设置页的对照表 `SETTINGS_PAGES`（[:15](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/system/SystemActions.kt:15)）、设闹钟（[:30](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/system/SystemActions.kt:30)）、新建日程（[:44](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/system/SystemActions.kt:44)）。
- `start`（[:62](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/system/SystemActions.kt:62)）失败只返回 false、绝不抛异常。原因写在注释里：原生层一崩溃，MagicOS 就会关掉无障碍服务。
- `launchContext`（[AutomationApiImpl.kt:87](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/bridge/AutomationApiImpl.kt:87)）：为什么优先用无障碍服务去启动别的页面。
- **新概念**：隐式 Intent，以及系统预定义的常用 Intent（闹钟、日历、设置页）。
  - [常用 Intent](https://developer.android.com/guide/components/intents-common)

### 第 7 站：执行安全，这一轮改得最多（约 150 行改动，难）

[UiTreeCollector.kt](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/UiTreeCollector.kt) → [ActionExecutor.kt](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/ActionExecutor.kt)

- **列表行复用**是这一站的主线：
  - 读屏时把每个元素展示给模型的标签记进快照（[UiTreeCollector.kt:38](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/UiTreeCollector.kt:38)、[:188](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/UiTreeCollector.kt:188)）。
  - 执行前用 `labelOf`（[:54](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/UiTreeCollector.kt:54)）按同一套规则重新算一遍，在 `target`（[ActionExecutor.kt:123](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/ActionExecutor.kt:123)）里先 `refresh()`（[:132](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/ActionExecutor.kt:132)），再比对标签（[:134](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/ActionExecutor.kt:134)）。
  - 为了让两边规则完全一致，`descendantContent`、`textOf` 这几个函数被提到了文件顶层（[:224](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/UiTreeCollector.kt:224) 起），读屏和核对共用一份。
- **锁屏**：读屏时带回 `locked`（[UiTreeCollector.kt:94](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/UiTreeCollector.kt:94)），执行入口一律拒绝（[ActionExecutor.kt:27](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/ActionExecutor.kt:27)）。
- **输入**：`setText`（[:59](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/ActionExecutor.kt:59)）只认指定的输入框或当前焦点，拒绝密码框（[:65](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/ActionExecutor.kt:65)）。对比上一份笔记里的版本，看看删掉了哪两个兜底，以及为什么删了反而更安全。
- **滚动**：指定了元素就不会去滚别的列表（[:84](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/ActionExecutor.kt:84)）。
- **新概念**：`AccessibilityNodeInfo.refresh()` 的含义、`RecyclerView` 的视图复用、Kotlin 的顶层函数和可见性。
  - [refresh()](https://developer.android.com/reference/android/view/accessibility/AccessibilityNodeInfo#refresh())
  - [RecyclerView](https://developer.android.com/develop/ui/views/layout/recyclerview)
  - [Kotlin 可见性修饰符](https://kotlinlang.org/docs/visibility-modifiers.html)

### 第 8 站：保活、恢复和调试入口（约 150 行）

[AccessibilityRestorer.kt](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/system/AccessibilityRestorer.kt) → [AgentAccessibilityService.kt](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/AgentAccessibilityService.kt) → [MainActivity.kt](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/MainActivity.kt) → [AgentForegroundService.kt](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/service/AgentForegroundService.kt)

- **自动恢复**：先读文件开头的注释，再看三处配合：
  - 服务连上时记"想要"、正常解绑时记"不想要"（[AgentAccessibilityService.kt:48](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/AgentAccessibilityService.kt:48)、[:64](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/AgentAccessibilityService.kt:64)）。
  - 打开 App 时恢复（[MainActivity.kt:22](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/MainActivity.kt:22) → [restoreIfNeeded](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/system/AccessibilityRestorer.kt:47)）。
  - 为什么被强行停止时记录还是"想要"：因为进程是直接被杀的，收不到任何回调。
- **调试入口**：`captureDebugScript`（[MainActivity.kt:49](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/MainActivity.kt:49)）只认从 `DebugScriptEntry` 来的 intent（[:52](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/MainActivity.kt:52)），配合第二部分 debug 清单里的入口一起看。
- **前台服务的停止**：`stop`（[AgentForegroundService.kt:43](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/service/AgentForegroundService.kt:43)）上面的长注释，和 `stopSelfResult(startId)`（[:67](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/service/AgentForegroundService.kt:67)）为什么要带上 `startId`。
- **新概念**：权限的保护级别（为什么 `DUMP`、`WRITE_SECURE_SETTINGS` 普通 App 拿不到）、`activity-alias`、`Settings.Secure`、`stopSelfResult`。
  - [权限的 protectionLevel](https://developer.android.com/guide/topics/manifest/permission-element)
  - [activity-alias](https://developer.android.com/guide/topics/manifest/activity-alias-element)
  - [Service.stopSelfResult](https://developer.android.com/reference/android/app/Service#stopSelfResult(int))

### 第 9 站（可选）：零碎改动

- [screen_formatter.dart:21](lib/core/agent/screen_formatter.dart:21)：锁屏时在读屏文本开头标出来。
- [script_runner_test.dart](test/script_runner_test.dart)：停止和清理的两个测试，用的也是 `FakeHost`。
- 设计文档 5.2 节末尾的"实测"：B 站和相册的读屏效果。

## 最后：跟一个任务走完全程

全部读完后，用 `agent 打开深色模式` 这条命令把文件串起来：

1. **adb 下发**：debug 清单里的 `DebugScriptEntry`（[:10](android/app/src/debug/AndroidManifest.xml:10)）→ [MainActivity.kt:49](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/MainActivity.kt:49) `captureDebugScript` → [AutomationBridge.kt:46](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/bridge/AutomationBridge.kt:46) 通知 Dart → [app.dart:38](lib/app/app.dart:38) `_takeDebugScript` → [debug_page.dart:69](lib/features/debug/debug_page.dart:69) 收到脚本 → [:128](lib/features/debug/debug_page.dart:128) `_run`
2. **创建 Agent**：[script_runner.dart:131](lib/features/debug/script_runner.dart:131) 匹配到 `agent` → [debug_page.dart:150](lib/features/debug/debug_page.dart:150) `_createAgent` 读配置、建模型客户端 → [phone_agent.dart:89](lib/core/agent/phone_agent.dart:89) `run`
3. **每一步先读屏**：[phone_agent.dart:494](lib/core/agent/phone_agent.dart:494) `_observe` → [AutomationApiImpl.kt:43](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/bridge/AutomationApiImpl.kt:43) → [UiTreeCollector.kt:65](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/UiTreeCollector.kt:65) `collect`（顺带记下标签和锁屏状态）→ 回到 Dart，[phone_agent.dart:125](lib/core/agent/phone_agent.dart:125) 查锁屏
4. **问模型**：[phone_agent.dart:437](lib/core/agent/phone_agent.dart:437) `_buildPrompt` → [openai_compatible_client.dart:46](lib/core/llm/openai_compatible_client.dart:46) `chat` → [chat_types.dart:157](lib/core/llm/chat_types.dart:157) 拼请求 → [:170](lib/core/llm/chat_types.dart:170) 拆响应，得到工具调用 `open_settings`
5. **第一步，系统能力**：[phone_agent.dart:221](lib/core/agent/phone_agent.dart:221) `_runTool` → [:267](lib/core/agent/phone_agent.dart:267) `open_settings` → [AutomationApiImpl.kt:76](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/bridge/AutomationApiImpl.kt:76) → [SystemActions.kt:39](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/system/SystemActions.kt:39) 打开"显示和亮度"
6. **第二步，点击"深色"**：[phone_agent.dart:306](lib/core/agent/phone_agent.dart:306) `_elementAction` → [:428](lib/core/agent/phone_agent.dart:428) `_perform` → [AutomationApiImpl.kt:48](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/bridge/AutomationApiImpl.kt:48) → [ActionExecutor.kt:24](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/ActionExecutor.kt:24) 查锁屏 → [:45](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/ActionExecutor.kt:45) `tap` → [:123](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/ActionExecutor.kt:123) `target` 刷新节点、核对标签 → `ACTION_CLICK`
7. **每一步之后**：[phone_agent.dart:500](lib/core/agent/phone_agent.dart:500) 等界面稳定、重新读屏 → 写进历史、做重复检测（[:290](lib/core/agent/phone_agent.dart:290)、[:294](lib/core/agent/phone_agent.dart:294)）→ 模型确认开关已打开后调用 `finish` → [:95](lib/core/agent/phone_agent.dart:95) `end` 打印"◆ 任务结束"

读的时候可以开着手机：调试页的"任务"框里输入"打开深色模式"跑一遍，再用 `adb shell run-as io.github.qiuwenzheng.andrent cat app_flutter/debug.log` 看日志，每一步的观察、模型耗时、工具调用都在里面，可以和上面的路线逐行对照。
