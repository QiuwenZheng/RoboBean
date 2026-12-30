import 'package:robobean/features/debug/script.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('splits on newlines and semicolons and skips comments', () {
    final commands = parseScript('''
open com.android.settings; tap 显示和亮度
# 一行注释

scroll down 3
wait
observe''');

    expect(commands.map((c) => c.kind), [
      CommandKind.open,
      CommandKind.tap,
      CommandKind.scroll,
      CommandKind.wait,
      CommandKind.observe,
    ]);
    expect(commands.map((c) => c.argument), [
      'com.android.settings',
      '显示和亮度',
      'down 3',
      null,
      null,
    ]);
  });

  test('repeat 重复后面的全部命令', () {
    final commands = parseScript('home;repeat 2;back;observe');

    expect(commands.map((c) => c.source), [
      'home',
      'back',
      'observe',
      'back',
      'observe',
    ]);
    expect(() => parseScript('repeat'), throwsA(isA<ScriptParseException>()));
  });

  test('command names are case-insensitive', () {
    expect(parseScript('LongPress 5').single.kind, CommandKind.longPress);
    expect(parseScript('longgesture 5').single.kind, CommandKind.longGesture);
  });

  test('rejects unknown commands, missing and non-numeric arguments', () {
    expect(() => parseScript('click 3'), throwsA(isA<ScriptParseException>()));
    expect(() => parseScript('tap'), throwsA(isA<ScriptParseException>()));
    expect(
      () => parseScript('sleep soon'),
      throwsA(isA<ScriptParseException>()),
    );
    expect(
      () => parseScript('vision maybe'),
      throwsA(isA<ScriptParseException>()),
    );
    expect(parseScript('vision auto').single.kind, CommandKind.vision);
  });
}
