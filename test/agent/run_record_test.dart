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
    String goal = '给每个好友续火花',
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
    ).run(goal, record: record);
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
    expect(model.prompts[5], contains('已经失败 3 次'));
    expect(result.summary, contains('最后看到失败提示的 1 个：小王（3 次）'));
  });

  /// 打开小王的聊天，之后一直点同一个按钮。
  (String, Map<String, Object>)? Function(int) insist({bool repeat = true}) =>
      (i) => i == 0
      ? ('小王', {})
      : ('续火花', {'final_for': '小王', if (repeat) 'repeat': true});

  test('用户没说要几次：每次再来都要先被拦一次，一共最多 3 次', () async {
    final chats = FakeChats(host, ['小王']);

    final (result, model) = await play(insist());

    expect(chats.sent, hasLength(3));
    expect(model.prompts[3], contains('已经对「小王」点过「续火花」'));
    expect(model.prompts[4], contains('成功'));
    expect(model.prompts[7], contains('不能再多了'));
    expect(result.outcome, AgentOutcome.stepLimit);
  });

  test('用户说了几次就是几次，没到次数算有进展，到了就不能再点', () async {
    for (final (goal, times) in [
      ('给小王续火花，只续一次', 1),
      ('给小王连续发三条火花', 3),
      ('给小王连发 40 条火花', 40),
    ]) {
      host = FakeHost();
      final chats = FakeChats(host, ['小王']);

      // 到了次数还再点两下。
      final next = insist();
      final (_, model) = await play(
        (i) => i > times + 2 ? null : next(i),
        goal: goal,
      );

      expect(chats.sent, hasLength(times), reason: goal);
      expect(host.prompted, isEmpty, reason: goal);
      expect(model.prompts[times + 2], contains('用户只要求 $times 次'));
    }
  });

  test('说了每人一条，同名的两个人还是各能发一条', () async {
    // QQ 列表里的一行：名字、未读数、最后一条消息、日期合在一起。
    final chats = FakeChats(host, ['王伟, ,谢谢,12/29', '王伟, ,打球,12/28']);
    final steps = [
      ('王伟, ,谢谢,12/29', <String, Object>{}),
      ('续火花', {'final_for': '王伟'}),
      ('返回', <String, Object>{}),
      ('王伟, ,打球,12/28', <String, Object>{}),
      for (final name in ['王伟：打球', '王伟（打球）', '王伟', '王伟：打球', '王伟'])
        ('续火花', {'final_for': name, 'repeat': true}),
    ];

    await play((i) => i < steps.length ? steps[i] : null, goal: '给两个王伟各发一条');

    expect(chats.sent, ['王伟, ,谢谢,12/29', '王伟, ,打球,12/28']);
  });

  test('同名的有两个，但一直在第一个的聊天里，或者又点进第一个：都不能再发', () async {
    const first = '王伟, ,谢谢,12/29';
    for (final again in [
      <(String, Map<String, Object>)>[],
      [('返回', <String, Object>{}), (first, <String, Object>{})],
    ]) {
      host = FakeHost();
      final chats = FakeChats(host, [first, '王伟, ,打球,12/28']);
      final steps = [
        (first, <String, Object>{}),
        ('续火花', {'final_for': '王伟'}),
        ...again,
        for (var i = 0; i < 3; i++)
          ('续火花', {'final_for': '王伟', 'repeat': true}),
      ];

      final (_, model) = await play(
        (i) => i < steps.length ? steps[i] : null,
        goal: '给两个王伟各发一条',
      );

      expect(chats.sent, [first]);
      expect(model.prompts.last, contains('从他那一行点进去'));
    }
  });

  test('只写着名字的列表里，同名的也各能发一条；存下来再接着做也一样', () async {
    final record = RunRecord()..ask('给两个王伟各发一条');
    final rows = Opened('王伟', ['王伟']);
    record.add('a', '王伟', '发送', rows);
    expect(record.find('a', '小王'), isNull);
    expect(record.find('a', '王 伟', rows), isNotNull);

    final saved = RunRecord.fromJson(
      jsonDecode(jsonEncode(record)) as Map<String, dynamic>,
    );
    final second = Opened('王伟', ['王伟']);
    expect(saved.find('a', '王伟', second), isNull);
    saved.add('a', '王伟', '发送', second);
    expect(saved.find('a', '王伟', Opened('王伟', ['王伟'])), isNotNull);
    expect(saved.describe(), contains('2 个：王伟、王伟'));
  });

  test('输入框里的草稿、对方消息里的称呼，都不说明这是谁的聊天、有几个同名的', () async {
    Future<int> press(List<UiElement> page, String name, int times) async {
      host = FakeHost();
      host.screens.add(screen(1, [button(2, '发送'), ...page]));
      await play(
        (i) => i < times
            ? ('发送', {'final_for': name, if (i > 0) 'repeat': true})
            : null,
        goal: '给小王只发一次',
      );
      return host.performed.length;
    }

    final title = element(1, 'text', text: '小王');
    UiElement input(String text, {String? hint}) =>
        element(3, 'input', text: text, hint: hint, editable: true);
    final other = element(1, 'text', text: '小李');
    expect(await press([other, input('小王，下午好吗')], '小王', 1), 0);
    expect(await press([other, input('小王？')], '小王', 1), 0);
    expect(await press([title, input('小王，下午好吗')], '小王', 1), 1);
    expect(await press([element(1, 'text', text: '小王子')], '小王', 1), 0);
    expect(await press([element(1, 'text', text: '小 王(在线)')], '小王', 1), 1);
    // 收件人写在输入框里的：邮件、短信。荣耀短信的框自己没有说明，写在前面。
    final to = input('<sam@x.com>, ', hint: '收件人');
    expect(await press([to], 'sam@x.com', 1), 1);
    final before = element(1, 'text', text: '收件人：');
    expect(await press([before, input('<sam@x.com>, ')], 'sam@x.com', 1), 1);
    expect(await press([input('sam@x.com', hint: '正文')], 'sam@x.com', 1), 0);
    // 标题写着小王，正在输入的也是"小王"。
    expect(await press([title, input('小王')], '小王', 1), 1);
    expect(await press([other, input('小王')], '小王', 1), 0);
    final bubble = element(4, 'text', text: '小王，下午来吗？');
    expect(await press([title, bubble], '小王', 3), 1);
  });

  test('备注里带括号的是两个人；写明了时间的也不会被截断', () async {
    final names = ['张三（同事）', '张三（同学）', '7:30 开会', '7:45 开会'];
    final chats = FakeChats(host, names);

    await play(inOrder(names), goal: '每人各发一条');

    expect(chats.sent, names);
  });

  test('失败后重发，还没看到结果就被停止：接着做时不当成失败的再发', () async {
    final chats = FakeChats(host, ['小王'], fails: {'小王'});
    final record = RunRecord()..ask('给小王发一条，只发一次');
    final perform = host.onPerform!;
    late final PhoneAgent agent;
    host.onPerform = (request) {
      perform(request);
      if (chats.sent.length == 2) agent.cancel();
    };
    ChatResponse send(int id) =>
        call('tap', {'element': id, 'final_for': '小王', 'purpose': '发送'});
    agent = PhoneAgent(
      automation: Automation(host: host),
      model: FakeModel([
        call('tap', {'element': 1, 'purpose': '打开'}),
        send(3),
        send(18),
      ]),
    );
    final result = await agent.run('给小王发一条，只发一次', record: record);
    expect(result.outcome, AgentOutcome.cancelled);
    expect(chats.sent, hasLength(2));

    host = FakeHost();
    final after = FakeChats(host, ['小王']);
    final saved = RunRecord.fromJson(
      jsonDecode(jsonEncode(record)) as Map<String, dynamic>,
    )..ask('继续');
    final (_, model) = await play(insist(), record: saved);

    expect(after.sent, isEmpty);
    expect(model.prompts[2], contains('用户只要求 1 次'));
  });

  test('又要求再发一条：在之前的基础上只多一次', () {
    final record = RunRecord()..ask('给小王连发三条');
    for (var i = 0; i < 3; i++) {
      record.add('a', '小王', '发送');
    }
    String? refusal() => record.refusal('a', '小王', '发送', repeat: true);

    expect(refusal(), contains('用户只要求 3 次'));
    record.ask('继续');
    expect(refusal(), contains('用户只要求 3 次'));
    record.ask('再发一条');
    expect(refusal(), isNull);
    record.add('a', '小王', '发送');
    expect(refusal(), contains('用户只要求 1 次'));
    expect(record.describe(), '点过、没看到失败提示的 1 个：小王（4 次）');
  });

  test('接着做时说的话，只影响说到的那几个', () {
    for (final (next, xiaoWang, xiaoLi) in [
      ('继续', 0, 0),
      ('发送了吗？', 0, 0),
      ('刚才发了几条？', 0, 0),
      ('我刚才让你给小王发一条吗？', 0, 0),
      ('你给小王发了三条？', 0, 0),
      ('不要再发了', 0, 0),
      ('继续，把剩下的每人发一条', 0, 0),
      ('继续，给小王和小李各发一条', 0, 0),
      ('再发一条', 1, 1),
      ('能再给每人发两条吗？', 2, 2),
      ('再给小王发一条', 1, 0),
      ('给“小王”再发一条', 1, 0),
      ('再给小王发一条吃饭了吗', 1, 0),
      ('再给小李发一条：小王明天来', 0, 1),
      ('给小王发一条，给小李发两条', 1, 2),
      ('再给小赵发一条', 0, 0),
    ]) {
      final record = RunRecord()
        ..ask('给小王和小李各发一条')
        ..add('a', '小王', '发送')
        ..add('a', '小李', '发送')
        ..ask(next);
      int more(String name) {
        var times = 0;
        while (record.refusal('a', name, '发送', repeat: true) == null) {
          record.add('a', name, '发送');
          times++;
        }
        return times;
      }

      expect((more('小王'), more('小李')), (xiaoWang, xiaoLi), reason: next);
    }
  });

  test('用户换了个称呼让再发一条：分不清是不是同一个人，拦一次，再点就放行', () {
    final record = RunRecord()
      ..ask('给老婆发一条')
      ..add('a', '小美', '发送')
      ..ask('再给老婆发一条');
    String? refusal() => record.refusal('a', '小美', '发送', repeat: true);

    expect(refusal(), contains('已经对「小美」点过'));
    expect(refusal(), isNull);
  });

  test('从用户的话里读出次数', () {
    for (final (request, times) in [
      ('给小王发一条“收到”，只发一次', 1),
      ('给小王连发 5 条', 5),
      ('连着发十二遍', 12),
      ('给小王发一条你好，再发一条在吗', 2),
      ('给小赵发一条短信：我去过三次了', 1),
      ('给小赵发消息：明天见，发三遍', 3),
      ('给小王发收到', null),
      ('回复第三条评论', null),
      ('给每一条评论点赞', null),
      ('一次性发给他们', null),
      ('刚才发了三条', null),
      ('发几条消息给小王', null),
      ('继续', null),
    ]) {
      expect(timesAsked(request), times, reason: request);
    }
    const both = '给小王发一条，给小李发两条，发三条给小赵';
    expect(timesAsked(both, '小王'), 1);
    expect(timesAsked(both, '小李'), 2);
    expect(timesAsked(both, '小赵'), 3);
    expect(timesAsked('每人只发一条，给小王和小李', '小李'), 1);
    expect(timesAsked('给小王发你好，给小李发两条', '小王'), isNull);
  });

  test('接着做时，上次点过的不再点；记录能存能读', () async {
    final record = RunRecord()..ask('给每个好友续火花');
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
      record.refusal('a', '王伟', '发送', repeat: true),
      contains('已经对「王伟」点过「发送火花表情」'),
    );
    expect(record.refusal('a', '王伟', '发送', repeat: true), isNull);
    expect(record.refusal('a', '小李', '发送', repeat: false), isNull);
    expect(record.refusal('别的应用', '王伟', '发送', repeat: false), isNull);

    record.add('a', '王伟', '发送');
    expect(record.describe(), '点过、没看到失败提示的 1 个：王伟（2 次）');
    record.add('短信', '王伟', '发送').fail();
    record.add('短信', '王伟', '发送');
    record.add('b', '小李', '发送').fail();
    expect(record.describe(), '点过、没看到失败提示的 2 个：王伟（2 次）、王伟；最后看到失败提示的 1 个：小李');
  });

  test('删除、保存之后的确认按钮不算重复，之后再发消息也不算', () {
    final record = RunRecord()..add('a', '草稿', '删除');

    for (final label in ['确认删除', '确定', '发送']) {
      expect(record.refusal('a', '草稿', label, repeat: false), isNull);
    }
  });

  test('发送后的确认页可以点，再来一轮就算重复', () {
    final record = RunRecord()..add('a', '小王', '发送');

    expect(record.refusal('a', '小王', '确认发送', repeat: false), isNull);
    record.add('a', '小王', '确认发送');
    expect(record.refusal('a', '小王', '确认发送', repeat: false), isNotNull);
  });

  test('发送按钮和回车混着用：没写对象的回车都不执行，也绕不过重复检查', () async {
    host.screens.add(
      screen(1, [
        element(1, 'text', text: '小王'),
        button(2, '发送'),
        element(3, 'edit', hint: '输入消息', editable: true),
      ]),
    );
    ChatResponse enter({String? who}) => call('type_text', {
      'element': 3,
      'text': '收到',
      'submit': true,
      'final_for': ?who,
      'purpose': '回车发送',
    });
    final model = FakeModel([
      enter(),
      call('tap', {'element': 2, 'final_for': '小王', 'purpose': '发送'}),
      finish(),
    ]);

    await PhoneAgent(
      automation: Automation(host: host),
      model: model,
    ).run('给小王发收到');

    expect(model.prompts[1], contains('回车可能会发出去'));
    expect(host.performed.map((r) => r.type), [ActionType.tap]);
  });

  test('失败提示要像提示：对方消息里提到失败不算', () {
    for (final line in [
      '文本 "我：收到（发送失败）"',
      '按钮 "发送失败"',
      '文本 "未发送，点按重试"',
      '按钮 "点击重试"',
      '文本 "Message not sent"',
      '文本 "Failed to send. Tap to retry"',
    ]) {
      expect(failureHint.hasMatch('[3] $line'), isTrue, reason: line);
    }
    for (final line in [
      '文本 "小王：我这边上传失败了"',
      '文本 "我这边上传失败"',
      '文本 "小王：上传失败"',
      '文本 "考试失败了怎么办"',
      '按钮 "重新发送验证码"',
      '开关 "发送失败时提醒" 开',
    ]) {
      expect(failureHint.hasMatch('[3] $line'), isFalse, reason: line);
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
