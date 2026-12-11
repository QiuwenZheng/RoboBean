# 机手包豆（RoboBean）

在聊天界面里用一句话指挥 AI 自动操作 Android 手机。计划支持联网搜索、MCP、Skills 和知识库。

> 状态：开发中（M3）。能聊天，也能在聊天里让模型设闹钟、开深色模式、建日程、在 B 站搜视频；发送消息前会先让你确认，银行、支付类应用不读屏。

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
