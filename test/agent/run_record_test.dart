import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:robobean/core/agent/phone_agent.dart';
import 'package:robobean/core/agent/run_record.dart';
import 'package:robobean/core/llm/chat_types.dart';
import 'package:robobean/core/platform/automation.dart';

import '../support/fake_host.dart';
import 'phone_agent_test.dart' show FakeModel, call, finish;

/// 假聊天：点列表里的谁就进谁的聊天，发出去的都按实际所在的聊天记下来。
class FakeChats {
  FakeChats(this.host, this.names, {this.fails = const {}}) {
    host.screens.add(_draw());
    host.onPerform = (request) {
      final id = request.elementId!;
      final open = _open;
      if (open == null) {
        _open = names[id - 1];
      } else if (id == 1) {
        _open = null;
      } else {
        sent.add(open);
        _bubbles.add('$open：[火花]${fails.contains(open) ? '（发送失败）' : ''}');
      }
      host.screens
        ..clear()
        ..add(_draw());
    };
  }

  final FakeHost host;
  final List<String> names;
  final Set<String> fails;

  /// 每按一次发送记一个，按实际所在的聊天。
  final sent = <String>[];
  final _bubbles = <String>[];
  String? _open;
  var _observation = 0;

  Observation _draw() {
    final open = _open;
    return screen(++_observation, [
      if (open == null)
        for (final (i, name) in names.indexed) button(i + 1, name)
      else ...[
        button(1, '返回'),
        button(2, '续火花'),
        element(3, 'text', text: open),
        // 固定的内容多，换个人还是八成以上相同，和真实的聊天页差不多。
        for (var i = 4; i < 16; i++)
          button(i, '工具${String.fromCharCode(61 + i)}'),
        for (final (i, bubble) in _bubbles.indexed)
          if (bubble.startsWith('$open：'))
            element(16 + i, 'text', text: bubble),
      ],
    ]);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeHost host;
  setUp(() => host = FakeHost());

  /// 按 [next] 依次给出 (要点的文字, 其他参数)，编号从模型看到的屏幕里找；给出 null 就结束任务。
  Future<(AgentResult, FakeModel)> play(
    (String, Map<String, Object>)? Function(int step) next, {
    RunRecord? record,
  }) async {
    late final FakeModel model;
    var step = 0;
    model = FakeModel([finish()])
      ..onChat = () async {
        final action = next(step++);
        if (action == null) return finish();
        final shown = (model.requests.last.last as UserMessage).content;
        final id = RegExp('\\[(\\d+)\\][^\\n]*"${action.$1}"')
            .firstMatch(shown)!
            .group(1)!;
        return call('tap', {
          'element': int.parse(id),
          'purpose': action.$1,
          ...action.$2,
        });
      };
    final result = await PhoneAgent(
      automation: Automation(host: host),
      model: model,
    ).run('给每个好友续火花', record: record);
    return (result, model);
  }

  final friends = [
    for (var i = 0; i < 50; i++) '好友${String.fromCharCode(0x4e00 + i)}',
  ];

  /// 一个人三步：打开、续火花、返回。
  (String, Map<String, Object>)? Function(int) inOrder(List<String> names) =>
      (step) => step >= names.length * 3
      ? null
      : switch (step % 3) {
          0 => (names[step ~/ 3], {}),
          1 => ('续火花', {'final_for': names[step ~/ 3]}),
          _ => ('返回', {}),
        };

  test('50 个人每人一次，不会用完步数，也不会被当成原地打转', () async {
    final chats = FakeChats(host, friends);

    final (result, _) = await play(inOrder(friends));

    expect(chats.sent, friends);
    expect(host.prompted, isEmpty);
    expect(result.outcome, AgentOutcome.succeeded);
    expect(result.summary, contains('点过、没看到失败提示的 50 个：${friends.first}、'));
  });

  test('一直点同一个人：只发一次，没有新进展就停下，并如实说只有一个', () async {
    final chats = FakeChats(host, friends);

    final (result, model) = await play(inOrder(List.filled(50, friends.first)));

    expect(chats.sent, [friends.first]);
    expect(model.prompts.last, contains('连续 30 步没有新进展，不能再操作了'));
    expect(result.outcome, AgentOutcome.stepLimit);
    expect(result.summary, contains('点过、没看到失败提示的 1 个：${friends.first}'));
  });

  test('漏填对象、换个称呼、写成别的聊天里的人，都不能再点一次', () async {
    final chats = FakeChats(host, ['小王', '小李']);
    final steps = [
      ('小王', <String, Object>{}),
      ('续火花', {'final_for': '小王'}),
      ('续火花', <String, Object>{}),
      ('续火花', {'final_for': '王同学'}),
      ('续火花', {'final_for': '小李'}),
      ('续火花', {'final_for': '小王'}),
    ];

    final (_, model) = await play((i) => i < steps.length ? steps[i] : null);

    expect(chats.sent, ['小王']);
    expect(model.prompts[3], contains('要在 final_for 里写明'));
    expect(model.prompts[4], contains('这一屏上没有「王同学」'));
    expect(model.prompts[5], contains('这一屏上没有「小李」'));
    expect(model.prompts[6], contains('已经对「小王」点过「续火花」'));
  });

  test('看到失败提示才能重试，连续失败三次就不再试', () async {
    final chats = FakeChats(host, ['小王'], fails: {'小王'});

    final (result, model) = await play(
      (i) => switch (i) {
        0 => ('小王', {}),
        < 6 => ('续火花', {'final_for': '小王', 'repeat': true}),
        _ => null,
      },
    );

    expect(chats.sent, ['小王', '小王', '小王']);
    expect(model.prompts[2], contains('屏幕上出现了失败提示'));
    expect(model.prompts[5], contains('已经连续失败 3 次'));
    expect(result.summary, contains('看到失败提示的 1 个：小王（3 次）'));
  });

  test('明确要再来一次时放行，但不算新进展', () async {
    final chats = FakeChats(host, ['小王']);

    final (result, _) = await play(
      (i) => i == 0 ? ('小王', {}) : ('续火花', {'final_for': '小王', 'repeat': true}),
    );

    // 第 2 步有进展，之后连续 30 步都只是重复。
    expect(chats.sent, hasLength(31));
    expect(result.outcome, AgentOutcome.stepLimit);
  });

  test('接着做时，上次点过的不再点；记录能存能读', () async {
    final record = RunRecord(requests: ['给每个好友续火花']);
    FakeChats(host, ['小王', '小李']);
    await play(inOrder(['小王']), record: record);

    host = FakeHost();
    final chats = FakeChats(host, ['小王', '小李']);
    final saved = RunRecord.fromJson(
      jsonDecode(jsonEncode(record)) as Map<String, dynamic>,
    );
    final (result, _) = await play(inOrder(['小王', '小李']), record: saved);

    expect(chats.sent, ['小李']);
    expect(result.summary, contains('点过、没看到失败提示的 2 个：小王、小李'));
  });

  test('换个按钮、换个内容再发给同一个人也算重复；说明里合成一行', () {
    final record = RunRecord()..add('a', '王伟', '发送火花表情');

    expect(
      record.refusal('a', '王伟', '发送', repeat: false),
      contains('已经对「王伟」点过「发送火花表情」'),
    );
    expect(record.refusal('a', '王伟', '发送', repeat: true), isNull);
    expect(record.refusal('a', '小李', '发送', repeat: false), isNull);
    expect(record.refusal('别的应用', '王伟', '发送', repeat: false), isNull);

    record.add('a', '王伟', '发送');
    expect(record.describe(), '点过、没看到失败提示的 1 个：王伟（2 次）');
  });

  test('删除、保存之后的确认按钮不算重复，之后再发消息也不算', () {
    final record = RunRecord()..add('a', '草稿', '删除');

    for (final label in ['确认删除', '确定', '发送']) {
      expect(record.refusal('a', '草稿', label, repeat: false), isNull);
    }
  });

  test('消息内容里本来就有"失败"，不会当成没发出去', () async {
    Observation chat(int id, List<UiElement> more) =>
        screen(id, [element(1, 'text', text: '小王'), button(2, '发送'), ...more]);
    host.screens.add(
      chat(1, [element(3, 'input', text: '上传失败了，你看看', editable: true)]),
    );
    host.onPerform = (_) => host.screens
      ..clear()
      ..add(chat(2, [element(3, 'text', text: '我：上传失败了，你看看')]));

    final (result, _) = await play(
      (i) => i == 0 ? ('发送', {'final_for': '小王'}) : null,
    );

    expect(result.summary, '完成了');
  });
}
