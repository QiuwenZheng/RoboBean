import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:robobean/core/agent/phone_agent.dart';
import 'package:robobean/core/agent/run_record.dart';
import 'package:robobean/core/llm/chat_types.dart';
import 'package:robobean/core/platform/automation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_chat.dart';
import '../support/fake_host.dart';

/// 按顺序给出预先写好的回复，用完后一直重复最后一个，并记下每次收到的消息。
class FakeModel implements ChatModel {
  FakeModel(this.replies);

  final List<ChatResponse> replies;
  final requests = <List<ChatMessage>>[];

  /// 每次请求里系统提示词之后的全部文字。
  List<String> get prompts => [
    for (final messages in requests)
      messages.skip(1).map((m) => jsonEncode(m.toJson())).join('\n'),
  ];

  /// 每次请求的最后一条消息，也就是当前这一屏，带了几张图。
  List<int> get imageCounts => [
    for (final messages in requests)
      (messages.last as UserMessage).images.length,
  ];
  Future<ChatResponse> Function()? onChat;
  var _next = 0;

  @override
  bool vision = true;

  @override
  Future<ChatResponse> chat(
    List<ChatMessage> messages, {
    List<ToolSpec> tools = const [],
    Future<void>? cancel,
  }) async {
    requests.add(messages);
    final onChat = this.onChat;
    if (onChat != null) return onChat();
    return replies[min(_next++, replies.length - 1)];
  }

  @override
  Stream<ChatDelta> stream(
    List<ChatMessage> messages, {
    List<ToolSpec> tools = const [],
  }) => throw UnimplementedError();
}

const call = toolReply;

ChatResponse finish() => call('finish', {'success': true, 'summary': '完成了'});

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

  PhoneAgent agent(
    FakeModel model, {
    ScreenshotMode screenshots = ScreenshotMode.auto,
  }) => PhoneAgent(
    automation: automation,
    model: model,
    log: logs.add,
    screenshots: screenshots,
    clock: () => DateTime(2026, 11, 19, 21, 30),
  );

  test('点击模型选中的元素，下一步带上整个过程，再按 finish 结束', () async {
    host.screens.addAll([
      screen(1, [button(1, '显示和亮度')]),
      screen(2, [button(1, '深色模式')]),
    ]);
    final model = FakeModel([
      ChatResponse(
        message: AssistantMessage(
          reasoning: '深色模式在显示设置里',
          toolCalls: call('tap', {
            'element': 1,
            'purpose': '打开显示设置',
          }).message.toolCalls,
        ),
        usage: const ChatUsage(promptTokens: 100),
      ),
      finish(),
    ]);

    final result = await agent(model).run('打开深色模式');

    expect(result.outcome, AgentOutcome.succeeded);
    expect(result.steps, 2);
    expect(result.usage.promptTokens, 200);
    final tap = host.performed.single;
    expect(tap.type, ActionType.tap);
    expect(tap.elementId, 1);
    expect(tap.observationId, 1);
    expect(model.prompts.first, contains('当前时间：2026-11-19 21:30（晚上）星期四'));
    // 上一次请求原样保留在前面，才能命中服务商的缓存。
    expect(model.prompts[1], startsWith(model.prompts[0]));
    final [assistant as AssistantMessage, tool as ToolMessage, last] = model
        .requests[1]
        .sublist(2);
    expect(assistant.reasoning, '深色模式在显示设置里');
    expect(tool.toolCallId, assistant.toolCalls.single.id);
    expect(tool.content, '成功（控件动作），界面已变化');
    expect((last as UserMessage).content, contains('[2] 按钮 "深色模式"'));
  });

  test('屏幕上没有的元素编号不会执行，并告诉模型', () async {
    host.screens.add(screen(1, [button(1, '确定')]));
    final model = FakeModel([
      call('tap', {'element': 99, 'purpose': '点一下'}),
      finish(),
    ]);

    await agent(model).run('随便点点');

    expect(host.performed, isEmpty);
    expect(model.prompts[1], contains('当前屏幕没有编号 99'));
  });

  test('界面变了就换一批编号，用之前的编号点不到新页面上的东西', () async {
    host.screens.addAll([
      screen(1, [button(1, '照片'), button(2, '排序')]),
      screen(2, [button(1, '返回'), button(2, '删除')]),
    ]);
    final model = FakeModel([
      call('tap', {'element': 1, 'purpose': '查看照片'}),
      call('tap', {'element': 2, 'purpose': '打开排序'}),
      call('tap', {'element': 3, 'purpose': '返回'}),
      finish(),
    ]);

    await agent(model).run('看看照片');

    expect(model.prompts[1], contains(r'[4] 按钮 \"删除\"'));
    expect(model.prompts[2], contains('当前屏幕没有编号 2'));
    expect(host.performed.map((r) => (r.observationId, r.elementId)), [
      (1, 1),
      (2, 1),
    ]);
  });

  test('界面没变时编号也不变，截图上标的是同样的编号', () async {
    host.screens.addAll([
      screen(1, [button(1, '相册')]),
      screen(2, [button(1, '照片')]),
      screen(3, [button(1, '照片')]),
    ]);
    final model = FakeModel([
      call('tap', {'element': 1, 'purpose': '打开相册'}),
      call('look_at_screen', {'purpose': '看看照片'}),
      call('tap', {'element': 2, 'purpose': '打开照片'}),
      finish(),
    ]);

    await agent(model).run('看看照片');

    expect(host.markOffsets.first, 1);
    expect(host.performed.last.elementId, 1);
    expect(host.performed.last.observationId, 3);
  });

  test('编号写得不对就不执行，不会当成没指定输入框', () async {
    host.screens.add(screen(1, [button(1, '备注')]));
    final model = FakeModel([
      call('tap', {'element': 1.9, 'purpose': '点备注'}),
      call('type_text', {'element': '[1]', 'text': '你好', 'purpose': '写备注'}),
      call('tap', {'element': '0x1', 'purpose': '点备注'}),
      call('tap', {'purpose': '漏写编号'}),
      finish(),
    ]);

    await agent(model).run('写备注');

    expect(host.performed, isEmpty);
    expect(model.prompts[2], contains('当前屏幕没有编号 [1]'));
    expect(model.prompts[3], contains('当前屏幕没有编号 0x1'));
    expect(model.prompts[4], contains('没有写要点的编号'));
  });

  test('滚动后文字描述一模一样，编号也要换', () async {
    host.screens.addAll([
      for (var i = 1; i <= 3; i++) screen(i, [element(1, 'image')]),
    ]);
    final model = FakeModel([
      call('scroll', {'direction': 'down', 'purpose': '看更多照片'}),
      call('tap', {'element': 1, 'purpose': '打开第一页的照片'}),
      finish(),
    ]);

    await agent(model).run('看看照片');

    expect(host.performed.map((r) => r.type), [ActionType.scroll]);
    expect(model.prompts[1], contains('[2] '));
    expect(model.prompts[2], contains('当前屏幕没有编号 1'));
  });

  test('同一个动作连续 3 次界面都没变化，就问用户，再按回答继续', () async {
    host.screens.add(screen(1, [button(1, '确定')]));
    host.onPrompt = () async => '不用点了';
    final model = FakeModel([
      for (var i = 1; i <= 3; i++)
        call('tap', {'element': i, 'purpose': '点确定'}),
      finish(),
    ]);

    final result = await agent(model).run('点确定');

    expect(result.outcome, AgentOutcome.succeeded);
    expect(host.prompted.single, contains('原地打转'));
    expect(model.prompts[2], contains('先想想任务是不是已经做完了'));
    expect(model.prompts[3], contains('用户说：不用点了'));
  });

  test('反复看截图确认：告诉模型已经附过截图；先提醒，不急着问用户', () async {
    host.screens.addAll([
      screen(1, [button(1, '加载中')]),
      screen(2, [button(1, '视频')]),
    ]);
    final look = call('look_at_screen', {'purpose': '确认视频在播放'});
    final model = FakeModel([look, look, look, finish()]);

    final result = await agent(model).run('打开第一个视频');

    // 第 1 次看时界面还在变，不算；后面两次没变化，提醒后模型自己结束。
    expect(result.outcome, AgentOutcome.succeeded);
    expect(model.prompts[1], contains('下一步会附上截图，界面已变化'));
    expect(model.prompts[2], contains('这一步已经附了截图'));
    expect(model.prompts[2], isNot(contains('先想想任务是不是已经做完了')));
    expect(model.prompts[3], contains('先想想任务是不是已经做完了'));
    expect(host.prompted, isEmpty);
  });

  test('在两个界面之间来回兜圈子：第 3 次提醒模型，第 5 次问用户', () async {
    // 界面上的时间一直在变，也要认得出是同一个界面。
    host.screens.addAll([
      for (var i = 0; i < 12; i++)
        screen(i, [button(1, i.isEven ? '查看详情' : '返回列表'), button(2, '$i 分钟前')]),
    ]);
    late final PhoneAgent phoneAgent;
    host.onPrompt = () async {
      phoneAgent.cancel();
      return null;
    };
    final model = FakeModel([
      for (var i = 0; i < 12; i++)
        call('tap', {'element': 2 * i + 1, 'purpose': '来回点'}),
    ]);

    phoneAgent = agent(model);
    final result = await phoneAgent.run('看一眼详情');

    expect(result.outcome, AgentOutcome.cancelled);
    // 在界面 a 上第 5 次点击发生在第 9 步。
    expect(host.performed, hasLength(9));
    expect(model.prompts[4], isNot(contains('先想想任务是不是已经做完了')));
    expect(model.prompts[5], contains('先想想任务是不是已经做完了'));
  });

  test('连续点同一个按钮、界面每次都变，不算兜圈子', () async {
    host.screens.addAll([
      for (var i = 0; i < 9; i++)
        screen(i, [button(1, '增加'), button(2, '音量 $i')]),
    ]);
    final model = FakeModel([
      for (var i = 0; i < 8; i++)
        call('tap', {'element': 2 * i + 1, 'purpose': '调大音量'}),
      finish(),
    ]);

    await agent(model).run('音量调到 8');

    expect(host.performed, hasLength(8));
    expect(host.prompted, isEmpty);
    expect(model.prompts.last, isNot(contains('先想想任务是不是已经做完了')));
  });

  test('任务交代的发送、删除直接做，不问用户', () async {
    host.screens.addAll([
      screen(1, [button(1, '发送'), element(2, 'text', text: '妈妈')]),
      screen(2, [button(1, '确认删除')]),
    ]);
    final model = FakeModel([
      call('tap', {'element': 1, 'final_for': '妈妈', 'purpose': '发给妈妈'}),
      call('tap', {'element': 3, 'purpose': '删掉草稿'}),
      finish(),
    ]);

    await agent(model).run('告诉妈妈晚点回家，再把草稿删了');

    expect(host.performed, hasLength(2));
    expect(host.prompted, isEmpty);
  });

  test('付款按钮不点，直接弹出没有输入框的面板，用户做完再核对', () async {
    host.screens.add(screen(1, [button(1, '立即支付 ¥25.00')]));
    final model = FakeModel([
      call('tap', {'element': 1, 'purpose': '付款'}),
      finish(),
    ]);

    await agent(model).run('点一杯奶茶');

    expect(host.performed, isEmpty);
    expect(host.prompted.single, startsWith('接管：这一步要你亲自来：付款'));
    expect(model.prompts[1], contains('用户说处理好了。看现在的屏幕核对'));
    // 用户动过手机，编号要换一批。
    expect(model.prompts[1], contains('[2] '));
  });

  test('hand_over 用固定的文字，不认识的原因不弹', () async {
    final model = FakeModel([
      call('hand_over', {'reason': 'login', 'question': '要我代点吗'}),
      call('hand_over', {'reason': 'other'}),
      finish(),
    ]);

    await agent(model).run('查快递');

    expect(host.prompted.single, startsWith('接管：这一步要你亲自来：登录'));
    expect(host.prompted.single, isNot(contains('代点')));
    expect(model.prompts[2], contains('reason 只能是 payment'));
  });

  test('用户说了不要发送，发送按钮和回车都不执行', () async {
    host.screens.add(
      screen(1, [
        button(1, '发送'),
        // 草稿里写着"搜"，也不能当成搜索框。
        element(2, 'edit', text: '我帮你搜一下', hint: '输入消息', editable: true),
        element(3, 'edit', hint: '搜索联系人', editable: true),
      ]),
    );
    Map<String, Object> type(int id) => {
      'element': id,
      'text': '小王',
      'submit': true,
      'purpose': '输入',
    };
    final model = FakeModel([
      call('tap', {'element': 1, 'purpose': '发送'}),
      call('type_text', type(2)),
      call('type_text', type(3)),
      finish(),
    ]);

    await agent(model).run(
      '写给小王，先不要发送\n前面已经操作过，做好的不要再做：打开了聊天',
      record: RunRecord()..ask('写给小王，先不要发送'),
    );

    expect(model.prompts[1], contains('用户说了不要这样做，不能点「发送」'));
    expect(model.prompts[2], contains('去掉 submit 再输入'));
    expect(host.performed.map((r) => r.type), [
      ActionType.setText,
      ActionType.imeEnter,
    ]);
    expect(host.performed.first.elementId, 3);
    expect(host.prompted, isEmpty);
  });

  test('在面板上回答"发吧"也能放开，只是问一句不行', () async {
    host.screens.add(
      screen(1, [element(1, 'text', text: '小王'), button(2, '发送')]),
    );
    final answers = ['发送了吗？', '发吧'];
    host.onPrompt = () async => answers.removeAt(0);
    ChatResponse send(int id) =>
        call('tap', {'element': id, 'final_for': '小王', 'purpose': '发送'});
    ChatResponse ask() => call('ask_user', {'question': '写好了，要发送吗？'});
    final model = FakeModel([ask(), send(4), ask(), send(6), finish()]);

    await agent(model).run('写给小王，先不要发送');

    expect(model.prompts[2], contains('用户说了不要这样做'));
    expect(host.performed.single.elementId, 2);
  });

  test('ask_user 暂停等用户，拿到回答后接着做', () async {
    host.onPrompt = () async => '大份';
    final model = FakeModel([
      call('ask_user', {'question': '要大份还是小份？'}),
      finish(),
    ]);

    final result = await agent(model).run('点一杯奶茶');

    expect(host.prompted, ['要大份还是小份？']);
    expect(model.prompts[1], contains('用户回答：大份'));
    expect(model.imageCounts, [0, 0]);
    expect(result.outcome, AgentOutcome.succeeded);
  });

  test('要用户亲自做的没人做，模型说成功也不算', () async {
    host.onPrompt = () async => null;
    final model = FakeModel([
      call('hand_over', {'reason': 'payment'}),
      finish(),
    ]);

    final result = await agent(model).run('买一个杯子');

    expect(result.outcome, AgentOutcome.needsUser);
  });

  test('用户不在时跳过这一项接着做，不再重复等，结束时交给用户', () async {
    // 原生层等到超时，关掉面板后返回 null。
    host.onPrompt = () async => null;
    host.screens.add(screen(1, [button(1, '确认支付')]));
    final model = FakeModel([
      call('ask_user', {'question': '发给哪个小王？'}),
      call('tap', {'element': 2, 'purpose': '付款'}),
      call('finish', {'success': false, 'summary': '还没发给小王'}),
    ]);

    final result = await agent(model).run('发给小王，再付款');

    expect(host.prompted, ['发给哪个小王？']);
    expect(host.performed, isEmpty);
    expect(model.prompts[1], contains('跳过这一项，先把别的做完'));
    expect(model.prompts[2], contains('用户没有回应，所以没有做'));
    expect(result.outcome, AgentOutcome.needsUser);
    expect(result.summary, '还没发给小王');
  });

  test('密码管理器在屏幕上时，只告诉模型名字', () async {
    host.screens.add(screen(1, [], sensitiveApp: '密码保险箱'));
    final model = FakeModel([finish()]);

    await agent(model).run('打开密码保险箱');

    expect(model.prompts.single, contains('屏幕上是「密码保险箱」'));
  });

  test('应用还没启动好时，多等一会儿再给模型看', () async {
    host.apps.add(AppInfo(packageName: 'com.android.settings', label: '设置'));
    host.screens.addAll([
      screen(1, [], packageName: robobeanPackage),
      screen(2, [], packageName: robobeanPackage),
      screen(3, [], packageName: ''),
      screen(4, [button(1, '显示和亮度')], packageName: 'com.android.settings'),
    ]);
    final model = FakeModel([
      call('open_app', {'app': '设置', 'purpose': '打开设置'}),
      finish(),
    ]);

    await agent(model).run('打开设置');

    expect(model.prompts[1], contains('显示和亮度'));
  });

  test('从别的应用里打开应用，还停在原来的界面时也多等一会儿', () async {
    host.apps.add(AppInfo(packageName: 'com.android.settings', label: '设置'));
    host.screens.addAll([
      screen(1, [button(1, '播放')], packageName: 'tv.danmaku.bili'),
      screen(2, [button(1, '播放')], packageName: 'tv.danmaku.bili'),
      screen(3, [button(1, '显示和亮度')], packageName: 'com.android.settings'),
    ]);
    final model = FakeModel([
      call('open_app', {'app': '设置', 'purpose': '打开设置'}),
      finish(),
    ]);

    await agent(model).run('打开设置');

    expect(model.prompts[1], contains('已打开 设置'));
    expect(model.prompts[1], contains('显示和亮度'));
  });

  test('应用一直没到前台，如实告诉模型', () async {
    host.apps.add(AppInfo(packageName: 'com.android.settings', label: '设置'));
    host.screens.add(
      screen(1, [button(1, '播放')], packageName: 'tv.danmaku.bili'),
    );
    final model = FakeModel([
      call('open_app', {'app': '设置', 'purpose': '打开设置'}),
      finish(),
    ]);

    await agent(model).run('打开设置');

    expect(model.prompts[1], contains('设置 没有到前台，现在前台是 tv.danmaku.bili'));
  });

  test('锁屏时直接停下交给用户，不请求模型', () async {
    host.screens.add(
      screen(1, [], packageName: 'com.android.systemui', locked: true),
    );
    final model = FakeModel([finish()]);

    final result = await agent(model).run('打开设置');

    expect(result.outcome, AgentOutcome.needsUser);
    expect(result.summary, contains('锁屏'));
    expect(model.prompts, isEmpty);
    expect(host.performed, isEmpty);
  });

  test('执行中途锁屏，下一步之前停下', () async {
    host.screens.addAll([
      screen(1, [button(1, '确定')]),
      screen(2, [], packageName: 'com.android.systemui', locked: true),
    ]);
    final model = FakeModel([
      call('tap', {'element': 1, 'purpose': '点确定'}),
      finish(),
    ]);

    final result = await agent(model).run('点确定');

    expect(result.outcome, AgentOutcome.needsUser);
    expect(model.prompts, hasLength(1));
  });

  test('停在机手包豆自己的界面上时，提示模型不要操作它', () async {
    host.screens.add(
      screen(1, [button(1, '运行任务')], packageName: robobeanPackage),
    );
    final model = FakeModel([finish()]);

    await agent(model).run('打开设置');

    expect(model.prompts.single, contains('这是机手包豆自己的界面'));
  });

  test('模型连续 3 次没有调用工具就放弃，并在提示里说明', () async {
    final model = FakeModel([
      const ChatResponse(message: AssistantMessage(content: '好的')),
    ]);

    final result = await agent(model).run('打开设置');

    expect(result.outcome, AgentOutcome.error);
    expect(model.prompts, hasLength(3));
    expect(model.prompts[1], contains('没有调用工具'));
  });

  test('翻到下一张是看右边的内容，上一张是看左边的', () async {
    host.screens.add(screen(1, [button(1, '照片')]));
    final model = FakeModel([
      call('scroll', {'direction': 'next', 'purpose': '看下一张'}),
      call('scroll', {'direction': 'previous', 'purpose': '看上一张'}),
      finish(),
    ]);

    await agent(model).run('翻照片');

    expect(host.performed.map((r) => r.direction), [
      ScrollDirection.right,
      ScrollDirection.left,
    ]);
  });

  test('没有的滚动方向不执行，告诉模型能用哪些', () async {
    host.screens.add(screen(1, [button(1, '照片')]));
    final model = FakeModel([
      call('scroll', {'direction': 'left', 'purpose': '看下一张'}),
      finish(),
    ]);

    await agent(model).run('翻照片');

    expect(host.performed, isEmpty);
    expect(model.prompts[1], contains('只能是 up、down、next、previous'));
  });

  test('输入后按回车，回车发给同一个输入框', () async {
    host.screens.add(
      screen(1, [element(1, 'edit', hint: '搜索', editable: true)]),
    );
    final model = FakeModel([
      call('type_text', {
        'element': 1,
        'text': 'Flutter 教程',
        'submit': true,
        'purpose': '搜索',
      }),
      finish(),
    ]);

    await agent(model).run('搜索 Flutter 教程');

    expect(host.performed.map((r) => r.type), [
      ActionType.setText,
      ActionType.imeEnter,
    ]);
    final enter = host.performed.last;
    expect(enter.elementId, 1);
    expect(enter.observationId, 1);
  });

  test('输入时按了停止，后面的回车不再发出', () async {
    late final PhoneAgent phoneAgent;
    host
      ..screens.add(screen(1, [element(1, 'edit', hint: '搜索', editable: true)]))
      ..onPerform = (request) {
        if (request.type == ActionType.setText) phoneAgent.cancel();
      };
    final model = FakeModel([
      call('type_text', {
        'element': 1,
        'text': '你好',
        'submit': true,
        'purpose': '发送',
      }),
    ]);

    phoneAgent = agent(model);
    final result = await phoneAgent.run('发一句你好');

    expect(result.outcome, AgentOutcome.cancelled);
    expect(host.performed.map((r) => r.type), [ActionType.setText]);
  });

  test('读应用列表时按了停止，不再打开应用，也不再读屏', () async {
    late final PhoneAgent phoneAgent;
    host
      ..apps.add(AppInfo(packageName: 'com.android.settings', label: '设置'))
      ..onCall = (method) {
        if (method == 'listLaunchableApps') phoneAgent.cancel();
      };
    phoneAgent = agent(
      FakeModel([
        call('open_app', {'app': '设置', 'purpose': '打开设置'}),
      ]),
    );

    final result = await phoneAgent.run('打开设置');

    expect(result.outcome, AgentOutcome.cancelled);
    expect(host.calls, ['observe', 'listLaunchableApps']);
  });

  test('编号填成了旁边的按钮：和照抄的文字对不上，不点', () async {
    host.screens.add(
      screen(1, [
        button(1, '发送'),
        button(2, '发送火花表情'),
        button(3, '王伟, ,周末还打球吗,12/28'),
      ]),
    );
    ChatResponse tap(int id, String label) =>
        call('tap', {'label': label, 'element': id, 'purpose': '点一下'});
    final model = FakeModel([
      tap(2, '发送'),
      tap(2, '发送火花表情'),
      // 只抄了开头，或者没抄，都不拦。点过之后编号接着往下数。
      tap(6, '王伟'),
      tap(9, ''),
      finish(),
    ]);

    await PhoneAgent(
      automation: Automation(host: host),
      model: model,
    ).run('测试');

    expect(model.prompts[1], contains('编号 2 是「发送火花表情」，不是「发送」'));
    expect(host.performed.map((r) => r.elementId), [2, 3, 3]);
  });

  test('点击默认先用控件动作，指定了才直接用手势，写错的不点', () async {
    host.screens.add(screen(1, [button(1, '步行')]));
    ChatResponse press(String name, int id, [String? method]) => call(name, {
      'label': '步行',
      'element': id,
      'method': ?method,
      'purpose': '切换到步行',
    });
    final model = FakeModel([
      press('tap', 1),
      press('tap', 2, 'gesture'),
      press('long_press', 3, 'gesture'),
      press('tap', 4, 'swipe'),
      finish(),
    ]);

    await agent(model).run('查步行路线');

    expect(host.performed.map((r) => (r.type, r.gesture)), [
      (ActionType.tap, false),
      (ActionType.tap, true),
      (ActionType.longPress, true),
    ]);
    expect(model.prompts[4], contains('没有 swipe 这种点法'));
  });

  test('自己没输入过，就不能放弃用户没保存的内容', () async {
    host.screens.add(
      screen(1, [
        element(1, 'text', text: '测试甲'),
        element(2, 'input', editable: true),
        button(3, '保存'),
        button(4, '放弃更改'),
      ]),
    );
    ChatResponse discard(int id) =>
        call('tap', {'label': '放弃更改', 'element': id, 'purpose': '退出'});
    ChatResponse type(int id) =>
        call('type_text', {'element': id, 'text': '已核对', 'purpose': '填写'});
    Future<List<int?>> tapped(String goal, List<ChatResponse> steps) async {
      host.performed.clear();
      await agent(FakeModel([...steps, finish()])).run(goal);
      return [
        for (final r in host.performed)
          if (r.type == ActionType.tap) r.elementId,
      ];
    }

    expect(await tapped('核对备注', [discard(4)]), isEmpty);
    // 自己写的可以不要；保存过之后，再看到的又是用户的了。
    expect(await tapped('核对备注', [type(2), discard(8)]), [4]);
    expect(
      await tapped('核对备注', [
        type(2),
        call('tap', {
          'label': '保存',
          'element': 7,
          'final_for': '测试甲',
          'purpose': '保存',
        }),
        discard(12),
      ]),
      [3],
    );
    expect(await tapped('打开测试甲，放弃修改', [discard(4)]), [4]);
    // 明说了不要丢，自己输入过也不行。
    expect(await tapped('核对备注，不要丢弃我的草稿', [type(2), discard(8)]), isEmpty);
    // 没输进去，不算输入过。
    host.rejects = ActionType.setText;
    expect(await tapped('核对备注', [type(2), discard(8)]), isEmpty);
  });

  test('只在别处搜索、输入过，也不能放弃用户没保存的内容', () async {
    Future<int> discardAfterTyping(String package, {String? hint}) async {
      host = FakeHost()
        ..screens.addAll([
          screen(1, packageName: package, [
            element(1, 'edit', hint: hint, editable: true),
          ]),
          screen(2, [button(1, '放弃更改')]),
        ]);
      automation = Automation(host: host);
      await agent(
        FakeModel([
          call('type_text', {'element': 1, 'text': '测试甲', 'purpose': '输入'}),
          call('tap', {'label': '放弃更改', 'element': 2, 'purpose': '退出'}),
          finish(),
        ]),
      ).run('核对备注');
      return host.performed.where((r) => r.type == ActionType.tap).length;
    }

    expect(await discardAfterTyping('com.other'), 0);
    expect(await discardAfterTyping('com.example', hint: '搜索日程'), 0);
    expect(await discardAfterTyping('com.example', hint: '备注'), 1);
  });

  test('保存时名字要核对得上，不能换成备注里的字，也不能干脆不写', () async {
    Future<int> save(List<String?> names, {bool title = false}) async {
      host = FakeHost()
        ..screens.add(
          screen(1, [
            if (title)
              element(1, 'edit', text: '测试甲', hint: '标题', editable: true),
            element(2, 'edit', text: '已核对', editable: true),
            button(3, '保存'),
          ]),
        );
      automation = Automation(host: host);
      await agent(
        FakeModel([
          for (final name in names)
            call('tap', {
              'label': '保存',
              'element': 3,
              'final_for': ?name,
              'purpose': '保存',
            }),
          finish(),
        ]),
      ).run('给测试甲的备注加上"已核对"');
      return host.performed.length;
    }

    expect(await save(['测试甲'], title: true), 1);
    expect(await save(['测试甲', '已核对', null]), 0);
    // 没说过这一下是对谁做的，不是每个"保存"都要写。
    expect(await save([null]), 1);
  });

  test('换成手势点也不能多发一次', () async {
    host.screens.add(
      screen(1, [element(1, 'text', text: '小王'), button(2, '发送')]),
    );
    ChatResponse send(int id, String method) => call('tap', {
      'label': '发送',
      'element': id,
      'method': method,
      'final_for': '小王',
      'purpose': '发送',
    });
    final model = FakeModel([send(2, 'auto'), send(4, 'gesture'), finish()]);

    await agent(model).run('给小王发一条消息');

    expect(host.performed.single.gesture, isFalse);
  });

  test('按名称打开应用', () async {
    host.apps.add(AppInfo(packageName: 'com.android.settings', label: '设置'));
    final model = FakeModel([
      call('open_app', {'app': '设置', 'purpose': '打开设置'}),
      finish(),
    ]);

    await agent(model).run('打开设置');

    expect(host.launched, ['com.android.settings']);
  });

  test('新建日程按当地时间解析，没给结束时间就是一小时后', () async {
    final model = FakeModel([
      call('create_calendar_event', {
        'title': '组会',
        'start': '2026-11-20T15:00',
        'purpose': '新建日程',
      }),
      finish(),
    ]);

    await agent(model).run('明天下午 3 点组会');

    final begin = DateTime(2026, 11, 20, 15).millisecondsSinceEpoch;
    final end = DateTime(2026, 11, 20, 16).millisecondsSinceEpoch;
    expect(host.systemCalls, ['insertCalendarEvent 组会 $begin $end']);
  });

  test('等模型回复时按停止，立即结束', () async {
    final model = FakeModel([])
      ..onChat = () => Completer<ChatResponse>().future;
    final phoneAgent = agent(model);

    final run = phoneAgent.run('打开设置');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    phoneAgent.cancel();
    final result = await run.timeout(const Duration(seconds: 1));

    expect(result.outcome, AgentOutcome.cancelled);
  });

  test('调用 look_at_screen 后，下一步附上截图', () async {
    host.screens.addAll([
      screen(1, [button(1, '确定')]),
      screen(2, [button(1, '取消')]),
    ]);
    final model = FakeModel([
      call('look_at_screen', {'purpose': '看看画面'}),
      finish(),
    ]);

    await agent(model).run('看看屏幕');

    expect(model.imageCounts, [0, 1]);
    expect(model.prompts[1], contains('附图是这一屏的截图'));
  });

  test('上一步之后界面没变化，下一步自动附截图', () async {
    host.screens.add(screen(1, [button(1, '确定')]));
    final model = FakeModel([
      call('tap', {'element': 1, 'purpose': '点确定'}),
      finish(),
    ]);

    await agent(model).run('点确定');

    expect(model.imageCounts, [0, 1]);
  });

  test('强制视觉模式每步都附截图', () async {
    host.screens.addAll([
      screen(1, [button(1, '确定')]),
      screen(2, [button(1, '取消')]),
    ]);
    final model = FakeModel([
      call('tap', {'element': 1, 'purpose': '点确定'}),
      finish(),
    ]);

    await agent(model, screenshots: ScreenshotMode.always).run('点确定');

    expect(model.imageCounts, [1, 1]);
  });

  test('旧截图留在过程里，总共超过 10 MB 时从最早的开始去掉', () async {
    host.onScreenshot = () async =>
        Screenshot(png: Uint8List(4 * 1024 * 1024), width: 1280, height: 2800);
    host.screens.addAll([
      for (var i = 1; i <= 5; i++) screen(i, [button(1, '第 $i 页')]),
    ]);
    final model = FakeModel([
      for (var i = 1; i <= 4; i++)
        call('tap', {'element': i, 'purpose': '下一页'}),
      finish(),
    ]);

    await agent(model, screenshots: ScreenshotMode.always).run('翻页');

    // 当前这一屏总是带图，前面的最多留 10 MB，也就是 2 张。
    expect(
      [
        for (final message in model.requests.last.whereType<UserMessage>())
          message.images.length,
      ],
      [0, 0, 1, 1, 1],
    );
  });

  test('截图期间按停止，不再请求模型', () async {
    host.onScreenshot = () => Completer<Screenshot>().future;
    final model = FakeModel([finish()]);

    final phoneAgent = agent(model, screenshots: ScreenshotMode.always);
    final run = phoneAgent.run('打开设置');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    phoneAgent.cancel();
    final result = await run.timeout(const Duration(seconds: 1));

    expect(result.outcome, AgentOutcome.cancelled);
    expect(model.prompts, isEmpty);
  });

  test('截图失败时这一步只用文字描述，任务照常进行', () async {
    host.onScreenshot = () => Future.error(
      PlatformException(code: 'screenshot_failed', message: '截图失败'),
    );
    final model = FakeModel([finish()]);

    final result = await agent(
      model,
      screenshots: ScreenshotMode.always,
    ).run('打开设置');

    expect(result.outcome, AgentOutcome.succeeded);
    expect(model.imageCounts, [0]);
  });

  test('关闭截图时从不附图，look_at_screen 也拿不到截图', () async {
    host.screens.add(screen(1, [button(1, '确定')]));
    final model = FakeModel([
      call('look_at_screen', {'purpose': '看看画面'}),
      finish(),
    ]);

    await agent(model, screenshots: ScreenshotMode.never).run('看看屏幕');

    expect(model.imageCounts, [0, 0]);
    expect(model.prompts[1], contains('这次任务不附截图'));
  });

  test('模型没标记能看图时，强制视觉模式也不截图', () async {
    final model = FakeModel([finish()])..vision = false;

    await agent(model, screenshots: ScreenshotMode.always).run('打开设置');

    expect(model.imageCounts, [0]);
    expect(host.calls, isNot(contains('screenshot')));
    expect(logs, contains(contains('这次只用 UI 树')));
  });

  test('matchApp 依次按包名、完整名称、开头、包含查找', () {
    final apps = [
      AppInfo(packageName: 'tv.danmaku.bili', label: '哔哩哔哩'),
      AppInfo(packageName: 'com.android.settings', label: '设置'),
      AppInfo(packageName: 'com.example.settingsplus', label: '设置助手'),
    ];

    expect(matchApp(apps, 'com.android.settings')?.label, '设置');
    expect(matchApp(apps, '设置')?.packageName, 'com.android.settings');
    expect(matchApp(apps, '哔哩')?.packageName, 'tv.danmaku.bili');
    expect(matchApp(apps, '助手')?.packageName, 'com.example.settingsplus');
    expect(matchApp(apps, '微信'), isNull);
  });

  test('matchApp 认得系统应用的其他叫法，没有时才找名字里带这个词的应用', () {
    final cloud = AppInfo(packageName: 'com.example.cloud', label: '云相册');
    final gallery = AppInfo(packageName: 'com.hihonor.photos', label: '图库');

    expect(matchApp([cloud, gallery], '相册'), gallery);
    expect(matchApp([cloud], '相册'), cloud);
  });
}
