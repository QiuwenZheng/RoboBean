/// 把用户的一句话拆成小句，分清指令和要发送的内容（设计文档 6.5）。
///
/// 引号里的是内容；冒号、"告诉他"后面的第一小句也是内容，都去掉。再往后的说不准：
/// "内容是：明天见，先不要发送"是指令，"回复他：文件有问题，先不要发"是内容。这些放在 maybe 里，
/// 由用的地方决定信哪一边。
({List<String> sure, List<String> maybe}) splitRequest(String request) {
  final parts = request.replaceAll(quoted, '，').split(_contentStart);
  return (
    sure: parts.first.split(_clauseEnd),
    maybe: [
      for (final part in parts.skip(1)) ...part.split(_clauseEnd).skip(1),
    ],
  );
}

final quoted = RegExp('["“「](.*?)["”」]');

/// 时间里的冒号不算。
final _contentStart = RegExp(
  r'(?<=告诉|转告|通知|[跟和给].{1,10}说|\btell\b|(?<!\d)[:：])|(?<=[:：])(?!\d)',
  caseSensitive: false,
);
final _clauseEnd = RegExp(r'[，。；！、,.;!\n]|但是?|\bbut\b');

/// 去掉空格和换行，比较名字时用："小 王"和"小王"是同一个人。
String plain(String text) => text.replaceAll(RegExp(r'\s'), '');
