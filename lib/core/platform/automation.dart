import 'dart:async';

import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'automation_api.g.dart';

export 'automation_api.g.dart';

/// 原生自动化层的 Dart 端：通过 [host] 调用原生方法，原生事件以 Stream 的形式提供。
class Automation implements AutomationEventsApi {
  Automation({AutomationHostApi? host}) : host = host ?? AutomationHostApi() {
    AutomationEventsApi.setUp(this);
  }

  final AutomationHostApi host;
  final _stopRequests = StreamController<void>.broadcast();
  final _serviceState = StreamController<bool>.broadcast();
  final _debugScriptReady = StreamController<void>.broadcast();

  /// 用户在悬浮条或通知上点了停止。
  Stream<void> get stopRequests => _stopRequests.stream;

  /// 无障碍服务连上（true）或断开（false）。
  Stream<bool> get serviceState => _serviceState.stream;

  /// App 运行期间 adb 发来了调试脚本。
  Stream<void> get debugScriptReady => _debugScriptReady.stream;

  @override
  void onStopRequested() => _stopRequests.add(null);

  @override
  void onServiceStateChanged(bool connected) => _serviceState.add(connected);

  @override
  void onDebugScriptReady() => _debugScriptReady.add(null);
}

final automationProvider = Provider<Automation>((ref) => Automation());

/// 无障碍服务和各项权限的状态。用户从系统设置回来、服务连上或断开时重新读取。
final serviceStatusProvider = FutureProvider<ServiceStatus>((ref) {
  final automation = ref.watch(automationProvider);
  final lifecycle = AppLifecycleListener(onResume: ref.invalidateSelf);
  final changes = automation.serviceState.listen((_) => ref.invalidateSelf());
  ref.onDispose(() {
    lifecycle.dispose();
    changes.cancel();
  });
  return automation.host.getStatus();
});
