import 'user_request.dart';

/// 点了列表里的哪一行进来的，和同一屏上名字相同的其他行。
class Opened {
  Opened(this.row, this.others);

  final String row;
  final List<String> others;
}

/// 对一个对象真正按下去过的操作：发送、提交、保存、删除。
class Press {
  Press({required this.app, required this.name, this.limit, this.from});

  Press.fromJson(Map<String, dynamic> json)
    : app = json['app'] as String,
      name = json['name'] as String,
      times = json['times'] as int,
      failures = json['failures'] as int,
      failedAt = json['failedAt'] as int? ?? 0,
      earlier = json['earlier'] as int? ?? 0,
      limit = json['limit'] as int?,
      from = switch (json['from']) {
        {'row': final String row, 'others': final List<dynamic> others} =>
          Opened(row, others.cast()),
        _ => null,
      } {
    labels.addAll((json['labels'] as List).cast<String>());
  }

  final String app;

  /// 对谁、对哪一个做的。模型写的，程序核对过这一屏上有。
  final String name;

  /// 第一次按之前点的是哪一行，有同名的才记。
  final Opened? from;

  /// 用户要求对它做几次，没说就是 null。
  int? limit;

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

  /// 还在用户说的次数之内。
  bool get expected => done < (limit ?? 0);

  /// 最近一次按下后看到了失败提示。
  bool get failed => failures > 0 && failedAt == times;

  void fail() {
    failures++;
    failedAt = times;
  }

  /// 用户又要求做 [limit] 次，从 0 重新数。
  void restart(int? limit) {
    earlier += done;
    times = failures = 0;
    this.limit = limit;
  }

  Map<String, dynamic> toJson() => {
    'app': app,
    'name': name,
    'labels': labels,
    'times': times,
    'failures': failures,
    'failedAt': failedAt,
    'earlier': earlier,
    'limit': limit,
    if (from case final from?) 'from': {'row': from.row, 'others': from.others},
  };
}

/// 一次任务里用户的要求，和已经按下去的操作（设计文档 6.5）。由程序记，模型改不了。
/// 用户说"继续"时，新的任务接着用上一次的。
class RunRecord {
  RunRecord();

  RunRecord.fromJson(Map<String, dynamic> json) {
    requests.addAll((json['requests'] as List).cast<String>());
    for (final press in json['presses'] as List) {
      presses.add(Press.fromJson(press as Map<String, dynamic>));
    }
  }

  /// 用户的原话：任务、接着做时说的，还有面板上的回答。
  final requests = <String>[];
  final presses = <Press>[];

  Map<String, dynamic> toJson() => {'requests': requests, 'presses': presses};

  /// 用户说了一句话。叫你再做几次的，说到的那几个从这时重新数，没说到的不动。
  void ask(String request) {
    requests.add(request);
    final said = splitRequest(request).sure.join('，');
    final again = _again.hasMatch(said);
    // "继续，给小王和小李各发一条""我刚才让你给小王发一条吗"说的是之前的要求，不是再来一遍。
    if (!again && _earlier.hasMatch(said)) return;
    // "再发一条""再给每人发一条"说的是之前的每一个，"再给小李发一条"不是。
    final everyone = again && !_someone.hasMatch(said);
    for (final press in presses) {
      final times = timesAsked(request, press.name);
      if (everyone ||
          _mentions(request, press.name) && (again || times != null)) {
        press.restart(times);
      } else if (again && !requests.any((r) => _mentions(r, press.name))) {
        // 用户没叫过这个名字，"再给老婆发一条"可能说的就是它。分不清，改成拦一次、再点就放行。
        press.limit = null;
      }
    }
  }

  /// 用户这句话里说到了 [name]，不算要发送的内容。
  static bool _mentions(String request, String name) =>
      plain(splitRequest(request).sure.join('，')).contains(plain(name)) ||
      quoted.allMatches(request).any((m) => plain(m[1]!) == plain(name));

  /// 对 [name] 按过的记录，没按过就是 null。[from] 是点了哪一行进来的。
  /// 同名的都当成同一个人；从同时列着他们的屏幕上点了另一行进来，才是另一个人。
  Press? find(String app, String name, [Opened? from]) {
    final same = presses
        .where((p) => p.app == app && plain(p.name) == plain(name))
        .toList();
    if (same.isEmpty) return null;
    for (final press in same) {
      if (from != null && identical(press.from, from)) return press;
    }
    final others = [...?same.first.from?.others];
    for (final press in same.skip(1)) {
      others.remove(press.from?.row);
    }
    return others.contains(from?.row) ? null : same.last;
  }

  /// 这个按钮之前就是"真正按下去"的那一下，再按也要写明对象。
  bool isFinal(String app, String label) =>
      !_confirms.hasMatch(label) &&
      presses.any((p) => p.app == app && p.labels.contains(label));

  /// 不能对 [name] 按 [label] 的原因，可以按时为 null。[repeat] 是模型说要再来一次。
  /// 同一个对象发过一次就算重复，不管这次换了哪个按钮、什么内容：真机上换成手打的表情又发了一遍
  /// （设计文档 16.17）。
  String? refusal(
    String app,
    String name,
    String label, {
    required bool repeat,
    Opened? from,
  }) {
    final before = find(app, name, from);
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
    final limit = before.limit;
    if (before.done >= (limit ?? _maxTimes)) {
      return '失败：已经对「$name」点过 ${before.done} 次，'
          '${limit == null ? '不能再多了' : '用户只要求 $limit 次'}。没看到成功的也不要再试，最后如实说明。'
          '是同名的另一个人，就回到同时列着他们的列表，从他那一行点进去';
    }
    if (repeat && (before.expected || before.warned)) return null;
    before.warned = true;
    return '失败：已经对「$name」点过「${sent.last}」，之后没看到失败提示，不要换个办法再发一遍。'
        '列表上的状态可能过一会儿才更新，没变不等于没成功。确实还要再点的'
        '（用户要求的次数还没够、同名的另一个、上次只打开了确认页），带上 repeat=true 再点';
  }

  /// 记下要对 [name] 按 [label]，在真正按之前调用：按下之后进程被杀，也知道按过。
  Press add(String app, String name, String label, [Opened? from]) {
    var press = find(app, name, from);
    if (press == null) {
      // 以最近一次说到次数的为准。
      final said = requests.lastWhere(
        (r) => timesAsked(r) != null || _again.hasMatch(r),
        orElse: () => '',
      );
      press = Press(
        app: app,
        name: name,
        limit: timesAsked(said, name),
        from: from,
      );
      presses.add(press);
    }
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
  static final _again = RegExp(
    '(?<!不要|不用|别|不)(再|重新?|补).{0,8}(发|回|说|点|试|来|提交)|again|resend',
  );
  static final _earlier = RegExp('继续|接着|剩|刚才|[让叫]你');

  /// "给小李""跟小李"这样说到了某一个，不是"给他""给每个人"。
  static final _someone = RegExp('[给跟](?!我|他|她|它|每|大家|所有|全)');
}

/// 用户说的次数，没说就是 null："连发三条"是 3，"发一条，只发一次"是 1。
/// 说了好几处就加起来（"发一条你好，再发一条在吗"），宁可多算，少算了会拦住用户要的。
/// 写了 [name] 时，"给小王发一条，给小李发两条"只看说到他的那一段。
int? timesAsked(String request, [String name = '']) {
  final (:sure, :maybe) = splitRequest(request);
  // 说不准是不是要发送的内容的，前面没说次数时才看。
  for (final clauses in [
    sure,
    [...sure, ...maybe],
  ]) {
    // 一段说一批人，从"给谁"到下一个"给谁"。
    final groups = <String>[];
    for (final clause in clauses) {
      if (groups.isEmpty || clause.contains(_to)) {
        groups.add(clause);
      } else {
        groups.last += '，$clause';
      }
    }
    final own = groups.where((g) => plain(g).contains(plain(name)));
    // 他那一段没说次数，再看没有指定给谁的："每人只发一条，给小王和小李"。
    for (final part
        in own.isEmpty
            ? [groups]
            : [own, groups.where((g) => !g.contains(_to))]) {
      final found = _counts.allMatches(part.join('，'));
      if (found.isEmpty) continue;
      final only = found.where((m) => m[1] != null).firstOrNull;
      return [
        for (final m in only == null ? found : [only]) _number(m[2]!),
      ].reduce((a, b) => a + b);
    }
  }
  return null;
}

final _to = RegExp('[给跟]');

/// "第三条""每一条""一次性""发了三条"说的不是要做几次。
final _counts = RegExp(
  r'(只.{0,8}?)?(?<![第每了过几\d一二三四五六七八九十])(\d+|[一二两三四五六七八九十]{1,3})\s*(?:条|遍|次(?!性))',
);

int _number(String word) {
  final number = int.tryParse(word);
  if (number != null) return number;
  int digit(String s) => '零一二三四五六七八九'.indexOf(s);
  final parts = word.replaceAll('两', '二').split('十');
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
