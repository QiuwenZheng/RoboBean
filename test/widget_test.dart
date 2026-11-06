import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:andrent/app/app.dart';
import 'package:andrent/features/debug/debug_page.dart';

void main() {
  testWidgets('opens the debug page from the home app bar', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: AndrentApp()));

    expect(find.text('Andrent'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.bug_report_outlined));
    await tester.pumpAndSettle();

    expect(find.byType(DebugPage), findsOneWidget);
  });
}
