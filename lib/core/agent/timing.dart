import 'dart:convert';

import '../llm/chat_types.dart';

/// 一轮回复的时间花在了哪里，用来找该优化什么（工程计划 M5.1）。
class Timing {
  final _total = Stopwatch()..start();

  /// 每一部分的次数和毫秒数。
  final _parts = <String, (int, int)>{};

  var usage = const ChatUsage();

  /// 模型一次要求调用几个工具时，没有执行的个数。
  int droppedCalls = 0;

  /// 执行 [run]，把用时记到 [part] 上。
  Future<T> measure<T>(String part, Future<T> Function() run) async {
    final watch = Stopwatch()..start();
    try {
      return await run();
    } finally {
      final (count, ms) = _parts[part] ?? (0, 0);
      _parts[part] = (count + 1, ms + watch.elapsedMilliseconds);
    }
  }

  @override
  String toString() => jsonEncode({
    '总计': _total.elapsedMilliseconds,
    for (final MapEntry(key: part, value: (count, ms)) in _parts.entries)
      part: [count, ms],
    '输入': usage.promptTokens,
    '缓存命中': usage.cachedPromptTokens,
    '输出': usage.completionTokens,
    '没执行的工具': droppedCalls,
  });
}
