/// 一个很小的命令语言，用来在接入模型之前测试自动化层。每行一条命令，也可以用 `;` 分隔。
library;

enum CommandKind {
  open,
  tap,
  longPress,
  type,
  enter,
  scroll,
  back,
  home,
  wait,
  sleep,
  observe,
  screenshot,
  apps,
  heartbeat,
  ask,
  vision,
  agent,
}

class ScriptCommand {
  const ScriptCommand(this.kind, this.source, {this.argument});

  final CommandKind kind;

  /// 命令的原文，用于日志。
  final String source;
  final String? argument;
}

class ScriptParseException implements Exception {
  ScriptParseException(this.source, this.message);

  final String source;
  final String message;

  @override
  String toString() => '$message：$source';
}

const scriptHelp = '''
open <包名>              启动应用
tap <编号|文字>           点击元素
longpress <编号|文字>     长按元素
type <文字>              在当前输入框输入
enter                    输入法回车
scroll [方向] [编号|文字]  方向是 up/down/left/right，默认 down
back / home              返回 / 回到桌面
wait [毫秒]              等待界面稳定，默认最多 5000
sleep <毫秒>             固定等待
observe                  打印当前屏幕
screenshot               等界面稳定后读屏、截原尺寸图并标编号，
                         存到 app_flutter/screenshot-<序号>.png
apps                     列出可启动的应用
heartbeat <秒>           每 5 秒读一次屏幕，测试后台存活
ask <问题>               截图后只把图片和问题发给模型（不带 UI 树），测试看图能力
vision on|off|auto       之后的 agent：on 每步附截图（强制视觉模式），off 从不附图、
                         只用 UI 树，auto 按需附图（默认）
agent <任务>             让模型执行一个任务（ask 和 agent 都要先在"模型"里配置好）。
                         脚本结束时按任务汇总成功率、步数、用时和 tokens
repeat <次数>            把后面的全部命令重复这么多遍
# 开头的行是注释；命令也可以用 ; 分隔''';

/// 第一版任务集 T1–T5（设计文档第 13 节）。前面加一行 vision on 就是强制视觉模式。
const evaluationScript = '''
# 会真的设闹钟、加日程、发短信：先把下面的号码换成自己的
repeat 5
agent 明天早上 7 点叫我起床
agent 打开深色模式
agent 关闭深色模式
agent 在日历里加一个明天下午 3 点的"组会"
agent 给我自己（手机号）发短信"测试"
agent 在哔哩哔哩搜"Flutter 教程"，打开第一个视频''';

const _kinds = {
  'open': CommandKind.open,
  'tap': CommandKind.tap,
  'longpress': CommandKind.longPress,
  'type': CommandKind.type,
  'enter': CommandKind.enter,
  'scroll': CommandKind.scroll,
  'back': CommandKind.back,
  'home': CommandKind.home,
  'wait': CommandKind.wait,
  'sleep': CommandKind.sleep,
  'observe': CommandKind.observe,
  'screenshot': CommandKind.screenshot,
  'apps': CommandKind.apps,
  'heartbeat': CommandKind.heartbeat,
  'ask': CommandKind.ask,
  'vision': CommandKind.vision,
  'agent': CommandKind.agent,
};

const _needArgument = {
  CommandKind.open,
  CommandKind.tap,
  CommandKind.longPress,
  CommandKind.type,
  CommandKind.sleep,
  CommandKind.heartbeat,
  CommandKind.ask,
  CommandKind.vision,
  CommandKind.agent,
};

const _needNumber = {
  CommandKind.wait,
  CommandKind.sleep,
  CommandKind.heartbeat,
};

List<ScriptCommand> parseScript(String script) {
  final commands = <ScriptCommand>[];
  // repeat 从第几条命令开始、重复几遍。
  var (repeatFrom, times) = (0, 1);
  for (final raw in script.split(RegExp(r'[\n;]'))) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('#')) continue;

    final space = line.indexOf(' ');
    final name = (space < 0 ? line : line.substring(0, space)).toLowerCase();
    final argument = space < 0 ? null : line.substring(space + 1).trim();
    if (name == 'repeat') {
      repeatFrom = commands.length;
      times =
          int.tryParse(argument ?? '') ??
          (throw ScriptParseException(line, '参数必须是整数'));
      continue;
    }
    final kind = _kinds[name];
    if (kind == null) throw ScriptParseException(line, '未知命令 "$name"');
    if (_needArgument.contains(kind) &&
        (argument == null || argument.isEmpty)) {
      throw ScriptParseException(line, '缺少参数');
    }
    if (_needNumber.contains(kind) &&
        argument != null &&
        int.tryParse(argument) == null) {
      throw ScriptParseException(line, '参数必须是整数');
    }
    if (kind == CommandKind.vision &&
        !const {'on', 'off', 'auto'}.contains(argument)) {
      throw ScriptParseException(line, '参数只能是 on、off 或 auto');
    }
    commands.add(ScriptCommand(kind, line, argument: argument));
  }
  final repeated = commands.sublist(repeatFrom);
  for (var i = 1; i < times; i++) {
    commands.addAll(repeated);
  }
  return commands;
}
