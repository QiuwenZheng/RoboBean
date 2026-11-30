import 'dart:async';
import 'dart:io';

import 'package:andrent/core/llm/chat_types.dart';
import 'package:andrent/core/llm/model_catalog.dart';
import 'package:andrent/core/storage/database.dart';
import 'package:andrent/core/storage/image_store.dart';
import 'package:andrent/features/chat/chat_controller.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart' show XFile;

import 'support/fake_chat.dart';

void main() {
  late AppDatabase database;
  late StreamModel model;
  late ProviderContainer container;
  late ImageStore images;
  late FakeCatalog catalog;

  ChatController controller() =>
      container.read(chatControllerProvider.notifier);

  Future<XFile> photo() async => XFile(
    (File(
      '${(await Directory.systemTemp.createTemp('andrent')).path}/photo.jpg',
    )..writeAsBytesSync([0xFF, 0xD8, 0xFF, 1])).path,
  );

  /// 等到最后一条回复生成结束、写进数据库。
  Future<List<Message>> settled() async {
    final id = (await container.read(currentConversationProvider.future))!;
    return database
        .watchMessages(id)
        .firstWhere((m) => m.last.status != MessageStatus.streaming);
  }

  String describe(ChatMessage m) => switch (m) {
    UserMessage(:final content) => 'user:$content',
    AssistantMessage(:final content) => 'assistant:$content',
    _ => '$m',
  };

  setUp(() async {
    database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await addDefaultModel(database);
    model = StreamModel();
    images = ImageStore(await Directory.systemTemp.createTemp('andrent'));
    catalog = FakeCatalog(database, model);
    container = ProviderContainer.test(
      overrides: [
        databaseProvider.overrideWithValue(database),
        modelCatalogProvider.overrideWithValue(catalog),
        imageStoreProvider.overrideWith((ref) async => images),
      ],
    );
  });

  test('发图片：存进图片目录；能看图的模型收到图片，换成不能看图的模型后只收到文字说明', () async {
    model.vision = true;

    await controller().send('这是什么', images: [await photo()]);

    final sent = model.requests.single.single as UserMessage;
    expect(sent.images.single, [0xFF, 0xD8, 0xFF, 1]);
    await model.reply.close();
    final saved = (await settled()).first.images.single;
    expect(images.file(saved).readAsBytesSync(), [0xFF, 0xD8, 0xFF, 1]);

    model.vision = false;
    await controller().send('再说说');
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

    final sending = controller().send('这是什么', images: [await photo()]);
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

    await controller().send('在吗');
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
    await controller().send('在吗');
    expect(model.requests, hasLength(1));
  });

  test('发送后流式生成，结束时把内容和思考写进数据库；下一轮带上历史', () async {
    await controller().send('你好');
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

    await controller().send('讲个笑话');
    expect(model.requests.last.map(describe), [
      'user:你好',
      'assistant:你好，有什么事？',
      'user:讲个笑话',
    ]);
  });

  test('停止时中断请求，保留已生成的部分', () async {
    await controller().send('写一篇长文');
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

  test('出错时保留已生成的部分并记下错误；出错的回复不进下一轮的历史', () async {
    await controller().send('你好');
    model.reply
      ..add(const ChatDelta(content: '半截'))
      ..addError(const LlmException('额度不足', statusCode: 402));
    final failed = (await settled()).last;
    expect(failed.status, MessageStatus.error);
    expect(failed.content, '半截');
    expect(failed.error, 'HTTP 402：额度不足');

    await controller().send('在吗');
    expect(model.requests.last.map(describe), ['user:你好', 'user:在吗']);
  });

  test('重新生成删掉原回复再请求；连点只生成一条', () async {
    await controller().send('你好');
    await model.reply.close();
    final first = (await settled()).last;

    await Future.wait([
      controller().regenerate(first),
      controller().regenerate(first),
    ]);
    expect(model.requests, hasLength(2));
    expect(model.requests.last.map(describe), ['user:你好']);
    model.reply.add(const ChatDelta(content: '你好！'));
    await model.reply.close();

    final messages = await settled();
    expect(messages.map((m) => m.content), ['你好', '你好！']);
  });

  test('没有默认模型时记成出错的回复，加上模型后还能接着发', () async {
    await database.deleteModel((await database.defaultModel())!.model.id);

    await controller().send('你好');
    final failed = (await settled()).last;
    expect(failed.status, MessageStatus.error);
    expect(failed.error, '还没有默认模型，先到设置里添加服务商和模型');

    await addDefaultModel(database);
    await controller().send('再试一次');
    expect(model.requests.single.map(describe), ['user:你好', 'user:再试一次']);
  });
}
