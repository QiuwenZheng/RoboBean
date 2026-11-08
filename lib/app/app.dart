import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/platform/automation.dart';
import '../features/debug/pending_script.dart';
import 'router.dart';

class AndrentApp extends ConsumerStatefulWidget {
  const AndrentApp({super.key});

  @override
  ConsumerState<AndrentApp> createState() => _AndrentAppState();
}

class _AndrentAppState extends ConsumerState<AndrentApp> {
  StreamSubscription<void>? _debugScripts;

  @override
  void initState() {
    super.initState();
    _debugScripts = ref.read(automationProvider).debugScriptReady.listen((_) => _takeDebugScript());
    // A cold start via adb stores the script before Dart can be notified.
    WidgetsBinding.instance.addPostFrameCallback((_) => _takeDebugScript());
  }

  @override
  void dispose() {
    _debugScripts?.cancel();
    super.dispose();
  }

  /// Picks up a script sent with `adb shell am start --activity-single-top ... --es script "..."`
  /// and runs it on the debug page.
  Future<void> _takeDebugScript() async {
    if (!kDebugMode) return;
    final String? script;
    try {
      script = await ref.read(automationProvider).host.takePendingDebugScript();
    } on PlatformException {
      return;
    }
    if (script == null || !mounted) return;
    debugPrint('[andrent] 收到调试脚本');
    ref.read(pendingScriptProvider.notifier).set(script);
    appRouter.go('/debug');
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Andrent',
      theme: _buildTheme(Brightness.light),
      darkTheme: _buildTheme(Brightness.dark),
      routerConfig: appRouter,
    );
  }
}

ThemeData _buildTheme(Brightness brightness) {
  return ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: Colors.teal,
      brightness: brightness,
    ),
  );
}
