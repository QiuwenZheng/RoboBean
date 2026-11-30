import 'package:flutter_riverpod/flutter_riverpod.dart';

/// adb 交过来的脚本，等待调试页运行。
class PendingScript extends Notifier<String?> {
  @override
  String? build() => null;

  void set(String? script) => state = script;
}

final pendingScriptProvider = NotifierProvider<PendingScript, String?>(
  PendingScript.new,
);
