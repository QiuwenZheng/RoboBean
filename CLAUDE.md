# 机手包豆（RoboBean）

Flutter + Kotlin 的 Android Agent 客户端：在聊天里用一句话让 AI 操作手机。设计见 [docs/design.md](docs/design.md)，进度和下一步见 [docs/plan.md](docs/plan.md)（打勾的项就是做完的）。

## 和用户协作

- 用中文回复。用户在边做边学 Flutter、Kotlin 和 Android，解释时讲清楚"为什么"，涉及新概念时给出对应的官方文档位置。
- 在真机上验证出的新结论（尤其是 MagicOS 的行为）要写回设计文档或工程计划。
- 文档、界面文字和代码注释都用中文。Android 原生界面的字符串放 `values` / `values-zh`；Flutter 界面的文字写在 `lib/l10n` 的 ARB 文件里，中文 `app_zh.arb` 是模板，同时补上英文（设计文档 8.5）；调试页暂不翻译。
- 用户偏好精简的代码：能删掉的兜底就删，不为不太可能发生的情况加防御代码。
- 客户端不缩放、不压缩图片：Agent 截图发原尺寸 PNG，聊天图片发原图（设计文档 5.3、8.4）。要开例外先问用户。
- 改动做完、检查通过后，自己提交并推送到 `main`，不用等用户提醒。提交时带上工作区里的全部改动，不管是谁改的（包括 `note/` 里的笔记）；互不相关的改动分成几个提交；含密钥的文件不提交。

## 真机注意事项

测试机是荣耀 Magic6 Pro（MagicOS 11，Android 17），详情见设计文档第 2、12、15 节。

- **不要 `am force-stop`，不要卸载**：都会让系统关掉无障碍服务，卸载还会丢掉自动恢复要的授权。更新只用 `adb install -r`，装完用 `adb shell am start -n io.github.qiuwenzheng.robobean/.MainActivity` 打开一次 App：覆盖安装有时也会关掉服务，App 打开时会自动恢复（设计文档第 12 节）。原生层崩溃同样会关掉服务。MagicOS 在任务管理器里上滑清理、以及系统后台管理自动清理，也都是强行停止；用户说服务"又关了"时，先用 `adb shell dumpsys activity exit-info io.github.qiuwenzheng.robobean` 看退出原因。
- **日志**：logcat 会过滤掉 E 级以下的日志，读调试页的日志文件：`adb shell run-as io.github.qiuwenzheng.robobean cat app_flutter/debug.log`。
- **adb 下发调试脚本**：入口是 `.DebugScriptEntry`（发给 `.MainActivity` 会被忽略），必须带 `--activity-single-top`，写法见设计文档第 15 节。
- **跑任务前手机要亮屏、解锁**：息屏后进程会被冻结（任务期间悬浮条会保持亮屏）。需要用户在手机上操作的事（开启服务、解锁、授权）先问用户。不要用 `adb shell input` 点界面、打字：测试机同时是日常用机，曾误输入到聊天软件里（设计文档第 15 节）。
- 手机可能是通过无线调试连接的，地址会变，先用 `adb devices` 确认。

## 环境

Flutter 3.47.9（与 CI 一致）、NDK 28.2.13676358、minSdk 30。发布签名读 `android/key.properties`（不进 git），没有这个文件时 release 构建会退回 debug 签名。
