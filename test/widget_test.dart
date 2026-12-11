import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as mui;

import 'package:robobean/app/app.dart';
import 'package:robobean/app/router.dart';
import 'package:robobean/core/llm/chat_types.dart';
import 'package:robobean/core/llm/model_catalog.dart';
import 'package:robobean/core/platform/automation.dart';
import 'package:robobean/core/storage/database.dart';
import 'package:robobean/core/storage/image_store.dart';
import 'package:robobean/core/update/updater.dart';
import 'package:robobean/features/chat/chat_page.dart';
import 'package:robobean/features/chat/task_card.dart';
import 'package:robobean/features/debug/debug_page.dart';
import 'package:robobean/features/settings/settings_page.dart';

import 'support/fake_chat.dart';
import 'support/fake_host.dart';
import 'support/fake_updater.dart';

Future<void> pumpApp(
  WidgetTester tester, {
  AppDatabase? database,
  ChatModel? model,
  Locale systemLocale = const Locale('zh'),
  Future<ImageStore> Function()? imageStore,
  FakeHost? host,
  FakeUpdater? updater,
}) async {
  // 测试环境的系统语言默认是英文，大多数测试按中文界面断言。
  tester.platformDispatcher.localesTestValue = [systemLocale];
  addTearDown(tester.platformDispatcher.clearLocalesTestValue);
  // 组件测试里没有 path_provider，换成内存数据库和临时的图片目录。
  database ??= AppDatabase(NativeDatabase.memory());
  addTearDown(database.close);
  final images = ImageStore(Directory.systemTemp.createTempSync('robobean'));
  // appRouter 是全局的，上一个测试停在哪页，下一个测试就从哪页开始。
  appRouter.go('/');
  await tester.pumpWidget(
    ProviderScope(
      // Riverpod 默认会自动重试出错的 provider，测试里让错误立刻报出来。
      retry: (_, _) => null,
      overrides: [
        databaseProvider.overrideWithValue(database),
        imageStoreProvider.overrideWith((ref) => imageStore?.call() ?? images),
        updaterProvider.overrideWithValue(updater ?? FakeUpdater('0.1.0')),
        if (host != null)
          automationProvider.overrideWithValue(Automation(host: host)),
        if (model != null)
          modelCatalogProvider.overrideWithValue(FakeCatalog(database, model)),
      ],
      child: const RoboBeanApp(),
    ),
  );
}

/// 测试结束前卸掉界面：drift 在最后一个监听者取消后用定时器关闭查询流，
/// 要让这些定时器在测试里跑完，否则测试框架会报 "A Timer is still pending"。
Future<void> unmountApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(Duration.zero);
}

void main() {
  testWidgets('opens the debug page from the home app bar', (tester) async {
    await pumpApp(tester);

    expect(find.text('机手包豆'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.bug_report_outlined));
    await tester.pumpAndSettle();

    expect(find.byType(DebugPage), findsOneWidget);
    expect(find.text('模型：未选择'), findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets('手机操作没开启时，聊天顶部带用户去引导页', (tester) async {
    await pumpApp(tester, host: FakeHost()..connected = false);
    await tester.pumpAndSettle();

    await tester.tap(find.text('去开启'));
    await tester.pumpAndSettle();
    expect(find.textContaining('会发送给你配置的模型服务商'), findsOneWidget);
    expect(find.text('无障碍服务'), findsOneWidget);
    expect(find.text('开关是灰色的？'), findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets('有新版本时聊天页提示，能下载并打开安装界面；当天不再自动查', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(pathProvider, (_) async => '/cache');
    addTearDown(() => messenger.setMockMethodCallHandler(pathProvider, null));
    final database = AppDatabase(NativeDatabase.memory());
    final host = FakeHost();
    final updater = FakeUpdater('0.2.0');
    await pumpApp(tester, database: database, host: host, updater: updater);
    // 查数据库、查版本时画面没有变化，pumpAndSettle 会提前结束。
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pumpAndSettle();

    expect(find.text('有新版本 0.2.0'), findsOneWidget);
    await tester.tap(find.text('查看'));
    await tester.pumpAndSettle();
    expect(find.textContaining('更新内容'), findsOneWidget);

    await tester.tap(find.text('下载'));
    await tester.pump();
    await tester.pump();
    final progress = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(progress.value, 0.25);

    updater.downloading.complete();
    await tester.pumpAndSettle();
    await tester.tap(find.text('安装'));
    expect(host.systemCalls, ['installApk /cache/update/robobean.apk']);
    await unmountApp(tester);

    await pumpApp(tester, database: database, host: host, updater: updater);
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pumpAndSettle();
    expect(find.text('有新版本 0.2.0'), findsNothing);
    await unmountApp(tester);
  });

  testWidgets('设置里手动检查更新，没有新版本时说明', (tester) async {
    await pumpApp(tester, host: FakeHost());
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('检查更新'), 200);
    expect(find.text('当前版本 0.1.0'), findsOneWidget);

    await tester.tap(find.text('检查更新'));
    await tester.pumpAndSettle();
    expect(find.text('已经是最新版本'), findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets('设置页在没有服务商时提示先添加', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();

    expect(find.byType(SettingsPage), findsOneWidget);
    expect(find.text('先添加服务商和模型'), findsOneWidget);
    expect(find.text('添加服务商'), findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets('聊天：流式显示思考和回复，生成完能重新生成', (tester) async {
    final database = AppDatabase(NativeDatabase.memory());
    await tester.runAsync(() => addDefaultModel(database));
    final model = StreamModel();
    await pumpApp(tester, database: database, model: model);
    await tester.pump();
    expect(find.text('flash'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '你好');
    await tester.tap(find.byTooltip('发送'));
    await tester.pump();
    await tester.pump();
    expect(
      find.descendant(of: find.byType(ListView), matching: find.text('你好')),
      findsOneWidget,
    );
    // 新会话的标题取第一条消息。
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('你好')),
      findsOneWidget,
    );
    expect(find.byTooltip('停止'), findsOneWidget);

    model.reply.add(const ChatDelta(reasoning: '想一想'));
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.text('思考中…'), findsOneWidget);

    model.reply.add(const ChatDelta(content: '这是**粗体**'));
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.text('已思考'), findsOneWidget);
    expect(find.textContaining('粗体', findRichText: true), findsWidgets);

    await model.reply.close();
    await tester.pump();
    await tester.pump();
    expect(find.byTooltip('重新生成'), findsOneWidget);
    expect(find.byTooltip('发送'), findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets('手机任务显示成卡片：执行中能停止，结束后显示结果，点开看每一步', (tester) async {
    final database = AppDatabase(NativeDatabase.memory());
    late int runId;
    await tester.runAsync(() async {
      await addDefaultModel(database);
      final conversation = await database.createConversation('深色模式');
      final reply = await database.addMessage(
        MessagesCompanion.insert(
          conversationId: conversation,
          role: MessageRole.assistant,
          status: MessageStatus.streaming,
        ),
      );
      final results = await database.saveToolCalls(
        reply.copyWith(
          status: MessageStatus.done,
          toolCalls: operatePhone().toolCalls,
        ),
      );
      runId = await database.startRun(results.single.id, '打开深色模式');
      await database.addStep(
        AgentStepsCompanion.insert(
          runId: runId,
          number: 1,
          action: 'open_settings',
          purpose: const Value('打开显示设置'),
          screen: '',
          modelOutput: '',
        ),
      );
    });
    await pumpApp(tester, database: database);
    for (var i = 0; i < 5; i++) {
      await tester.pump();
    }
    expect(find.widgetWithText(TaskCard, '打开深色模式'), findsOneWidget);
    expect(find.text('1. 打开显示设置'), findsOneWidget);
    expect(find.byTooltip('停止'), findsOneWidget);

    // 放进一个事务：第一次写入后界面就会在测试的假时钟里重新查询并占住数据库，
    // runAsync 里后面的查询会一直等下去。
    await tester.runAsync(
      () => database.transaction(() async {
        await database.finishRun(runId, AgentOutcome.succeeded, '好了');
        final id = (await database.latestConversationId())!;
        final task = (await database.messagesOf(id)).last;
        await database.saveMessage(task.copyWith(status: MessageStatus.done));
      }),
    );
    await tester.pumpAndSettle();
    expect(find.text('已完成 · 1 步'), findsOneWidget);
    expect(find.byTooltip('停止'), findsNothing);
    expect(find.text('1. 打开显示设置'), findsNothing);

    await tester.tap(find.text('打开深色模式'));
    await tester.pumpAndSettle();
    expect(find.text('1. 打开显示设置'), findsOneWidget);

    await tester.tap(find.text('任务过程'));
    await tester.pumpAndSettle();
    expect(find.textContaining('已完成 · 1 步'), findsOneWidget);
    await tester.tap(find.text('1. 打开显示设置'));
    await tester.pumpAndSettle();
    expect(find.text('模型的思考和回复'), findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets('上一条还在准备时的草稿不丢；没发出去时放回输入框并提示原因', (tester) async {
    final database = AppDatabase(NativeDatabase.memory());
    await tester.runAsync(() => addDefaultModel(database));
    // 第一条停在等图片目录这一步，之后再让它失败。
    final store = Completer<ImageStore>();
    await pumpApp(
      tester,
      database: database,
      model: StreamModel(),
      imageStore: () => store.future,
    );
    await tester.pump();

    await tester.enterText(find.byType(TextField), '第一条');
    await tester.tap(find.byTooltip('发送'));
    await tester.pump();
    // 上一条还没处理完，这次发送被忽略，草稿留着。
    await tester.enterText(find.byType(TextField), '第二条');
    await tester.tap(find.byTooltip('发送'));
    await tester.pump();
    expect(find.widgetWithText(TextField, '第二条'), findsOneWidget);

    store.completeError(const FileSystemException('没有空间'));
    await tester.pump();
    await tester.pump();
    expect(find.widgetWithText(TextField, '第一条\n第二条'), findsOneWidget);
    expect(
      find.textContaining('没发出去：FileSystemException: 没有空间'),
      findsOneWidget,
    );
    await unmountApp(tester);
  });

  testWidgets('默认模型标记了能看图才能添加图片', (tester) async {
    final database = AppDatabase(NativeDatabase.memory());
    await tester.runAsync(() => addDefaultModel(database));
    await pumpApp(tester, database: database);
    await tester.pump();
    IconButton attach() => tester.widget(
      find.widgetWithIcon(IconButton, Icons.add_photo_alternate_outlined),
    );

    expect(attach().onPressed, isNull);
    expect(attach().tooltip, '默认模型不能看图');

    await tester.runAsync(() async {
      final flash = (await database.defaultModel())!.model;
      await database.setVision(flash.id, true);
    });
    await tester.pump();
    expect(attach().onPressed, isNotNull);
    expect(attach().tooltip, '添加图片');
    await unmountApp(tester);
  });

  testWidgets('会话列表：搜索、切换、重命名、删除', (tester) async {
    final database = AppDatabase(NativeDatabase.memory());
    await tester.runAsync(() async {
      for (final title in ['周末去哪玩', '学 Flutter']) {
        final id = await database.createConversation(title);
        await database.addMessage(
          MessagesCompanion.insert(
            conversationId: id,
            role: MessageRole.user,
            content: Value('$title？'),
            status: MessageStatus.done,
          ),
        );
      }
    });
    await pumpApp(tester, database: database);
    await tester.pumpAndSettle();
    Finder inAppBar(String text) =>
        find.descendant(of: find.byType(AppBar), matching: find.text(text));
    Finder inDrawer(String text) =>
        find.descendant(of: find.byType(Drawer), matching: find.text(text));
    Future<void> openDrawer() async {
      await tester.tap(find.byIcon(Icons.menu));
      await tester.pumpAndSettle();
    }

    // 启动时打开最近的会话，标题显示在顶栏。
    expect(inAppBar('学 Flutter'), findsOneWidget);

    await openDrawer();
    await tester.enterText(
      find.descendant(
        of: find.byType(Drawer),
        matching: find.byType(TextField),
      ),
      '周末',
    );
    await tester.pumpAndSettle();
    expect(inDrawer('学 Flutter'), findsNothing);
    await tester.tap(inDrawer('周末去哪玩'));
    await tester.pumpAndSettle();
    expect(inAppBar('周末去哪玩'), findsOneWidget);
    expect(find.text('周末去哪玩？'), findsOneWidget);

    await openDrawer();
    final trip = find.widgetWithText(ListTile, '周末去哪玩');
    await tester.tap(find.descendant(of: trip, matching: find.byTooltip('更多')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('重命名'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      '周末计划',
    );
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(inAppBar('周末计划'), findsOneWidget);

    // 删除当前会话后回到新对话。
    final plan = find.widgetWithText(ListTile, '周末计划');
    await tester.tap(find.descendant(of: plan, matching: find.byTooltip('更多')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: find.byType(AlertDialog), matching: find.text('删除')),
    );
    await tester.pumpAndSettle();
    expect(inDrawer('周末计划'), findsNothing);
    expect(inDrawer('学 Flutter'), findsOneWidget);
    expect(inAppBar('机手包豆'), findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets('系统是英文时界面用英文；设置里改语言、主题立刻生效并存下来', (tester) async {
    final database = AppDatabase(NativeDatabase.memory());
    await pumpApp(tester, database: database, systemLocale: const Locale('en'));
    await tester.pump();
    expect(
      find.text('Add a provider and model in Settings first'),
      findsOneWidget,
    );

    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('中文'));
    await tester.tap(find.text('中文'));
    await tester.pumpAndSettle();
    expect(find.text('外观'), findsOneWidget);

    await tester.tap(find.text('深色'));
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(SettingsPage));
    expect(Theme.of(context).brightness, Brightness.dark);
    Future<List<String?>> saved() async => [
      await database.watchSetting('locale').first,
      await database.watchSetting('themeMode').first,
    ];
    expect(await tester.runAsync(saved), ['zh', 'dark']);

    // 选回跟随系统时删掉这一项。两个"跟随系统"里第一个是主题的。
    await tester.tap(find.text('跟随系统').first);
    await tester.pumpAndSettle();
    expect(await tester.runAsync(saved), ['zh', null]);
    await unmountApp(tester);
  });

  testWidgets('深色模式下 Markdown 用的 material_ui 主题也是深色', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await pumpApp(tester);
    await tester.pump();

    final context = tester.element(find.byType(ChatPage));
    expect(mui.Theme.of(context).colorScheme.brightness, Brightness.dark);
    await unmountApp(tester);
  });
}
