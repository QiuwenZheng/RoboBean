import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:robobean/core/llm/chat_types.dart';
import 'package:robobean/core/platform/automation.dart';
import 'package:robobean/features/debug/script.dart';
import 'package:robobean/features/debug/script_runner.dart';

import 'support/fake_chat.dart';
import 'support/fake_host.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeHost host;
  late Automation automation;
  final logs = <String>[];

  setUp(() {
    host = FakeHost();
    automation = Automation(host: host);
    logs.clear();
  });

  Future<void> run(
    String script, {
    Future<ChatModel> Function()? createModel,
  }) => ScriptRunner(
    automation,
    logs.add,
    createModel ?? () => throw UnimplementedError(),
  ).run(parseScript(script)).timeout(const Duration(seconds: 1));

  test('停止请求会打断正在进行的界面等待', () async {
    // 界面一直不稳定，waitForIdle 永远不返回。
    host.onWaitForIdle = () => Completer<bool>().future;

    final running = run('open com.example; observe');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    automation.onStopRequested();
    await running;

    expect(logs, contains(startsWith('■ 已停止')));
    expect(host.calls, isNot(contains('observe')));
    expect(
      host.calls,
      containsAllInOrder(['hideOverlay', 'stopForegroundRun']),
    );
  });

  test('创建模型时按停止，之后不再读屏', () async {
    final model = Completer<ChatModel>();
    final running = run('agent 打开设置', createModel: () => model.future);
    await Future<void>.delayed(Duration.zero);
    automation.onStopRequested();
    model.complete(StreamModel());
    await running;

    expect(logs, contains(startsWith('■ 已停止')));
    expect(host.calls, isNot(contains('observe')));
  });

  test('收起悬浮条失败也要停掉前台服务', () async {
    host.onHideOverlay = () => throw PlatformException(code: 'boom');

    await expectLater(run('observe'), throwsA(isA<PlatformException>()));

    expect(logs, contains(startsWith('■ 完成')));
    expect(host.calls.last, 'stopForegroundRun');
  });
}
