import 'dart:io';

import 'package:robobean/core/storage/database.dart';
import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase database;

  setUp(() => database = AppDatabase(NativeDatabase.memory()));
  tearDown(() => database.close());

  test('添加模型时跳过已有的，第一个加进来的模型成为默认模型', () async {
    final id = await database.saveProvider(
      name: ' DeepSeek ',
      baseUrl: 'https://api.deepseek.com',
    );

    await database.addModels(id, ['deepseek-flash', 'deepseek-pro']);
    await database.addModels(id, ['deepseek-flash', 'deepseek-chat']);

    final models = await database.watchModels(id).first;
    expect(models.map((m) => m.modelId), [
      'deepseek-chat',
      'deepseek-flash',
      'deepseek-pro',
    ]);
    final defaultModel = await database.defaultModel();
    expect(defaultModel?.model.modelId, 'deepseek-flash');
    expect(defaultModel?.provider.name, 'DeepSeek');
  });

  test('删除服务商会连带删除它的模型，默认模型随之失效', () async {
    final id = await database.saveProvider(
      name: 'DeepSeek',
      baseUrl: 'https://api.deepseek.com',
    );
    await database.addModels(id, ['deepseek-flash']);
    // 界面上监听着的默认模型也要跟着变成空，不能还显示已删掉的模型。
    final watched = expectLater(
      database.watchDefaultModel().map((m) => m?.model.modelId),
      emitsInOrder(['deepseek-flash', null]),
    );

    await database.deleteProvider(id);

    await watched;
    expect(await database.watchAllModels().first, isEmpty);
    expect(await database.defaultModel(), isNull);
  });

  test('可以改默认模型和看图能力', () async {
    final deepseek = await database.saveProvider(
      name: 'DeepSeek',
      baseUrl: 'https://api.deepseek.com',
    );
    final other = await database.saveProvider(
      name: 'OpenRouter',
      baseUrl: 'https://openrouter.ai/api/v1',
    );
    await database.addModels(deepseek, ['deepseek-flash']);
    await database.addModels(other, ['qwen-vl']);
    final qwen = (await database.watchModels(other).first).single;

    await database.setDefaultModel(qwen.id);
    await database.setVision(qwen.id, true);

    final defaultModel = await database.defaultModel();
    expect(defaultModel?.model.modelId, 'qwen-vl');
    expect(defaultModel?.model.vision, isTrue);
    expect(defaultModel?.provider.baseUrl, 'https://openrouter.ai/api/v1');
  });

  test('修改服务商不会新建一条', () async {
    final id = await database.saveProvider(
      name: 'DeepSeek',
      baseUrl: 'https://api.deepseek.com',
    );

    await database.saveProvider(
      id: id,
      name: 'DeepSeek 官方',
      baseUrl: 'https://api.deepseek.com/v1',
    );

    final providers = await database.watchProviders().first;
    expect(providers.single.name, 'DeepSeek 官方');
    expect(providers.single.baseUrl, 'https://api.deepseek.com/v1');
  });

  test('最近的会话是最后一条消息所在的会话', () async {
    expect(await database.latestConversationId(), isNull);
    final first = await database.createConversation('一');
    final second = await database.createConversation('二');
    await database.addMessage(userMessage(second, '你好'));
    await database.addMessage(userMessage(first, '在吗'));

    expect(await database.latestConversationId(), first);
  });

  test('会话列表按最后一条消息排序；搜索标题和消息内容，% 按原样匹配', () async {
    final trip = await database.createConversation('周末去哪玩');
    final flutter = await database.createConversation('学 Flutter');
    final discount = await database.createConversation('算折扣');
    await database.addMessage(userMessage(trip, '想去爬山'));
    await database.addMessage(userMessage(discount, '打 8 折是 80% 吗'));
    await database.addMessage(userMessage(flutter, 'Widget 是什么'));
    // 工具结果界面上不显示，搜不到。
    await database.addMessage(
      userMessage(
        flutter,
        '爬山路线已打开',
      ).copyWith(role: const Value(MessageRole.tool)),
    );
    Future<List<String>> titles([String keyword = '']) async => [
      for (final c in await database.watchConversations(keyword).first) c.title,
    ];

    expect(await titles(), ['学 Flutter', '算折扣', '周末去哪玩']);
    expect(await titles('爬山'), ['周末去哪玩']);
    expect(await titles('flutter'), ['学 Flutter']);
    expect(await titles('0%'), ['算折扣']);
    expect(await titles('%'), ['算折扣']);
  });

  test('重命名会话；删除会话连带删除它的消息，并返回消息里的图片', () async {
    final id = await database.createConversation('旧标题');
    await database.addMessage(userMessage(id, '你好'));
    await database.addMessage(
      userMessage(id, '看图').copyWith(images: const Value(['a.jpg', 'b.png'])),
    );

    await database.renameConversation(id, ' 新标题 ');
    expect((await database.watchConversation(id).first)?.title, '新标题');
    expect((await database.messagesOf(id)).first.images, isEmpty);

    expect(await database.deleteConversation(id), ['a.jpg', 'b.png']);
    expect(await database.watchConversation(id).first, isNull);
    expect(await database.messagesOf(id), isEmpty);
  });

  test('重新打开数据库时，生成到一半的回复改为已停止，执行到一半的任务改为已中断', () async {
    // setUp 里的内存数据库还开着，这里再开两个是有意的。
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final file = File(
      '${(await Directory.systemTemp.createTemp('robobean')).path}/db.sqlite',
    );
    final before = AppDatabase(NativeDatabase(file));
    final conversation = await before.createConversation('t');
    final message = await before.addMessage(
      MessagesCompanion.insert(
        conversationId: conversation,
        role: MessageRole.assistant,
        status: MessageStatus.streaming,
      ),
    );
    await before.startRun(message.id, '打开深色模式', '{}');
    await before.close();

    final after = AppDatabase(NativeDatabase(file));
    addTearDown(after.close);
    final messages = await after.messagesOf(conversation);
    expect(messages.single.status, MessageStatus.stopped);
    expect(
      (await after.watchRun(message.id).first)?.outcome,
      AgentOutcome.interrupted,
    );
  });

  test('从第 4 版升级：任务表加上记录这一列，原来的任务还在', () async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final file = File(
      '${(await Directory.systemTemp.createTemp('robobean')).path}/db.sqlite',
    );
    final before = AppDatabase(NativeDatabase(file));
    final message = await before.addMessage(
      userMessage(await before.createConversation('t'), '打开深色模式'),
    );
    await before.startRun(message.id, '打开深色模式', '{}');
    // 退回第 4 版的样子。
    await before.customStatement('ALTER TABLE agent_runs DROP COLUMN record');
    await before.customStatement('PRAGMA user_version = 4');
    await before.close();

    final after = AppDatabase(NativeDatabase(file));
    addTearDown(after.close);
    final run = await after.watchRun(message.id).first;
    expect(run?.goal, '打开深色模式');
    expect(run?.record, isNull);
    await after.saveRecord(run!.id, '{"a":1}');
    expect((await after.watchRun(message.id).first)?.record, '{"a":1}');
  });

  test('接着做时只找同一个会话里的上一次任务', () async {
    Future<int> message(int conversation) async =>
        (await database.addMessage(userMessage(conversation, 'x'))).id;
    final mine = await database.createConversation('a');
    final other = await database.createConversation('b');
    await database.startRun(await message(mine), '第一次', '{}');
    await database.startRun(await message(mine), '第二次', '{}');
    await database.startRun(await message(other), '别的会话', '{}');

    final next = await message(mine);
    expect((await database.previousRun(next))?.goal, '第二次');
    expect(
      await database.previousRun(
        await message(await database.createConversation('c')),
      ),
      isNull,
    );
  });
}

MessagesCompanion userMessage(int conversationId, String content) =>
    MessagesCompanion.insert(
      conversationId: conversationId,
      role: MessageRole.user,
      content: Value(content),
      status: MessageStatus.done,
    );
