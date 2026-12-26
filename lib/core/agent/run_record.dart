/// 对一个对象真正按下去过的操作：发送、提交、保存、删除。
class Press {
  Press({
    required this.app,
    required this.name,
    List<String>? labels,
    this.times = 0,
    this.failures = 0,
  }) : labels = labels ?? [];

  Press.fromJson(Map<String, dynamic> json)
    : this(
        app: json['app'] as String,
        name: json['name'] as String,
        labels: (json['labels'] as List).cast<String>(),
        times: json['times'] as int,
        failures: json['failures'] as int,
      );

  final String app;

  /// 对谁、对哪一个做的。模型写的，程序核对过这一屏上有。
  final String name;

  /// 按过哪些按钮。
  final List<String> labels;

  /// 一共按过几次。
  int times;

  /// 最近连续几次按下后，屏幕上出现了失败提示。没出现不等于成功，只说明没看到失败。
  int failures;

  Map<String, dynamic> toJson() => {
    'app': app,
    'name': name,
    'labels': labels,
    'times': times,
    'failures': failures,
  };
}

/// 一次任务里用户的要求，和已经按下去的操作（设计文档 6.5）。由程序记，模型改不了。
/// 用户说"继续"时，新的任务接着用上一次的。
class RunRecord {
  RunRecord({List<String>? requests, List<Press>? presses})
    : requests = requests ?? [],
      presses = presses ?? [];

  RunRecord.fromJson(Map<String, dynamic> json)
    : this(
        requests: (json['requests'] as List).cast<String>(),
        presses: [
          for (final press in json['presses'] as List)
            Press.fromJson(press as Map<String, dynamic>),
        ],
      );

  /// 用户的原话，接着做时不止一句。
  final List<String> requests;
  final List<Press> presses;

  Map<String, dynamic> toJson() => {'requests': requests, 'presses': presses};

  Press? find(String app, String name) =>
      presses.where((p) => p.app == app && p.name == name).firstOrNull;

  /// 这个按钮之前就是"真正按下去"的那一下，再按也要写明对象。
  bool isFinal(String app, String label) =>
      !_confirms.hasMatch(label) &&
      presses.any((p) => p.app == app && p.labels.contains(label));

  /// 不能对 [name] 按 [label] 的原因，可以按时为 null。[repeat] 是模型明确说要再来一次。
  /// 同一个对象发过一次就算重复，不管这次换了哪个按钮、什么内容：真机上换成手打的表情又发了一遍
  /// （设计文档 16.17）。
  String? refusal(
    String app,
    String name,
    String label, {
    required bool repeat,
  }) {
    final before = find(app, name);
    if (before == null) return null;
    if (before.failures >= _maxFailures) {
      return '失败：对「$name」已经连续失败 $_maxFailures 次，不要再试。先做别的，最后如实说明';
    }
    // 保存、删除、确定之后常常还有一个同名的确认按钮。
    final sent = before.labels.where((l) => !_confirms.hasMatch(l));
    if (before.failures > 0 ||
        repeat ||
        sent.isEmpty ||
        _confirms.hasMatch(label)) {
      return null;
    }
    return '失败：已经对「$name」点过「${sent.last}」，之后没看到失败提示，不要换个办法再发一遍。'
        '列表上的状态可能过一会儿才更新，没变不等于没成功。确实还要再点的'
        '（屏幕上显示上次没成功、用户要求做几次、同名的另一个、上次只打开了确认页），带上 repeat=true 再点';
  }

  /// 记下要对 [name] 按 [label]，在真正按之前调用：按下之后进程被杀，也知道按过。
  Press add(String app, String name, String label) {
    var press = find(app, name);
    if (press == null) presses.add(press = Press(app: app, name: name));
    if (!press.labels.contains(label)) press.labels.add(label);
    press.times++;
    return press;
  }

  /// 没按成，当作没发生过。
  void undo(Press press) {
    if (--press.times == 0) presses.remove(press);
  }

  /// 给用户和主对话看的说明，没按过就是空的。
  String describe() {
    String? list(String title, Iterable<Press> presses) => presses.isEmpty
        ? null
        : '$title ${presses.length} 个：'
              '${[for (final p in presses) p.times > 1 ? '${p.name}（${p.times} 次）' : p.name].join('、')}';

    return [
      ?list('点过、没看到失败提示的', presses.where((p) => p.failures == 0)),
      ?list('看到失败提示的', presses.where((p) => p.failures > 0)),
    ].join('；');
  }

  static const _maxFailures = 3;
  static final _confirms = RegExp(
    r'^((确认|确定)?(删除|保存)|确认|确定|ok|delete|save|confirm)$',
    caseSensitive: false,
  );
}

/// 接着做时，写在用户这句话后面给子 Agent 的说明。进程被杀时没有总结，用程序记的代替。
String resumeNote(RunRecord record, String outcome, String summary) =>
    '这是接着做之前的任务。用户之前说：${record.requests.join('\n')}\n'
    '上次的结果是$outcome：${summary.isEmpty ? record.describe() : summary}';

/// 按下去之后，屏幕上新出现的这类文字说明没成。
final failureHint = RegExp(
  r'失败|未发送|没有发送|未成功|重新发送|重发|重试|出错|fail|not sent|try again|error',
  caseSensitive: false,
);
