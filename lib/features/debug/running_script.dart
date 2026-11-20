import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'script_runner.dart';

/// 正在运行的脚本。放在全局而不是调试页里：运行可能比页面活得久，
/// 重新进入调试页时既要能停掉它，也不能再启动第二个（它们会共用快照、悬浮条和前台服务）。
class RunningScript extends Notifier<ScriptRunner?> {
  @override
  ScriptRunner? build() => null;

  void set(ScriptRunner? runner) => state = runner;
}

final runningScriptProvider = NotifierProvider<RunningScript, ScriptRunner?>(
  RunningScript.new,
);
