# Andrent

Flutter + Kotlin 的 Android Agent 客户端：在聊天里用一句话让 AI 操作手机。设计见 [docs/design.md](docs/design.md)，进度和下一步见 [docs/plan.md](docs/plan.md)（打勾的项就是做完的）。

## 和用户协作

- 用中文回复。用户在边做边学 Flutter、Kotlin 和 Android，解释时讲清楚"为什么"，涉及新概念时给出对应的官方文档位置。
- 只在用户要求时提交。提交信息用 Conventional Commits（`feat:`、`fix:`、`docs:`）；`main` 始终保持能运行。
- 在真机上验证出的新结论（尤其是 MagicOS 的行为）要写回设计文档或工程计划。
- 文档、界面文字和代码注释都用中文。Android 原生界面的字符串放 `values` / `values-zh`；Flutter 界面的国际化 M2 再做，目前直接写在代码里。
- 用户偏好精简的代码：能删掉的兜底就删，不为不太可能发生的情况加防御代码。

## 常用命令

```bash
flutter analyze
flutter test
dart run pigeon --input pigeons/automation_api.dart   # 改了 pigeons/ 之后重新生成，不要手改 *.g.dart / *.g.kt
flutter build apk --debug
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

## 真机注意事项

测试机是荣耀 Magic6 Pro（MagicOS 10，Android 16），详情见设计文档第 2、12、15 节。

- **不要 `am force-stop`，不要卸载**：都会让系统关掉无障碍服务，用户要到设置里重新手动打开。更新只用 `adb install -r`，服务会在几秒到几十秒后自动重连。原生层崩溃同样会关掉服务。MagicOS 在任务管理器里上滑清理、以及系统后台管理自动清理，也都是强行停止；用户说服务"又关了"时，先用 `adb shell dumpsys activity exit-info io.github.qiuwenzheng.andrent` 看退出原因。
- **日志**：logcat 会过滤掉 E 级以下的日志，读调试页的日志文件：`adb shell run-as io.github.qiuwenzheng.andrent cat app_flutter/debug.log`。
- **adb 下发调试脚本**：入口是 `.DebugScriptEntry`（发给 `.MainActivity` 会被忽略），必须带 `--activity-single-top`，写法见设计文档第 15 节。
- **跑 agent 任务会真实修改手机**（闹钟、日程、设置），也会花用户的模型额度，批量跑之前先问用户。
- **跑任务前手机要亮屏、解锁**：息屏后进程会被冻结（任务期间悬浮条会保持亮屏）。需要用户在手机上操作的事（开启服务、解锁、授权）先问用户。
- 手机可能是通过无线调试连接的，地址会变，先用 `adb devices` 确认。

## 环境

Flutter 3.47.9（与 CI 一致）、NDK 28.2.13676358、minSdk 30。发布签名读 `android/key.properties`（不进 git），没有这个文件时 release 构建会退回 debug 签名。
