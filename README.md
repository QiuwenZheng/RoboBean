# Andrent

在聊天界面里用一句话指挥 AI 自动操作 Android 手机。计划支持联网搜索、MCP、Skills 和知识库。

> 状态：开发中（M0：工程搭建）。还不能用。

- [设计文档](docs/design.md)
- [工程计划](docs/plan.md)

## 技术栈

Flutter（UI 与 Agent 逻辑）+ Kotlin（无障碍服务等系统能力），模型走 OpenAI 兼容协议，用户自带 API Key。

## 开发

```bash
flutter pub get
flutter run
```

接入模型之前，可以用调试页的脚本或 adb 直接驱动手机，见[设计文档第 15 节](docs/design.md#15-调试脚本)。

## 协议

[Apache-2.0](LICENSE)
