/// 对一个对象真正按下去过的操作：发送、提交、保存、删除。
class Press {
  Press({required this.app, required this.name});

  Press.fromJson(Map<String, dynamic> json)
    : app = json['app'] as String,
      name = json['name'] as String,
      times = json['times'] as int,
      failures = json['failures'] as int,
      failedAt = json['failedAt'] as int? ?? 0,
      earlier = json['earlier'] as int? ?? 0 {
    labels.addAll((json['labels'] as List).cast<String>());
  }

  final String app;

  /// 对谁、对哪一个做的。模型写的，程序核对过这一屏上有。
  final String name;

  /// 按过哪些按钮。
  final labels = <String>[];

  /// 按过几次。用户又要求做几次时，从 0 重新数。
  int times = 0;

  /// 其中几次按下后，屏幕上出现了失败提示。没出现不等于成功，只说明没看到失败。
  int failures = 0;

  /// 最近一次失败是第几次按。再按一次，它就不等于 [times] 了：新的这次结果还不知道，
  /// 这时被停止，也不会当成还是失败的，又发一遍。
  int failedAt = 0;

  /// 用户上一次要求里已经做过的次数。
  int earlier = 0;

  /// 因为重复被拦过一次。不存：接着做时要重新看过屏幕。
  bool warned = false;

  /// 按过、没看到失败提示的次数。
  int get done => times - failures;

  /// 最近一次按下后看到了失败提示。
  bool get failed => failures > 0 && failedAt == times;

  void fail() {
    failures++;
    failedAt = times;
  }

  Map<String, dynamic> toJson() => {
    'app': app,
    'name': name,
    'labels': labels,
    'times': times,
    'failures': failures,
    'failedAt': failedAt,
    'earlier': earlier,
  };
}

/// 一次任务里用户的要求，和已经按下去的操作（设计文档 6.5）。由程序记，模型改不了。
/// 用户说"继续"时，新的任务接着用上一次的。
class RunRecord {
  RunRecord();

  RunRecord.fromJson(Map<String, dynamic> json)
    : limit = json['limit'] as int? {
    requests.addAll((json['requests'] as List).cast<String>());
    for (final press in json['presses'] as List) {
      presses.add(Press.fromJson(press as Map<String, dynamic>));
    }
  }

  /// 用户的原话：任务、接着做时说的，还有面板上的回答。
  final requests = <String>[];
  final presses = <Press>[];

  /// 用户要求对每个对象做几次，没说就是 null。
  int? limit;

  Map<String, dynamic> toJson() => {
    'requests': requests,
    'presses': presses,
    'limit': limit,
  };

  /// 用户说了一句话。说到次数、或者叫你再发一遍的，从这时重新数。
  void ask(String request) {
    requests.add(request);
    final times = timesAsked(request);
    if (times == null && !_again.hasMatch(request)) return;
    limit = times;
    for (final press in presses) {
      press
        ..earlier += press.done
        ..times = 0
        ..failures = 0;
    }
  }

  Press? find(String app, String name) =>
      presses.where((p) => p.app == app && p.name == name).firstOrNull;

  /// 对 [press] 再做一次，还在用户说的次数之内。
  bool expects(Press press) => press.done < (limit ?? 0);

  /// 这个按钮之前就是"真正按下去"的那一下，再按也要写明对象。
  bool isFinal(String app, String label) =>
      !_confirms.hasMatch(label) &&
      presses.any((p) => p.app == app && p.labels.contains(label));

  /// 不能对 [name] 按 [label] 的原因，可以按时为 null。[repeat] 是模型说要再来一次，
  /// [namesakes] 是屏幕上有几个叫这个名字的。
  /// 同一个对象发过一次就算重复，不管这次换了哪个按钮、什么内容：真机上换成手打的表情又发了一遍
  /// （设计文档 16.17）。
  String? refusal(
    String app,
    String name,
    String label, {
    required bool repeat,
    int namesakes = 1,
  }) {
    final before = find(app, name);
    if (before == null) return null;
    if (before.failed) {
      return before.failures < _maxTimes
          ? null
          : '失败：对「$name」已经失败 $_maxTimes 次，不要再试。先做别的，最后如实说明';
    }
    // 保存、删除、确定之后常常还有一个同名的确认按钮；"发送"之后也可能有"确认发送"。
    final sent = before.labels.where((l) => !_confirms.hasMatch(l));
    if (sent.isEmpty ||
        _confirms.hasMatch(label) ||
        !sent.contains(label) && label.startsWith(RegExp('确认|确定'))) {
      return null;
    }
    final limit = this.limit;
    if (before.done >= (limit ?? _maxTimes) * namesakes) {
      return '失败：已经对「$name」点过 ${before.done} 次，'
          '${limit == null ? '不能再多了' : '用户只要求 $limit 次'}。没看到成功的也不要再试，最后如实说明';
    }
    if (repeat && (expects(before) || before.warned)) return null;
    before.warned = true;
    return '失败：已经对「$name」点过「${sent.last}」，之后没看到失败提示，不要换个办法再发一遍。'
        '列表上的状态可能过一会儿才更新，没变不等于没成功。确实还要再点的'
        '（用户要求的次数还没够、同名的另一个、上次只打开了确认页），带上 repeat=true 再点';
  }

  /// 记下要对 [name] 按 [label]，在真正按之前调用：按下之后进程被杀，也知道按过。
  Press add(String app, String name, String label) {
    var press = find(app, name);
    if (press == null) presses.add(press = Press(app: app, name: name));
    if (!press.labels.contains(label)) press.labels.add(label);
    return press
      ..times += 1
      ..warned = false;
  }

  /// 没按成，当作没发生过。
  void undo(Press press) {
    if (--press.times == 0 && press.earlier == 0) presses.remove(press);
  }

  /// 给用户和主对话看的说明，没按过就是空的。
  String describe() {
    String? list(String title, List<(String, int)> pressed) => pressed.isEmpty
        ? null
        : '$title ${pressed.length} 个：'
              '${[for (final (name, times) in pressed) times > 1 ? '$name（$times 次）' : name].join('、')}';

    return [
      ?list('点过、没看到失败提示的', [
        for (final p in presses)
          if (p.done + p.earlier > 0) (p.name, p.done + p.earlier),
      ]),
      ?list('最后看到失败提示的', [
        for (final p in presses)
          if (p.failed) (p.name, p.failures),
      ]),
    ].join('；');
  }

  /// 失败最多试几次；用户没说要几次时，对同一个最多做几次。
  static const _maxTimes = 3;
  static final _confirms = RegExp(
    r'^((确认|确定)?(删除|保存)|确认|确定|ok|delete|save|confirm)$',
    caseSensitive: false,
  );
  static final _again = RegExp('(再|重新?|补).{0,8}(发|回|说|点|试|来|提交)|again|resend');
}

/// 用户说的次数，没说就是 null："连发三条"是 3，"发一条，只发一次"是 1，"几条"最多算 9。
/// 说了好几处就加起来（"发一条你好，再发一条在吗"），宁可多算，少算了会拦住用户要的。
int? timesAsked(String request) {
  final text = request.replaceAll(RegExp(r'["“「].*?["”」]'), '');
  // 冒号后面多半是要发的内容，前面没说次数时才看。
  for (final part in [text.split(RegExp('[:：]')).first, text]) {
    final found = _counts.allMatches(part);
    if (found.isEmpty) continue;
    final only = found.where((m) => m[1] != null).firstOrNull;
    return [
      for (final m in only == null ? found : [only]) _number(m[2]!),
    ].reduce((a, b) => a + b);
  }
  return null;
}

/// "第三条""每一条""一次性"说的不是次数。
final _counts = RegExp(
  r'(只.{0,8}?)?(?<![第每\d一二三四五六七八九十])(\d+|[一二两三四五六七八九十几]{1,3})\s*(?:条|遍|次(?!性))',
);

int _number(String word) {
  final number = int.tryParse(word);
  if (number != null) return number;
  int digit(String s) => '零一二三四五六七八九'.indexOf(s);
  final parts = word.replaceAll('两', '二').replaceAll('几', '九').split('十');
  return parts.length == 1
      ? digit(parts.first)
      : (parts.first.isEmpty ? 1 : digit(parts.first)) * 10 + digit(parts.last);
}

/// 接着做时，写在用户这句话后面给子 Agent 的说明。进程被杀时没有总结，用程序记的代替。
String resumeNote(RunRecord record, String outcome, String summary) =>
    '这是接着做之前的任务。用户之前说：${record.requests.join('\n')}\n'
    '上次的结果是$outcome：${summary.isEmpty ? record.describe() : summary}';

/// 按下去之后，屏幕上新出现的这类文字说明没成：发送状态、提示、"重试"按钮。
/// 要在一段文字或括号的开头，说完就结束：对方发来的"我这边上传失败了"不算。
final failureHint = RegExp(
  r'["（(]([^"：:我你他她这那]{0,8}(失败|出错|未发送|未发出|未成功|没有发送|重试|重发|重新发送)'
  r'|((message|sending|sent|post) )?(failed|not sent|not delivered|error)( to \w+)?'
  r'|(tap to |please )?(retry|resend|try again))(?=["）)，,。.!！;；\s])',
  caseSensitive: false,
);
