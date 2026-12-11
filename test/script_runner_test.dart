import 'dart:async';

import 'package:robobean/core/platform/automation.dart';
import 'package:robobean/features/debug/script.dart';
import 'package:robobean/features/debug/script_runner.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_host.dart';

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
