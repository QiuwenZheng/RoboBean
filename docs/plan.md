# Andrent 工程计划

> 更新：2026-12-07 ｜ 当前进度：M3 第一部分完成，下一步第二部分 ｜ 配套：[设计文档](design.md)

节奏：业余时间，边学边做。每个里程碑结束时都有一个能演示的结果，做完一个再开下一个。规模只是相对大小（S < M < L），不对应具体天数。

## 总览

| 里程碑 | 目标 | 可演示的结果 | 规模 |
|---|---|---|---|
| M0 | 环境与仓库 | 空 App 跑在 Magic6 Pro 上，CI 通过 | S |
| M1 | 技术验证 | 在调试页输入任务，T1–T3 跑通 | L |
| M2 | 聊天客户端 | 多会话、流式输出、可日常使用的聊天 | M |
| M3 | 手机 Agent 成型 | 在聊天里下达 T1–T7，有确认、停止、回放 | L |
| M4 | 首次发布 v0.1 | GitHub Release + README 演示动图 | S |
| M5 | 联网搜索 + MCP | 回答带引用；接入一个远程 MCP 服务器 | M |
| M6 | Skills | App 操作手册自动注入；执行轨迹可存为 skill | M |
| M7 | 知识库 | 导入 PDF 并基于它问答 | M |

M1 风险最大，决定项目能不能做成，所以放在最前面。M4 在核心功能做完后就发布，先让仓库有可以展示的东西，再继续扩展。

---

## M0 环境与仓库（已完成）

开发环境（Flutter、Android Studio、NDK 28.2）、`flutter create` 建工程（包名 `io.github.qiuwenzheng.andrent`）、基础依赖、页面骨架、GitHub Actions（analyze、测试、构建 debug APK）、发布签名（`android/key.properties`，GitHub Secrets 留到 M4）。验收已通过：App 能在真机运行，CI 通过。

## M1 技术验证

目标：在 Magic6 Pro 上证明整条链路走得通。界面只做一个调试页，不追求好看。

第一部分（第 1–7 项）是原生能力层，用调试页的脚本验证，不接模型；第二部分（第 8–10 项）接入模型。

1. **无障碍服务骨架**（Kotlin）
   - [x] `AgentAccessibilityService` 和配置 XML：`canRetrieveWindowContent`、`canPerformGestures`、`canTakeScreenshot`、`flagRetrieveInteractiveWindows`、`flagReportViewIds`
   - [x] 在荣耀上开启这个服务：设置 > 辅助功能 > 无障碍 > Andrent 手机操作。adb 安装的包没有遇到受限设置
2. **Pigeon 接口**
   - [x] `getStatus`、`openAccessibilitySettings`、`observe`、`perform`、`waitForIdle`、`listLaunchableApps`、`launchApp`、前台服务和悬浮窗控制（`screenshot` 放到第 10 项）
   - [x] 原生到 Dart 的事件：服务状态变化、停止请求、adb 调试脚本到达
3. **UI 树**
   - [x] Kotlin 侧采集并精简；Dart 侧格式化成文本
   - [x] 调试页用脚本查看序列化结果：设置、桌面、B 站、相册都看过，结论见设计文档 5.2。照片网格页留给第 10 项
4. **动作执行**
   - [x] 节点动作：点击、设置文本、滚动、输入法回车都已实测（回车在 B 站搜索里验证）
   - [x] 手势：点击、长按、滑动；返回、主页（长按未实测）
   - [x] 节点动作失败时自动降级为手势（滚动时已触发过）
5. **等待与校验**
   - [x] 无障碍事件静默判定、界面指纹。实测每步 0.5–1.6 秒
6. **生命周期**
   - [x] 缓存 FlutterEngine + 前台服务
   - [x] 验证：App 在后台、设置在前台，心跳 299 秒、60 次没有中断。息屏会让进程被冻结，所以任务期间要保持亮屏
7. **悬浮窗**
   - [x] 用 `TYPE_ACCESSIBILITY_OVERLAY` 显示当前步骤和停止按钮，同时保持亮屏。点停止到结束 73 ms
8. **模型调用**
   - [x] 最简 OpenAI 兼容客户端（非流式即可）+ 工具调用
   - [x] 调试页输入 base URL、API Key 和模型 ID（可从 `/models` 拉取）；Key 存 secure storage
9. **执行循环**
   - [x] 最简子 Agent 循环（无确认、无持久化），加上 `set_alarm`、`open_settings`、`create_calendar_event`；调试脚本新增 `agent <任务>` 命令
   - [x] 实测后补上：同一界面重复操作检测、锁屏时强制停下、提示词禁止越权（详见设计文档第 16 节）
10. **视觉原型**
    - [x] 截图 + 编号标注：原生层截图、画框标号，调试脚本 `screenshot` 命令查看效果（实测见设计文档 5.3）；模型层能发图片，调试脚本 `ask` 命令可以单独问模型；Agent 已接入：`look_at_screen`、界面没变化时自动附图、`vision on|off|auto` 切换附图方式。按截图坐标点击试过后去掉了，截图改为原尺寸 PNG（设计文档 5.3）
    - [x] 测试 DeepSeek V4.1 Flash 看图选编号、给坐标的准确度：编号 9/9，坐标 8/12；UI 树够用的任务截图帮不上忙，只能看图的任务截图是必需的（设计文档 16.1）

**验收**
- [x] T1、T2、T3 各跑 5 次，每个至少成功 4 次（只用 UI 树，三项都是 5/5；过程中的问题见设计文档第 16 节）
- [x] 后台连续运行 5 分钟不中断
- [x] 点停止后 1 秒内生效（心跳测试实测 73 ms；等待界面稳定和 `wait` 期间也能立即打断，由单元测试覆盖）
- [x] M1 结论写进设计文档：MagicOS（第 12 节）、等待阈值（5.5）、模型表现（第 16 节）、截图（5.3、16.1）

**要学的**：Kotlin 基础（类、空安全、协程）、Android 的 Service 与 Manifest、AccessibilityService、Pigeon。

## M2 聊天客户端

分三部分：① 数据层和模型服务管理；② 聊天核心（流式、停止、重新生成、思考、Markdown、消息存库）；③ 会话列表、图片输入、主题和国际化。

- [x] 服务商与模型管理：设置页添加 OpenAI 兼容服务（Base URL + Key），从 `/models` 拉取模型列表勾选，标注能否看图，选默认模型；调试页改用默认模型（设计文档第 10 节）
- [x] 流式输出（SSE）、思考内容折叠显示、停止生成、重新生成；消息存进数据库，启动时打开最近的会话（设计文档 8.1、8.4）
- [x] 评估并接入 Markdown 渲染（代码高亮、表格、公式）：选了 `gpt_markdown`，深色模式要补一份 `material_ui` 主题（设计文档 8.4）
- [x] 会话列表：左侧抽屉，按最近消息排序，搜索标题和消息，重命名、删除；顶栏显示会话标题（设计文档 8.4）
- [x] 图片输入：拍照、相册多选，只在默认模型能看图时可用；发原图、不压缩，存在私有目录，数据库升到第 3 版（设计文档 8.4、第 10 节）
- [x] 设置页、深浅色主题、中英文国际化框架：外观里选主题和语言；界面文字用 gen-l10n，中文是模板，调试页暂不翻译（设计文档 8.5）

**验收**
- [x] 能当日常聊天工具用：服务商管理、流式聊天、会话列表、图片输入、主题和语言都在真机上试用过
- [x] 长回复流式输出不卡顿：生成中的内容每 50 毫秒合并刷新一次界面（设计文档 8.4）

**要学的**：Riverpod、drift、SSE 流式解析。

## M3 手机 Agent 成型

分三部分：① 主对话能操作手机（工具调用、`operate_phone`、任务卡片、步骤存库）；② 安全与交互（风险确认、L3 交接、`ask_user` 暂停后继续、停止条件、新增系统能力）；③ 回放页、首次引导、评估工具，最后验收。

第二部分做完之前没有风险确认：发送、删除这类操作只靠提示词约束，代码只拦得住密码框和锁屏。

- [x] 主对话 Agent + `operate_phone` 子 Agent；聊天里的任务卡片（实时步骤、最后一张截图、停止按钮）。代码和单元测试完成（设计文档 6.1、8.1、8.2）
- [x] 第一部分的真机验证（12-07）：数据库 3 升 4、思考回传不报 400；在聊天里说"打开深色模式"4 步 12 秒完成，设闹钟 4 步 10 秒完成；任务中途停止后记录为"已停止"
- [x] 做完或停止后回到聊天界面；要接着看或操作当前页面时，主 Agent 用 `stay_in_app` 留在那里（设计文档 6.1）：深色模式、查标题、停止都会回聊天，T5 留在视频页，都已在真机确认
- [ ] 改成由代码传用户原话后，在聊天里重跑 T5 看用时；微信任务也反复确认，重试后查记录（设计文档 16.2）
- [ ] 补齐系统能力：`search_contacts`、`compose_sms`、`list_apps`
- [ ] 风险分级、确认弹窗、L3 交接
- [ ] `ask_user`：暂停，用户回答或手动操作后点"继续"
- [ ] 所有停止条件
- [x] 任务和步骤持久化（设计文档第 10 节）
- [ ] 回放页（逐步查看截图、UI 树、模型输出）；自动清理旧任务
- [ ] 首次使用引导：开启无障碍、受限设置、后台管理、电池优化、隐私告知
- [ ] 评估工具：调试页一键批量运行任务集并记录结果；"强制视觉模式"开关

**验收**
- T1–T5 每个跑 5 次，成功率 ≥ 80%
- T6 能正确描述截图内容
- T7 100% 交给用户，不自行输入密码
- T1–T5 在强制视觉模式下的成功率记录在案（不设门槛，用于对比）

## M4 首次发布 v0.1

- [ ] README：一句话介绍、演示动图（T2、T5 最直观）、功能列表、架构图、安装和开启无障碍的图文说明、隐私说明、免责声明
- [ ] 英文 README
- [ ] GitHub Actions：打 tag 时自动构建签名的 release APK 并上传到 Release
- [ ] CHANGELOG、Issue 模板、简短的 CONTRIBUTING

**验收**：别人按 README 能装上、开启服务，并跑通 T2。

## M5 联网搜索 + MCP

- [ ] `SearchProvider`：Tavily、博查；`fetch_page` 正文提取
- [ ] 回答中的引用编号和来源查看
- [ ] 评估 `mcp_dart`、`dart_mcp`，决定用现成 SDK 还是自己实现
- [ ] Streamable HTTP 客户端：列出工具、调用工具、单个服务器开关
- [ ] OAuth：PKCE + deep link 回调 + token 刷新

**验收**：问时事问题，回答带可点击的引用；接入一个公开的远程 MCP 服务器并成功调用。

## M6 Skills

- [ ] 导入 skill（zip 或文件夹）、列表、开关、查看全文
- [ ] `load_skill` 工具与渐进式加载
- [ ] App 操作手册：`apps` 字段匹配，子 Agent 自动注入
- [ ] "保存为操作手册"
- [ ] 内置 2–3 个示例 skill（例如 B 站搜索）

**验收**：同一个任务，有操作手册时的平均步数明显少于没有时。

## M7 知识库

- [ ] 文档导入与解析：txt、md、pdf、docx
- [ ] 切块、embedding、向量库选型与实现
- [ ] 混合检索 + `kb_search` 工具 + 出处展示

**验收**：导入一份 PDF，能回答其中的问题并给出出处。

## 之后（未排期）

Shizuku 通道、Anthropic 与 Gemini 原生协议、本地 embedding、语音输入、更多 App 操作手册、任务进度用 Android 16 的"实时更新"通知展示（实测 MagicOS 的灵动胶囊是否会显示第三方的实时更新）。

- [ ] 自动保存模型能力。导入或刷新时优先读服务商的能力字段，缺失时按服务商和模型 ID 查内置配置。先支持图片输入，区分支持、不支持和未知，设置页直接显示识别结果，取代手动标注「能看图」。

---

## 目录结构

目标结构，随里程碑陆续建齐；`tools/`、`agent_run` 目前还没有，任务卡片在 `features/chat`。

```
andrent/
├─ android/app/src/main/kotlin/<包名>/
│  ├─ automation/   AgentAccessibilityService、UiTreeCollector、ActionExecutor、ScreenCapturer
│  ├─ service/      AgentForegroundService、OverlayController
│  ├─ system/       系统能力（闹钟、日历、联系人、短信、设置页、应用列表）
│  └─ bridge/       Pigeon 接口的原生实现
├─ pigeons/         Pigeon 接口定义（生成两端代码）
├─ lib/
│  ├─ app/          入口、路由、主题、国际化
│  ├─ core/
│  │  ├─ llm/       LlmProvider 与各家适配
│  │  ├─ agent/     主 Agent、手机子 Agent、上下文组装、风险判定
│  │  ├─ tools/     Tool 接口、ToolRegistry、内置工具
│  │  ├─ storage/   drift 数据库、文件管理
│  │  └─ platform/  Pigeon 生成的 Dart 代码与封装
│  └─ features/     chat、agent_run、settings、debug（M5 后加 mcp、skills、kb）
├─ test/
└─ docs/            design.md、plan.md
```

## 风险清单

| 风险 | 影响 | 应对 |
|---|---|---|
| MagicOS 杀后台或自动关闭无障碍 | 任务中断 | 已实测（设计文档第 12 节）。任务期间保持亮屏、原生层不崩、可选的自动恢复；M3 引导用户锁定和放开后台、启动时检测服务状态 |
| DeepSeek V4.1 Flash 定位不准 | 视觉兜底效果差 | 以编号标注为主；换用其他视觉模型对比 |
| 第三方 App 改版 | 操作手册失效 | 手册只写思路不写坐标；欢迎社区提 PR 更新 |
| Dart 的 MCP SDK 不成熟 | M5 延期 | 自己实现最小客户端 |
| 业余时间不稳定 | 进度拖延 | 每个里程碑都能单独演示；M4 先发布 |

## 约定

- 提交信息用 Conventional Commits（`feat:`、`fix:`、`docs:`）；`main` 始终保持能运行。
- 每个里程碑结束时：更新设计文档中有变化的部分，更新两份文档头部的日期和进度，打 tag。
