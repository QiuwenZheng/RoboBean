# 参与贡献

欢迎反馈问题、提建议和改代码。English issues and pull requests are welcome.

## 反馈问题

到 [Issues](https://github.com/QiuwenZheng/RoboBean/issues) 选一个模板填写。Issue 是公开的，截图里的聊天内容、手机号和姓名请先打码，不要贴 API Key。

在其他品牌的手机上能不能用，也很想知道：哪怕一切正常，也欢迎告诉我们机型和系统版本。

## 改代码

Gitee 上的仓库是自动同步过去的镜像，PR 请提到 [GitHub](https://github.com/QiuwenZheng/RoboBean)。

改动比较大时，先开一个 Issue 说说想法，免得白做。先看[设计文档](docs/design.md)，里面写了为什么这样设计，以及真机上踩过的坑。

### 准备环境

- Flutter 3.47.9，NDK 28.2.13676358，一台 Android 11 以上的手机或模拟器
- `flutter pub get`，然后 `flutter run`

没有签名文件 `android/key.properties` 时，release 包会用 debug 密钥签名，不影响开发。自己构建的包和官方安装包签名不同，不能互相覆盖安装。

改了这些文件要重新生成代码：

| 改了 | 运行 |
|---|---|
| `pigeons/automation_api.dart`（Dart 和 Kotlin 之间的接口） | `dart run pigeon --input pigeons/automation_api.dart` |
| `lib/core/storage/database.dart`（数据库表） | `dart run build_runner build` |
| `lib/l10n/*.arb`（界面文字） | `flutter gen-l10n` |

### 几条约定

- 代码尽量精简，不为不太可能发生的情况加防御代码。
- 注释和文档用中文。界面文字写在 ARB 文件里，中英文都要有。
- 原生层只提供能力，"下一步做什么"由 Dart 这边决定；原生层不能崩溃，否则系统会关掉无障碍服务。
- 不让模型估坐标，也不压缩截图。
- 用户交代的事直接做，不加逐次确认；付款、登录、输密码、无法恢复的操作必须由用户亲自来（设计文档第 9 节）。替用户付款、代填密码、绕过应用自身限制的改动不接受。

### 提交之前

```bash
dart format lib test
flutter analyze
flutter test
```

改了手机操作的部分，请在真机上跑一遍，并在 PR 里写明机型、系统版本和结果。怎么用脚本跑任务见[设计文档第 15 节](docs/design.md#15-调试脚本)。

提交信息用 [Conventional Commits](https://www.conventionalcommits.org/zh-hans/v1.0.0/) 的格式，例如 `fix: 修复……`。

贡献的代码按 [Apache-2.0](LICENSE) 授权。
