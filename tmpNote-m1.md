仓库里的文件按来源分成四类。我手写的代码大约 2,260 行：Kotlin 约 970 行、Dart 约 870 行、Pigeon 接口定义 243 行、测试 176 行。自动生成的代码大约 3,200 行，其中大部分不需要读。

## 一、自动生成的（不用读，也不要手改）

| 文件                                                 | 由谁生成         | 说明                                                         |
| ---------------------------------------------------- | ---------------- | ------------------------------------------------------------ |
| `lib/core/platform/automation_api.g.dart`（1129 行） | Pigeon           | 由 `pigeons/automation_api.dart` 生成。要改接口，就改 pigeons 文件，再运行 `dart run pigeon ...` 重新生成 |
| `bridge/AutomationApi.g.kt`（1142 行）               | Pigeon           | 同上，是 Kotlin 那一半                                       |
| `pubspec.lock`                                       | pub              | 依赖的精确版本锁                                             |
| `devtools_options.yaml`                              | Flutter DevTools | 工具配置                                                     |
| `.metadata`                                          | `flutter create` | 工程元数据                                                   |
| `LICENSE`                                            | GitHub 模板      | Apache-2.0 协议原文                                          |

另外还有一些不在 git 里的生成物：`GeneratedPluginRegistrant.java`（插件注册）、`.dart_tool/`、`build/`、`android/local.properties`。

## 二、`flutter create` 模板，原样没动（知道作用就行）

- **Gradle 构建脚本**：`android/build.gradle.kts`、`android/settings.gradle.kts`、`android/gradle.properties`、`gradle-wrapper.properties`
- **debug/profile 清单**：`android/app/src/debug/AndroidManifest.xml`、`android/app/src/profile/AndroidManifest.xml`。只是给调试版本加网络权限
- **启动画面、主题和图标**：`res/drawable*/launch_background.xml`、`res/values*/styles.xml`、`res/mipmap-*/ic_launcher.png`
- **lint 和 git 配置**：`analysis_options.yaml`、`.gitignore`、`android/.gitignore`

`CLAUDE.md` 是 11-08 提交的项目协作说明，不算代码。

## 三、在模板基础上改过的（只看改动部分）

| 文件                                                         | 我改了什么                                                   |
| ------------------------------------------------------------ | ------------------------------------------------------------ |
| [android/app/build.gradle.kts](android/app/build.gradle.kts) | 包名、`minSdk = 30`、读取 `key.properties` 的签名配置（[:39](android/app/build.gradle.kts:39)）、协程依赖（[:69](android/app/build.gradle.kts:69)） |
| [AndroidManifest.xml](android/app/src/main/AndroidManifest.xml) | 权限声明、无障碍服务（[:34](android/app/src/main/AndroidManifest.xml:34)）、前台服务（[:47](android/app/src/main/AndroidManifest.xml:47)）、`<queries>`（[:67](android/app/src/main/AndroidManifest.xml:67)） |
| `MainActivity.kt`、`pubspec.yaml`、`lib/main.dart`、`test/widget_test.dart`、`README.md` | 模板只留了个壳，现在的内容基本都是我写的                     |

## 四、我写的代码：阅读顺序

整体思路是先看全局，再看两端之间的接口；先读不依赖手机的纯 Dart 逻辑，最后读 Android 原生层。

### 第 1 站：先看两节文档（10 分钟）

[design.md](docs/design.md) 的第 3 节（架构图）、5.1 节（感知和执行的降级流程图）、第 15 节（调试脚本）。
 **为什么先看**：先知道每个文件在整体里负责哪一块，读代码时才不会迷路。

### 第 2 站：Dart 入口和页面骨架（约 120 行）

[main.dart](lib/main.dart) → [app.dart](lib/app/app.dart) → [router.dart](lib/app/router.dart) → [chat_page.dart](lib/features/chat/chat_page.dart)

- 看 App 是怎么启动、怎么在页面之间跳转的。
- `app.dart` 里的 `_takeDebugScript`（[:38](lib/app/app.dart:38)）先跳过，第 5 站再回来看。
- **新概念**：Widget、`runApp`、`ProviderScope`、路由。
  - [Flutter 入门](https://docs.flutter.dev/get-started/fundamentals)
  - [go_router](https://pub.dev/packages/go_router)

### 第 3 站：Dart 和原生之间的"合同"（243 行，最重要）

[pigeons/automation_api.dart](pigeons/automation_api.dart)

- **Dart 能请原生做什么**：`@HostApi`（[:194](pigeons/automation_api.dart:194)）。
- **原生能通知 Dart 什么**：`@FlutterApi`（[:234](pigeons/automation_api.dart:234)）。
- **两边传递的数据**：`UiElement`（[:48](pigeons/automation_api.dart:48)）、`Observation`（[:111](pigeons/automation_api.dart:111)）、`ActionRequest`（[:149](pigeons/automation_api.dart:149)）。
- 读完后打开两个 `.g` 文件，搜一下 `perform` 扫一眼就够了。只需要明白：生成的代码替你做了数据打包，以及消息在通道上的收发。
- **为什么用 Pigeon**：Flutter 和 Android 原生之间靠"平台通道"传消息。手写的话两边都要自己拼字段，很容易对不上；Pigeon 根据一份定义同时生成两端代码，类型由编译器检查。
  - [平台通道](https://docs.flutter.dev/platform-integration/platform-channels)
  - [Pigeon](https://pub.dev/packages/pigeon)

### 第 4 站：纯 Dart 逻辑，对照测试一起读（约 360 行）

1. [screen_formatter.dart](lib/core/agent/screen_formatter.dart) 配 [screen_formatter_test.dart](test/screen_formatter_test.dart)：把元素列表变成模型要读的文本。
2. [script.dart](lib/features/debug/script.dart) 配 [script_test.dart](test/script_test.dart)：解析调试脚本。

- **为什么放在这一站**：这部分完全不依赖手机，测试就是现成的输入输出样例。你可以改一改测试再跑 `flutter test`，验证自己理解得对不对。
- **新概念**：Dart 的 `switch` 模式匹配和 record（比如 `(direction, target)`）。
  - [Dart patterns](https://dart.dev/language/patterns)
  - [Flutter 测试](https://docs.flutter.dev/testing/overview)

### 第 5 站：Dart 侧怎么驱动手机（约 550 行）

[automation.dart](lib/core/platform/automation.dart) → [pending_script.dart](lib/features/debug/pending_script.dart) → **[script_runner.dart](lib/features/debug/script_runner.dart)** → [debug_page.dart](lib/features/debug/debug_page.dart) → 回头看 `app.dart` 的 `_takeDebugScript`

- **重点是 `script_runner.dart`**：`_act`（[:112](lib/features/debug/script_runner.dart:112)）→ `_settleAndObserve`（[:120](lib/features/debug/script_runner.dart:120)）。执行动作、等界面稳定、重新读屏、判断界面有没有变化，这就是以后 Agent 每一步的雏形。
- **`debug_page.dart` 的看点**是界面状态和生命周期：
  - 为什么在 `initState` 里把 `Automation` 存进字段，而不是每次用 `ref`。
  - 为什么用 `Future.microtask` 推迟处理脚本。
  - 这两处都是在真机上踩坑后改的，注释里写了原因。
- **新概念**：`Future`、`async`、`Stream`，Riverpod 的 Provider 和 Notifier，StatefulWidget 的生命周期。
  - [Dart 异步编程](https://dart.dev/libraries/async/async-await)
  - [Riverpod](https://riverpod.dev/)

### 第 6 站：Android 入口和桥（约 190 行）

`AndroidManifest.xml` 的改动部分 → [MainActivity.kt](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/MainActivity.kt) → [AutomationBridge.kt](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/bridge/AutomationBridge.kt) → [AutomationApiImpl.kt](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/bridge/AutomationApiImpl.kt)

- **`AutomationBridge.obtainEngine`**（[:23](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/bridge/AutomationBridge.kt:23)）：解释了为什么 Activity 被系统回收后，任务还能继续跑。
- **`AutomationApiImpl`**：把它和第 3 站的接口逐个方法对照着读。
- **新概念**：Manifest、Activity、FlutterEngine 缓存，Kotlin 的 `object`、`suspend` 和 `withContext`。
  - [Manifest 概览](https://developer.android.com/guide/topics/manifest/manifest-intro)
  - [缓存 FlutterEngine](https://docs.flutter.dev/add-to-app/android/add-flutter-screen)
  - [Kotlin 协程基础](https://kotlinlang.org/docs/coroutines-basics.html)

### 第 7 站：无障碍核心（约 550 行，最难）

[accessibility_service_config.xml](android/app/src/main/res/xml/accessibility_service_config.xml) → [AgentAccessibilityService.kt](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/AgentAccessibilityService.kt) → [UiTreeCollector.kt](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/UiTreeCollector.kt) → [ActionExecutor.kt](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/ActionExecutor.kt)

- **`UiTreeCollector`**：`walk`（[:83](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/UiTreeCollector.kt:83)）里的剪枝规则，对照设计文档 5.2 节读。
- **`ActionExecutor`**：`tap`（[:44](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/ActionExecutor.kt:44)）体现了"先做节点动作，失败再用手势兜底"。
- **新概念**：AccessibilityService、AccessibilityNodeInfo、手势。
  - [无障碍服务指南](https://developer.android.com/guide/topics/ui/accessibility/service)
  - [AccessibilityNodeInfo](https://developer.android.com/reference/android/view/accessibility/AccessibilityNodeInfo)

### 第 8 站：外围服务（约 250 行）

[OverlayController.kt](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/service/OverlayController.kt) → [AgentForegroundService.kt](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/service/AgentForegroundService.kt) → [AppLauncher.kt](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/system/AppLauncher.kt) → `res/values*/strings.xml`

- **`OverlayController`**：为什么不需要悬浮窗权限，以及怎么让屏幕保持常亮。
- **`AgentForegroundService`**：读 `stop()` 上面的注释。它记录了那次崩溃的原因，这是这个项目里最值得记住的 Android 坑之一。
- **新概念**：前台服务。
  - [前台服务](https://developer.android.com/develop/background-work/services/fgs)

### 第 9 站（可选）：构建配置

`pubspec.yaml`、`build.gradle.kts` 的改动部分、[ci.yml](.github/workflows/ci.yml)。

## 最后：跟一条命令走完全程

全部读完后，用 `tap 显示和亮度` 这一条命令把所有文件串起来，按顺序跳着看：

1. **解析并开始执行**：[debug_page.dart:112](lib/features/debug/debug_page.dart:112) `_run` → [script.dart:83](lib/features/debug/script.dart:83) `parseScript` → [script_runner.dart:30](lib/features/debug/script_runner.dart:30) `run`
2. **找元素、发请求**：[script_runner.dart:73](lib/features/debug/script_runner.dart:73) 匹配到 tap → [:140](lib/features/debug/script_runner.dart:140) `_resolveElement` 按文字找到元素编号 → [:112](lib/features/debug/script_runner.dart:112) `_act` 调用 `perform`
3. **经过 Pigeon 生成的通道**，进入 [AutomationApiImpl.kt:45](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/bridge/AutomationApiImpl.kt:45)，在这里切换到工作线程
4. **执行点击**：[ActionExecutor.kt:44](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/ActionExecutor.kt:44) `tap` → [:126](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/ActionExecutor.kt:126) `target` 从上一次读屏的快照里取出节点 → 先尝试 `ACTION_CLICK`，失败就交给 [AgentAccessibilityService.kt:83](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/AgentAccessibilityService.kt:83) 做手势
5. **回到 Dart，等待并重新读屏**：[script_runner.dart:120](lib/features/debug/script_runner.dart:120)
   - **等界面稳定**：[AgentAccessibilityService.kt:71](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/AgentAccessibilityService.kt:71) `waitForIdle`，用的是 [:50](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/AgentAccessibilityService.kt:50) 处记录的事件时间
   - **重新读屏**：[UiTreeCollector.kt:42](android/app/src/main/kotlin/io/github/qiuwenzheng/andrent/automation/UiTreeCollector.kt:42) `collect`
   - **转成文本**：[screen_formatter.dart:19](lib/core/agent/screen_formatter.dart:19) `formatObservation`

读的时候可以用 Android Studio 打开项目，按住 Ctrl 点函数名跳到定义。也可以在手机的调试页里跑一个短脚本，再对照日志看每一步做了什么。







对于这个项目，我需要了解多少？我该如何系统或快速地到哪看哪部分的官方文档

我现在缺的这点知识，会影响这次怎么写、怎么验证吗？这个知识，能帮我推进 Andrent 的下一步吗？

哪些是项目的固定写法，哪些是官方自带的类或方法或变量，哪些是项目自己定义或命名的东西
