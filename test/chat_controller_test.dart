import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:robobean/core/agent/phone_agent.dart' show robobeanPackage;
import 'package:robobean/core/agent/phone_task.dart';
import 'package:robobean/core/agent/run_record.dart';
import 'package:robobean/core/llm/chat_types.dart';
import 'package:robobean/core/llm/model_catalog.dart';
import 'package:robobean/core/platform/automation.dart';
import 'package:robobean/core/storage/database.dart';
import 'package:robobean/core/storage/image_store.dart';
import 'package:robobean/features/chat/chat_controller.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart' show XFile;

import 'support/fake_chat.dart';
import 'support/fake_host.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase database;
  late StreamModel model;
  late ProviderContainer container;
  late ImageStore images;
  late FakeCatalog catalog;
  late FakeHost host;
  late Automation automation;

  ChatController controller() =>
      container.read(chatControllerProvider.notifier);

  Future<XFile> photo() async => XFile(
    (File(
      '${(await Directory.systemTemp.createTemp('robobean')).path}/photo.jpg',
    )..writeAsBytesSync([0xFF, 0xD8, 0xFF, 1])).path,
  );

  /// 等到最后一条回复生成结束、写进数据库。
  Future<List<Message>> settled() async {
    final id = (await container.read(currentConversationProvider.future))!;
    return database
        .watchMessages(id)
        .firstWhere((m) => m.last.status != MessageStatus.streaming);
  }

  /// 发消息，等到请求发给模型，或者没走到请求就结束了。
  Future<void> send(String text, {List<XFile> images = const []}) {
    final requested = model.requested.future;
    return Future.any([controller().send(text, images: images), requested]);
  }

  String describe(ChatMessage m) => switch (m) {
    UserMessage(:final content) => 'user:$content',
    AssistantMessage(:final content, :final toolCalls) =>
      'assistant:$content${toolCalls.map((c) => c.name).join()}',
    ToolMessage(:final toolCallId, :final content) =>
      'tool:$toolCallId:$content',
    _ => '$m',
  };

  setUp(() async {
    database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await addDefaultModel(database);
    model = StreamModel();
    images = ImageStore(await Directory.systemTemp.createTemp('robobean'));
    catalog = FakeCatalog(database, model);
    host = FakeHost();
    automation = Automation(host: host);
    container = ProviderContainer.test(
      overrides: [
        databaseProvider.overrideWithValue(database),
        modelCatalogProvider.overrideWithValue(catalog),
        imageStoreProvider.overrideWith((ref) async => images),
        automationProvider.overrideWithValue(automation),
      ],
    );
  });

  test('发图片：存进图片目录；能看图的模型收到图片，换成不能看图的模型后只收到文字说明', () async {
    model.vision = true;

    await send('这是什么', images: [await photo()]);

    final sent = model.requests.single.single as UserMessage;
    expect(sent.images.single, [0xFF, 0xD8, 0xFF, 1]);
    await model.reply.close();
    final saved = (await settled()).first.images.single;
    expect(images.file(saved).readAsBytesSync(), [0xFF, 0xD8, 0xFF, 1]);

    model.vision = false;
    await send('再说说');
    expect(model.requests.last.map(describe), [
      'user:[1 张图片]\n这是什么',
      'user:再说说',
    ]);
    expect((model.requests.last.first as UserMessage).images, isEmpty);
  });

  test('存图片期间切到别的会话，消息还是发到点发送时的会话', () async {
    final a = await database.createConversation('A');
    final b = await database.createConversation('B');
    // 等启动时打开最近会话（B）的那次读取结束，再切到 A。
    await container.read(currentConversationProvider.future);
    final current = container.read(currentConversationProvider.notifier);
    current.open(a);

    final sending = send('这是什么', images: [await photo()]);
    current.open(b);
    await sending;

    expect((await database.messagesOf(a)).map((m) => m.content), ['这是什么', '']);
    expect(await database.messagesOf(b), isEmpty);
    // 发完不把用户拉回 A。
    expect(await container.read(currentConversationProvider.future), b);
  });

  test('存图片失败时抛出异常，之后还能接着发', () async {
    await expectLater(
      controller().send('看图', images: [XFile('不存在.jpg')]),
      throwsA(isA<FileSystemException>()),
    );

    await send('在吗');
    expect(model.requests.single.map(describe), ['user:在吗']);
  });

  test('准备阶段（读 API Key 时）点停止，准备完不发请求', () async {
    final started = Completer<void>();
    final release = Completer<void>();
    catalog.loading = () {
      started.complete();
      return release.future;
    };
    final sending = controller().send('你好');
    await started.future;
    expect(
      container.read(chatControllerProvider)?.status,
      MessageStatus.streaming,
    );

    controller().stop();
    release.complete();
    await sending;
    expect(model.requests, isEmpty);
    expect((await settled()).last.status, MessageStatus.stopped);

    catalog.loading = () async {};
    await send('在吗');
    expect(model.requests, hasLength(1));
  });

  test('发送后流式生成，结束时把内容和思考写进数据库；下一轮带上历史', () async {
    await send('你好');
    expect(
      container.read(chatControllerProvider)?.status,
      MessageStatus.streaming,
    );
    model.reply
      ..add(const ChatDelta(reasoning: '想一想'))
      ..add(const ChatDelta(content: '你好，'))
      ..add(const ChatDelta(content: '有什么事？'));
    await model.reply.close();

    final messages = await settled();
    expect(messages.last.content, '你好，有什么事？');
    expect(messages.last.reasoning, '想一想');
    expect(messages.last.model, 'flash');
    expect(container.read(chatControllerProvider)?.status, MessageStatus.done);

    await send('讲个笑话');
    expect(model.requests.last.map(describe), [
      'user:你好',
      'assistant:你好，有什么事？',
      'user:讲个笑话',
    ]);
  });

  test('停止时中断请求，保留已生成的部分', () async {
    await send('写一篇长文');
    var cancelled = false;
    model.reply.onCancel = () => cancelled = true;
    model.reply.add(const ChatDelta(content: '第一段'));
    await Future<void>.delayed(Duration.zero);

    controller().stop();

    final messages = await settled();
    expect(cancelled, isTrue);
    expect(messages.last.status, MessageStatus.stopped);
    expect(messages.last.content, '第一段');
  });

  test('生成途中控制器被销毁：中断请求，也不再刷新界面', () async {
    await send('写一篇长文');
    model.reply.add(const ChatDelta(content: '第一段'));
    await Future<void>.delayed(Duration.zero);

    container.dispose();

    // 刷新界面的定时器是 50 毫秒，没取消的话会在销毁后更新状态而报错。
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(model.reply.hasListener, isFalse);
  });

  test('出错时保留已生成的部分并记下错误；出错的回复不进下一轮的历史', () async {
    await send('你好');
    model.reply
      ..add(const ChatDelta(content: '半截'))
      ..addError(const LlmException('额度不足', statusCode: 402));
    final failed = (await settled()).last;
    expect(failed.status, MessageStatus.error);
    expect(failed.content, '半截');
    expect(failed.error, 'HTTP 402：额度不足');

    await send('在吗');
    expect(model.requests.last.map(describe), ['user:你好', 'user:在吗']);
  });

  test('重新生成删掉原回复再请求；连点只生成一条', () async {
    await send('你好');
    await model.reply.close();
    final first = (await settled()).last;

    final requested = model.requested.future;
    unawaited(controller().regenerate(first));
    unawaited(controller().regenerate(first));
    await requested;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(model.requests, hasLength(2));
    expect(model.requests.last.map(describe), ['user:你好']);
    model.reply.add(const ChatDelta(content: '你好！'));
    await model.reply.close();

    final messages = await settled();
    expect(messages.map((m) => m.content), ['你好', '你好！']);
  });

  test('模型调用 operate_phone：执行任务、逐步存库，把结果交给模型写最后的回复', () async {
    host.screens.addAll([
      screen(1, [button(1, '显示和亮度')]),
      screen(2, [button(1, '深色模式')]),
    ]);
    final replies = [
      toolReply('tap', {'element': 1, 'purpose': '打开显示设置'}),
      toolReply('finish', {'success': true, 'summary': '深色模式已打开'}),
    ];
    model.onChat = () async => replies.removeAt(0);

    await send('打开深色模式');
    final again = model.requested.future;
    model.reply
      ..add(const ChatDelta(reasoning: '要操作手机'))
      ..add(operatePhone());
    await model.reply.close();
    await again;

    expect(model.requests.last.map(describe), [
      'user:打开深色模式',
      'assistant:operate_phone',
      allOf(startsWith('tool:call_1:成功：深色模式已打开\n'), contains('stay_in_app')),
    ]);
    // 请求带工具时，DeepSeek 要求把思考传回去。
    expect(model.requests.last[1].toJson()['reasoning_content'], '要操作手机');
    // 模型可能接着操作或者决定留在当前页面，所以还占着手机。
    expect(host.launched, isEmpty);
    expect(host.calls, isNot(contains('stopForegroundRun')));
    expect(
      container.read(chatControllerProvider)?.status,
      MessageStatus.streaming,
    );

    model.reply.add(const ChatDelta(content: '好了'));
    await model.reply.close();
    final messages = await settled();
    expect(messages.map((m) => m.role.name), [
      'user',
      'assistant',
      'tool',
      'assistant',
    ]);
    await Future<void>.delayed(Duration.zero);
    expect(host.launched, [robobeanPackage]);
    expect(
      host.calls,
      containsAllInOrder(['hideOverlay', 'stopForegroundRun']),
    );

    final run = (await database.watchRun(messages[2].id).first)!;
    expect(run.outcome, AgentOutcome.succeeded);
    final steps = await database.watchSteps(run.id).first;
    expect(steps.map((s) => '${s.purpose} ${s.result} ${s.changed}'), [
      '打开显示设置 成功（控件动作） true',
      '深色模式已打开 null null',
    ]);
    // 只有结束那一步补了截图，删会话时一起删。
    expect(host.calls.where((c) => c.contains('screenshot')), [
      'clean screenshot',
    ]);
    expect(steps.first.screenshot, isNull);
    expect(await images.read(steps.last.screenshot!), hasLength(1));
    expect(await database.deleteConversation(messages.first.conversationId), [
      steps.last.screenshot,
    ]);
    expect(await database.watchSteps(run.id).first, isEmpty);
  });

  test('子 Agent 拿到的是用户原话，加上模型的补充和这一轮已经做过的事', () async {
    model.onChat = () async =>
        toolReply('finish', {'success': true, 'summary': '闹钟已设好'});
    await send('设 7 点的闹钟，再给他发短信');
    for (final delta in [operatePhone(), operatePhone(context: '他是小王')]) {
      final again = model.requested.future;
      model.reply.add(delta);
      await model.reply.close();
      await again;
    }
    await model.reply.close();

    final goals = [
      for (final m in await settled())
        if (m.role == MessageRole.tool)
          (await database.watchRun(m.id).first)!.goal,
    ];
    expect(goals, [
      '设 7 点的闹钟，再给他发短信',
      '设 7 点的闹钟，再给他发短信\n补充信息：他是小王\n前面已经操作过，做好的不要再做：成功：闹钟已设好',
    ]);
  });

  test('用户说"继续"：带上之前的原话、限制和已经点过的', () async {
    Future<void> operate(String text, {bool? resume}) async {
      await send(text);
      final again = model.requested.future;
      model.reply.add(operatePhone(resume: resume));
      await model.reply.close();
      await again;
      await model.reply.close();
      await settled();
    }

    model.onChat = () async =>
        toolReply('finish', {'success': false, 'summary': '写好了小王的'});
    await operate('给每个人写一条消息，先不要发送');
    await operate('继续', resume: true);

    final last = (await settled()).lastWhere((m) => m.role == MessageRole.tool);
    final run = (await database.watchRun(last.id).first)!;
    expect(
      run.goal,
      '继续\n这是接着做之前的任务。用户之前说：给每个人写一条消息，先不要发送\n'
      '上次的结果是失败：写好了小王的',
    );
    final record = RunRecord.fromJson(
      jsonDecode(run.record!) as Map<String, dynamic>,
    );
    expect(record.requests, ['给每个人写一条消息，先不要发送', '继续']);
  });

  test('模型调用 stay_in_app：回复写完后留在当前页面；这时点停止还是回聊天', () async {
    model.onChat = () async =>
        toolReply('finish', {'success': true, 'summary': '视频已打开'});
    Future<void> openVideo() async {
      await send('打开第一个视频');
      for (final delta in [operatePhone(), stayInApp]) {
        final again = model.requested.future;
        model.reply.add(delta);
        await model.reply.close();
        await again;
      }
    }

    await openVideo();
    model.reply.add(const ChatDelta(content: '打开了'));
    await model.reply.close();
    expect((await settled()).last.content, '打开了');
    await Future<void>.delayed(Duration.zero);
    expect(host.launched, isEmpty);
    expect(host.calls.last, 'stopForegroundRun');

    await openVideo();
    automation.onStopRequested();
    expect((await settled()).last.status, MessageStatus.stopped);
    await Future<void>.delayed(Duration.zero);
    expect(host.launched, [robobeanPackage]);
  });

  test('任务执行中在悬浮条上点停止：停掉任务，不再请求模型；下一轮历史仍然完整', () async {
    final acting = Completer<void>();
    model.onChat = () {
      acting.complete();
      return Completer<ChatResponse>().future;
    };
    await send('打开深色模式');
    model.reply.add(operatePhone());
    await model.reply.close();
    await acting.future;

    automation.onStopRequested();

    final stopped = (await settled()).last;
    expect(stopped.role, MessageRole.tool);
    expect(stopped.status, MessageStatus.stopped);
    expect(
      (await database.watchRun(stopped.id).first)?.outcome,
      AgentOutcome.cancelled,
    );
    expect(model.requests, hasLength(1));
    await Future<void>.delayed(Duration.zero);
    expect(host.launched, [robobeanPackage]);

    await send('算了');
    expect(model.requests.last.map(describe), [
      'user:打开深色模式',
      'assistant:operate_phone',
      startsWith('tool:call_1:已停止：用户停止了任务\n'),
      'user:算了',
    ]);
  });

  test('收尾的每一步都出错：互不影响，不算发送失败，手机也照样放开', () async {
    const ending = ['launchApp', 'hideOverlay', 'stopForegroundRun'];
    host.onCall = (method) {
      if (ending.contains(method)) throw PlatformException(code: 'boom');
    };
    model.onChat = () async =>
        toolReply('finish', {'success': true, 'summary': '深色模式已打开'});
    final requested = model.requested.future;
    final sending = controller().send('打开深色模式');
    await requested;
    final again = model.requested.future;
    model.reply.add(operatePhone());
    await model.reply.close();
    await again;
    await model.reply.close();
    // 抛出异常的话，界面会提示发送失败，还把草稿放回输入框，用户重发就会再做一遍。
    await sending;

    expect(host.calls, containsAllInOrder(ending));
    expect(container.read(phoneTaskProvider), isNull);
  });

  test('任务刚要开始时点停止：不读屏，直接收尾', () async {
    host.onCall = (method) {
      if (method == 'startForegroundRun') controller().stop();
    };
    await send('打开深色模式');
    model.reply.add(operatePhone());
    await model.reply.close();

    final stopped = (await settled()).last;
    expect(stopped.status, MessageStatus.stopped);
    expect(
      (await database.watchRun(stopped.id).first)?.outcome,
      AgentOutcome.cancelled,
    );
    await Future<void>.delayed(Duration.zero);
    expect(host.calls, [
      'startForegroundRun',
      'launchApp',
      'hideOverlay',
      'stopForegroundRun',
    ]);
  });

  test('整轮回复结束后打印用时：主对话和子 Agent 按顺序记，用量合在一起', () async {
    final original = debugPrint;
    addTearDown(() => debugPrint = original);
    final printed = <String>[];
    debugPrint = (message, {wrapWidth}) => printed.add(message!);
    model.onChat = () async =>
        toolReply('finish', {'success': true, 'summary': '深色模式已打开'});
    final requested = model.requested.future;
    final sending = controller().send('打开深色模式');
    await requested;
    final again = model.requested.future;
    model.reply.add(operatePhone());
    await model.reply.close();
    await again;
    model.reply.add(const ChatDelta(usage: ChatUsage(promptTokens: 7)));
    await model.reply.close();
    await sending;

    final [total, ...events] = printed.single.split('\n');
    expect(total, contains('输入 107（'));
    expect(events.map((e) => e.replaceFirst(RegExp(r'^\d+( \+\d+)? '), '')), [
      '主对话模型',
      '读屏',
      '子 Agent 模型',
      '▶ finish',
      '截图',
      '主对话模型',
      '收尾',
    ]);
  });

  test('无障碍服务没开时不启动任务，把原因告诉模型', () async {
    host.connected = false;
    await send('打开深色模式');
    final again = model.requested.future;
    model.reply.add(operatePhone());
    await model.reply.close();
    await again;

    expect(describe(model.requests.last.last), contains('无障碍服务没有开启'));
    expect(host.calls, isEmpty);
  });

  test('没有默认模型时记成出错的回复，加上模型后还能接着发', () async {
    await database.deleteModel((await database.defaultModel())!.model.id);

    await send('你好');
    final failed = (await settled()).last;
    expect(failed.status, MessageStatus.error);
    expect(failed.error, '还没有默认模型，先到设置里添加服务商和模型');

    await addDefaultModel(database);
    await send('再试一次');
    expect(model.requests.single.map(describe), ['user:你好', 'user:再试一次']);
  });
}
