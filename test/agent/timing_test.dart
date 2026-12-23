import 'package:flutter_test/flutter_test.dart';
import 'package:robobean/core/agent/phone_agent.dart';
import 'package:robobean/core/agent/timing.dart';
import 'package:robobean/core/llm/chat_types.dart';
import 'package:robobean/core/platform/automation.dart';

import '../support/fake_chat.dart';
import '../support/fake_host.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('按顺序记下每件事：系统操作也算动作，每次等待分开记，超时和没执行的工具都看得到', () async {
    final waits = [true, false];
    final host = FakeHost()
      ..onWaitForIdle = (() async => waits.removeAt(0))
      ..screens.addAll([
        screen(1, []),
        screen(2, [element(1, '文字', text: '闹钟')]),
      ]);
    final replies = [
      ChatResponse(
        message: AssistantMessage(
          toolCalls: [
            for (final name in ['set_alarm', 'home', 'back'])
              ToolCall(
                id: name,
                name: name,
                arguments: '{"hour":7,"minute":0}',
              ),
          ],
        ),
      ),
      toolReply('look_at_screen', {}),
      toolReply('finish', {'success': true, 'summary': '好了'}),
    ];
    final timing = Timing();
    await PhoneAgent(
      automation: Automation(host: host),
      model: StreamModel()
        ..vision = true
        ..onChat = () async => replies.removeAt(0),
      timing: timing,
    ).run('明天早上 7 点叫我起床');

    final events = [
      for (final line in '$timing'.split('\n').skip(1))
        line.replaceFirst(RegExp(r'^\d+( \+\d+)? '), ''),
    ];
    expect(events, [
      '读屏',
      '子 Agent 模型',
      '没执行 home、back',
      '▶ set_alarm',
      '动作',
      '等界面稳定',
      '读屏',
      '子 Agent 模型',
      '▶ look_at_screen',
      '等界面稳定',
      '超时，界面还在变',
      '读屏',
      '截图',
      '子 Agent 模型',
      '▶ finish',
    ]);
  });
}
