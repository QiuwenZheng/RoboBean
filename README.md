# Andrent

在聊天界面里用一句话指挥 AI 自动操作 Android 手机。计划支持联网搜索、MCP、Skills 和知识库。

> 状态：开发中（M1：技术验证）。已能在调试页让模型完成设闹钟、开深色模式、建日程这类任务；聊天界面还没做，还不能日常使用。

- [设计文档](docs/design.md)
- [工程计划](docs/plan.md)

## 技术栈

Flutter（UI 与 Agent 逻辑）+ Kotlin（无障碍服务等系统能力），模型走 OpenAI 兼容协议，用户自带 API Key。

## 开发

```bash
flutter pub get
flutter run
```

目前所有功能都在调试页：填好模型配置后输入任务让模型操作手机，也可以用调试脚本或 adb 直接驱动，见[设计文档第 15 节](docs/design.md#15-调试脚本)。

## 协议

[Apache-2.0](LICENSE)
