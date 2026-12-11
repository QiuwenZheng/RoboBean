import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:robobean/app/markdown_view.dart';

/// 记下有没有人要发请求。
class _Overrides extends HttpOverrides {
  var used = false;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    used = true;
    return super.createHttpClient(context);
  }
}

void main() {
  testWidgets('回复里的图片只显示网址，不联网加载', (tester) async {
    final overrides = _Overrides();
    final previous = HttpOverrides.current;
    HttpOverrides.global = overrides;
    addTearDown(() => HttpOverrides.global = previous);

    for (final url in [
      'https://example.com/a.png?d=secret',
      'https://example.com/b.svg?d=secret',
    ]) {
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: MarkdownView('看图 ![图]($url)'))),
      );
      await tester.pump();
      expect(find.text(url), findsOneWidget);
    }
    expect(overrides.used, isFalse);
  });
}
