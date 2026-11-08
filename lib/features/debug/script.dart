/// A tiny command language for exercising the automation layer before the
/// model is wired in. One command per line; `;` also separates commands.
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
  apps,
  heartbeat,
}

class ScriptCommand {
  const ScriptCommand(this.kind, this.source, {this.argument});

  final CommandKind kind;

  /// The command as written, for logs.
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
apps                     列出可启动的应用
heartbeat <秒>           每 5 秒读一次屏幕，测试后台存活
# 开头的行是注释；命令也可以用 ; 分隔''';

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
  'apps': CommandKind.apps,
  'heartbeat': CommandKind.heartbeat,
};

const _needArgument = {
  CommandKind.open,
  CommandKind.tap,
  CommandKind.longPress,
  CommandKind.type,
  CommandKind.sleep,
  CommandKind.heartbeat,
};

const _needNumber = {CommandKind.wait, CommandKind.sleep, CommandKind.heartbeat};

List<ScriptCommand> parseScript(String script) {
  final commands = <ScriptCommand>[];
  for (final raw in script.split(RegExp(r'[\n;]'))) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('#')) continue;

    final space = line.indexOf(' ');
    final name = (space < 0 ? line : line.substring(0, space)).toLowerCase();
    final argument = space < 0 ? null : line.substring(space + 1).trim();
    final kind = _kinds[name];
    if (kind == null) throw ScriptParseException(line, '未知命令 "$name"');
    if (_needArgument.contains(kind) && (argument == null || argument.isEmpty)) {
      throw ScriptParseException(line, '缺少参数');
    }
    if (_needNumber.contains(kind) && argument != null && int.tryParse(argument) == null) {
      throw ScriptParseException(line, '参数必须是整数');
    }
    commands.add(ScriptCommand(kind, line, argument: argument));
  }
  return commands;
}
