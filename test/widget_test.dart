import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:andrent/app/app.dart';
import 'package:andrent/app/router.dart';
import 'package:andrent/core/storage/database.dart';
import 'package:andrent/features/debug/debug_page.dart';
import 'package:andrent/features/settings/settings_page.dart';

Future<void> pumpApp(WidgetTester tester) async {
  final database = AppDatabase(NativeDatabase.memory());
  addTearDown(database.close);
  // appRouter 是全局的，上一个测试停在哪页，下一个测试就从哪页开始。
  appRouter.go('/');
  await tester.pumpWidget(
    ProviderScope(
      // 组件测试里没有 path_provider，换成内存数据库。
      overrides: [databaseProvider.overrideWithValue(database)],
      child: const AndrentApp(),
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

    expect(find.text('Andrent'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.bug_report_outlined));
    await tester.pumpAndSettle();

    expect(find.byType(DebugPage), findsOneWidget);
    expect(find.text('模型：未选择'), findsOneWidget);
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
}
