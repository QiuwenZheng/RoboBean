import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:andrent/core/agent/phone_agent.dart';
import 'package:andrent/core/llm/chat_types.dart';
import 'package:andrent/core/platform/automation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_host.dart';

/// 按顺序给出预先写好的回复，用完后一直重复最后一个，并记下每次收到的提示词和图片张数。
class FakeModel implements ChatModel {
  FakeModel(this.replies);

  final List<ChatResponse> replies;
  final prompts = <String>[];
  final imageCounts = <int>[];
  Future<ChatResponse> Function()? onChat;
  var _next = 0;

  @override
  Future<ChatResponse> chat(
    List<ChatMessage> messages, {
    List<ToolSpec> tools = const [],
    bool requireTool = false,
    Future<void>? cancel,
  }) async {
    final last = messages.last as UserMessage;
    prompts.add(last.content);
    imageCounts.add(last.images.length);
    final onChat = this.onChat;
    if (onChat != null) return onChat();
    return replies[min(_next++, replies.length - 1)];
  }
}

ChatResponse call(String name, Map<String, dynamic> args) => ChatResponse(
  message: AssistantMessage(
    toolCalls: [ToolCall(id: 'call', name: name, arguments: jsonEncode(args))],
  ),
  usage: const ChatUsage(promptTokens: 100, completionTokens: 10),
);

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

  test('点击模型选中的元素，界面变化后记进历史，再按 finish 结束', () async {
    host.screens.addAll([
      screen(1, [button(1, '显示和亮度')]),
      screen(2, [button(1, '深色模式')]),
    ]);
    final model = FakeModel([
      call('tap', {'element': 1, 'purpose': '打开显示设置'}),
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
    expect(model.prompts[1], contains('步骤 1｜tap [1]「显示和亮度」 → 成功（控件动作），界面已变化'));
    expect(
      host.calls,
      containsAllInOrder(['hideOverlay', 'stopForegroundRun']),
    );
  });

  test('屏幕上没有的元素编号不会执行，并告诉模型', () async {
    host.screens.add(screen(1, [button(1, '确定')]));
    final model = FakeModel([
      call('tap', {'element': 99, 'purpose': '点一下'}),
      finish(),
    ]);

    await agent(model).run('随便点点');

    expect(host.performed, isEmpty);
    expect(model.prompts[1], contains('没有编号为 99 的元素'));
  });

  test('同一个动作连续 3 次界面都没变化，就停下来交给用户', () async {
    host.screens.add(screen(1, [button(1, '确定')]));
    final model = FakeModel([
      call('tap', {'element': 1, 'purpose': '点确定'}),
    ]);

    final result = await agent(model).run('点确定');

    expect(result.outcome, AgentOutcome.needsUser);
    expect(host.performed, hasLength(3));
  });

  test('在两个界面之间来回兜圈子：第 3 次提醒模型，第 5 次停下', () async {
    final a = screen(1, [button(1, '查看详情')]);
    final b = screen(2, [button(1, '返回列表')]);
    host.screens.addAll([for (var i = 0; i < 12; i++) i.isEven ? a : b]);
    final model = FakeModel([
      call('tap', {'element': 1, 'purpose': '来回点'}),
    ]);

    final result = await agent(model).run('看一眼详情');

    expect(result.outcome, AgentOutcome.needsUser);
    // 在界面 a 上第 5 次点击发生在第 9 步。
    expect(host.performed, hasLength(9));
    expect(model.prompts.any((p) => p.contains('完全相同的操作')), isTrue);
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

  test('停在 Andrent 自己的界面上时，提示模型不要操作它', () async {
    host.screens.add(
      screen(1, [button(1, '运行任务')], packageName: andrentPackage),
    );
    final model = FakeModel([finish()]);

    await agent(model).run('打开设置');

    expect(model.prompts.single, contains('这是 Andrent 自己的界面'));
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

  test('输入后按回车，回车发给同一个输入框', () async {
    host.screens.add(screen(1, [button(1, '搜索框')]));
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
    host
      ..screens.add(screen(1, [button(1, '搜索框')]))
      ..onPerform = (request) {
        if (request.type == ActionType.setText) automation.onStopRequested();
      };
    final model = FakeModel([
      call('type_text', {
        'element': 1,
        'text': '你好',
        'submit': true,
        'purpose': '发送',
      }),
    ]);

    final result = await agent(model).run('发一句你好');

    expect(result.outcome, AgentOutcome.cancelled);
    expect(host.performed.map((r) => r.type), [ActionType.setText]);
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

  test('等模型回复时按停止，立即结束并清理', () async {
    final model = FakeModel([])
      ..onChat = () => Completer<ChatResponse>().future;
    final phoneAgent = agent(model);

    final run = phoneAgent.run('打开设置');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    automation.onStopRequested();
    final result = await run.timeout(const Duration(seconds: 1));

    expect(result.outcome, AgentOutcome.cancelled);
    expect(
      host.calls,
      containsAllInOrder(['hideOverlay', 'stopForegroundRun']),
    );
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

  test('强制视觉模式每步都附截图，可以按截图坐标点击', () async {
    final model = FakeModel([
      call('tap', {
        'point': [500, 250],
        'purpose': '点图标',
      }),
      finish(),
    ]);

    await agent(model, screenshots: ScreenshotMode.always).run('点图标');

    expect(model.imageCounts, [1, 1]);
    final tap = host.performed.single;
    // 假屏幕是 1080×2400。
    expect((tap.x, tap.y, tap.elementId), (540.0, 600.0, null));
  });

  test('这一步没有截图时，不按坐标点击', () async {
    final model = FakeModel([
      call('tap', {
        'point': [500, 250],
        'purpose': '点图标',
      }),
      finish(),
    ]);

    await agent(model).run('点图标');

    expect(host.performed, isEmpty);
    expect(model.prompts[1], contains('先调用 look_at_screen'));
  });

  test('截图期间按停止，不再请求模型', () async {
    host.onScreenshot = () => Completer<Screenshot>().future;
    final model = FakeModel([finish()]);

    final run = agent(model, screenshots: ScreenshotMode.always).run('打开设置');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    automation.onStopRequested();
    final result = await run.timeout(const Duration(seconds: 1));

    expect(result.outcome, AgentOutcome.cancelled);
    expect(model.prompts, isEmpty);
  });

  test('模型回复期间点击位置弹出了新控件，不按旧坐标点击', () async {
    host.screens.addAll([
      screen(1, []),
      // 模型看截图时那里什么都没有，回复后弹出了"删除"按钮（0,0–100,50）。
      screen(2, [button(1, '删除')]),
    ]);
    final model = FakeModel([
      call('tap', {
        'point': [50, 10],
        'purpose': '点左上角',
      }),
      finish(),
    ]);

    await agent(model, screenshots: ScreenshotMode.always).run('点左上角');

    expect(host.performed, isEmpty);
    expect(model.prompts[1], contains('这个位置的内容变了'));
  });

  test('坐标按屏幕内的像素核对：x=1000 落在右边缘，那里新出现的控件也算', () async {
    host.screens.addAll([
      screen(1, []),
      screen(2, [
        button(1, '删除')
          ..left = 1000
          ..right = 1080,
      ]),
    ]);
    final model = FakeModel([
      call('tap', {
        'point': [1000, 10],
        'purpose': '点右上角',
      }),
      finish(),
    ]);

    await agent(model, screenshots: ScreenshotMode.always).run('点右上角');

    expect(host.performed, isEmpty);
  });

  test('模型回复期间转了屏，不按旧坐标点击', () async {
    host.screens.addAll([
      screen(1, []),
      screen(2, [])
        ..screenWidth = 2400
        ..screenHeight = 1080,
    ]);
    final model = FakeModel([
      call('tap', {
        'point': [500, 250],
        'purpose': '点画面',
      }),
      finish(),
    ]);

    await agent(model, screenshots: ScreenshotMode.always).run('点画面');

    expect(host.performed, isEmpty);
  });

  test('截图失败时这一步只用文字描述，任务照常进行', () async {
    host.onScreenshot = () =>
        Future.error(PlatformException(code: 'screenshot_failed', message: '截图失败'));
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
}
