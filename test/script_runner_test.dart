import 'dart:async';

import 'package:andrent/core/platform/automation.dart';
import 'package:andrent/features/debug/script.dart';
import 'package:andrent/features/debug/script_runner.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 不连手机的假原生层：默认一切成功，个别方法可以替换行为，并记录调用了哪些方法。
class FakeHost extends AutomationHostApi {
  Future<bool> Function()? onWaitForIdle;
  Future<void> Function()? onStopForegroundRun;
  final calls = <String>[];

  @override
  Future<ServiceStatus> getStatus() async => ServiceStatus(
    enabled: true,
    connected: true,
    ignoringBatteryOptimizations: true,
    notificationsAllowed: true,
    autoRestoreGranted: false,
    restoredThisLaunch: false,
  );

  @override
  Future<void> startForegroundRun(String title) async =>
      calls.add('startForegroundRun');

  @override
  Future<void> stopForegroundRun() async {
    calls.add('stopForegroundRun');
    await onStopForegroundRun?.call();
  }

  @override
  Future<void> showOverlay(String text) async {}

  @override
  Future<void> hideOverlay() async => calls.add('hideOverlay');

  @override
  Future<bool> launchApp(String packageName) async => true;

  @override
  Future<bool> waitForIdle(int quietMs, int timeoutMs) =>
      onWaitForIdle?.call() ?? Future.value(true);

  @override
  Future<Observation> observe() async {
    calls.add('observe');
    return Observation(
      observationId: 1,
      packageName: 'com.example',
      screenWidth: 1080,
      screenHeight: 2400,
      windows: [],
      elements: [],
      timestampMs: 0,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('停止请求会打断正在进行的界面等待', () async {
    // 界面一直不稳定，waitForIdle 永远不返回。
    final host = FakeHost()..onWaitForIdle = () => Completer<bool>().future;
    final automation = Automation(host: host);
    final logs = <String>[];

    final run = ScriptRunner(
      automation,
      logs.add,
    ).run(parseScript('open com.example; observe'));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    automation.onStopRequested();
    await run.timeout(const Duration(seconds: 1));

    expect(logs, contains(startsWith('■ 已停止')));
    expect(host.calls, isNot(contains('observe')));
    expect(
      host.calls,
      containsAllInOrder(['hideOverlay', 'stopForegroundRun']),
    );
  });

  test('清理出错只记日志，不抛出，也不影响其他清理', () async {
    final host = FakeHost()
      ..onStopForegroundRun = () async => throw PlatformException(code: 'boom');
    final logs = <String>[];

    await ScriptRunner(
      Automation(host: host),
      logs.add,
    ).run(parseScript('observe'));

    expect(logs, contains(startsWith('■ 完成')));
    expect(logs, contains(startsWith('✖ 停止前台服务失败')));
    expect(host.calls, contains('hideOverlay'));
  });
}
