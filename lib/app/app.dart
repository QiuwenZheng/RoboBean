import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' as mui;

import '../core/platform/automation.dart';
import '../features/chat/chat_controller.dart';
import '../features/debug/pending_script.dart';
import '../l10n/app_localizations.dart';
import 'appearance.dart';
import 'router.dart';

class RoboBeanApp extends ConsumerStatefulWidget {
  const RoboBeanApp({super.key});

  @override
  ConsumerState<RoboBeanApp> createState() => _RoboBeanAppState();
}

class _RoboBeanAppState extends ConsumerState<RoboBeanApp> {
  StreamSubscription<void>? _debugScripts;

  @override
  void initState() {
    super.initState();
    _debugScripts = ref
        .read(automationProvider)
        .debugScriptReady
        .listen((_) => _takeDebugScript());
    // 通过 adb 冷启动时，脚本在 Dart 能收到通知之前就已经存好了，所以启动后主动取一次。
    WidgetsBinding.instance.addPostFrameCallback((_) => _takeDebugScript());
  }

  @override
  void dispose() {
    _debugScripts?.cancel();
    super.dispose();
  }

  /// 取出通过 `adb shell am start --activity-single-top -n <包名>/.DebugScriptEntry --es script "..."` 发来的脚本，
  /// 交给调试页运行。`chat new 你好` 例外：在新对话里发一条聊天消息，`new` 换成会话编号就发到那个会话。
  Future<void> _takeDebugScript() async {
    if (!kDebugMode) return;
    final String? script;
    try {
      script = await ref.read(automationProvider).host.takePendingDebugScript();
    } on PlatformException {
      return;
    }
    if (script == null || !mounted) return;
    debugPrint('[robobean] 收到调试脚本');
    final chat = RegExp(r'^chat (new|\d+) (.+)$').firstMatch(script);
    if (chat != null) {
      appRouter.go('/');
      ref
          .read(currentConversationProvider.notifier)
          .open(int.tryParse(chat[1]!));
      await ref.read(chatControllerProvider.notifier).send(chat[2]!);
      return;
    }
    ref.read(pendingScriptProvider.notifier).set(script);
    appRouter.go('/debug');
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      onGenerateTitle: (context) => AppLocalizations.of(context).appName,
      theme: _buildTheme(Brightness.light),
      darkTheme: _buildTheme(Brightness.dark),
      themeMode: ref.watch(themeModeProvider).value ?? ThemeMode.system,
      // null 时跟随系统语言；系统语言不是中文也不是英文时用英文（supportedLocales 的第一个）。
      locale: ref.watch(localeProvider).value,
      // 除了 App 自己的文字，还带上 Flutter 自带控件（文本选择菜单、返回按钮提示等）的中英文。
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: appRouter,
      // gpt_markdown 用的是从 Flutter 里拆出去的 material_ui 包，它的 Theme 和
      // flutter/material 的不是同一个类，读不到上面的主题，会退回浅色默认主题，
      // 深色模式下公式成了黑字。这里给它一份同样配色的主题。
      builder: (context, child) => mui.Theme(
        data: mui.ThemeData(
          colorScheme: mui.ColorScheme.fromSeed(
            seedColor: _seedColor,
            brightness: Theme.of(context).brightness,
          ),
        ),
        child: child!,
      ),
    );
  }
}

const _seedColor = Colors.teal;

ThemeData _buildTheme(Brightness brightness) {
  return ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: _seedColor,
      brightness: brightness,
    ),
  );
}
