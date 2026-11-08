import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A script handed over by adb, waiting for the debug page to run it.
class PendingScript extends Notifier<String?> {
  @override
  String? build() => null;

  void set(String? script) => state = script;
}

final pendingScriptProvider = NotifierProvider<PendingScript, String?>(PendingScript.new);
