import '../llm/chat_types.dart';

/// 一轮回复里按顺序发生的事：各从什么时候开始、用了多久，用来找该优化什么（工程计划 M5.1）。
/// 开始时间从用户点发送算起，单位都是毫秒。
class Timing {
  final _watch = Stopwatch()..start();
  final _events = <String>[];

  var usage = const ChatUsage();

  /// 执行 [run]，记下用时。
  Future<T> measure<T>(String event, Future<T> Function() run) async {
    final start = _watch.elapsedMilliseconds;
    try {
      return await run();
    } finally {
      _events.add('$start +${_watch.elapsedMilliseconds - start} $event');
    }
  }

  /// 记一件不用计时的事。
  void mark(String event) =>
      _events.add('${_watch.elapsedMilliseconds} $event');

  /// 每件事一行：logcat 会截断太长的行。
  @override
  String toString() => [
    '总计 ${_watch.elapsedMilliseconds} ms · 输入 ${usage.promptTokens}'
        '（缓存命中 ${usage.cachedPromptTokens}）· 输出 ${usage.completionTokens}',
    ..._events,
  ].join('\n');
}
