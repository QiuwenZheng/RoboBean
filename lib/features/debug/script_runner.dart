import 'dart:async';

import '../../core/agent/screen_formatter.dart';
import '../../core/platform/automation.dart';
import 'script.dart';

typedef LogSink = void Function(String message);

/// Runs debug scripts the way an agent step will: act, wait for the screen to
/// settle, observe again, and report whether the screen changed.
class ScriptRunner {
  ScriptRunner(this._automation, this._log);

  final Automation _automation;
  final LogSink _log;
  Observation? _last;
  String? _lastText;
  bool _cancelled = false;
  final _watch = Stopwatch();
  Duration? _cancelledAt;

  AutomationHostApi get _host => _automation.host;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _cancelledAt = _watch.elapsed;
  }

  Future<void> run(List<ScriptCommand> commands) async {
    _cancelled = false;
    _cancelledAt = null;
    final stopRequests = _automation.stopRequests.listen((_) {
      _log('收到停止请求');
      cancel();
    });
    final watch = _watch
      ..reset()
      ..start();
    try {
      if (!(await _host.getStatus()).connected) {
        _log('✖ 无障碍服务未连接，先到调试页开启');
        return;
      }
      await _host.startForegroundRun('调试脚本');
      for (var i = 0; i < commands.length && !_cancelled; i++) {
        final command = commands[i];
        final step = '${i + 1}/${commands.length}  ${command.source}';
        _log('▶ $step');
        await _showOverlay(step);
        await _execute(command);
      }
      final cancelledAt = _cancelledAt;
      _log(
        cancelledAt != null
            ? '■ 已停止，从按下停止到结束用了 ${(watch.elapsed - cancelledAt).inMilliseconds} ms'
            : '■ 完成，用时 ${watch.elapsedMilliseconds} ms',
      );
    } catch (e) {
      _log('✖ 出错: $e');
    } finally {
      await stopRequests.cancel();
      await _host.hideOverlay();
      await _host.stopForegroundRun();
    }
  }

  Future<void> _execute(ScriptCommand command) async {
    final argument = command.argument;
    switch (command.kind) {
      case CommandKind.open:
        final launched = await _host.launchApp(argument!);
        _log(launched ? '  已启动 $argument' : '  找不到应用 $argument');
        await _settleAndObserve();
      case CommandKind.tap || CommandKind.longPress:
        final id = await _resolveElement(argument!);
        await _act(
          ActionRequest(
            type: command.kind == CommandKind.tap
                ? ActionType.tap
                : ActionType.longPress,
            observationId: _last!.observationId,
            elementId: id,
          ),
        );
      case CommandKind.type:
        await _act(ActionRequest(type: ActionType.setText, text: argument));
      case CommandKind.enter:
        await _act(ActionRequest(type: ActionType.imeEnter));
      case CommandKind.scroll:
        final (direction, target) = _parseScroll(argument);
        final id = target == null ? null : await _resolveElement(target);
        await _act(
          ActionRequest(
            type: ActionType.scroll,
            direction: direction,
            observationId: id == null ? null : _last!.observationId,
            elementId: id,
          ),
        );
      case CommandKind.back:
        await _act(ActionRequest(type: ActionType.back));
      case CommandKind.home:
        await _act(ActionRequest(type: ActionType.home));
      case CommandKind.wait:
        await _settleAndObserve(
          timeoutMs: int.tryParse(argument ?? '') ?? 5000,
        );
      case CommandKind.sleep:
        await _pause(Duration(milliseconds: int.parse(argument!)));
      case CommandKind.observe:
        _log(formatObservation(await _observe()));
      case CommandKind.apps:
        for (final app in await _host.listLaunchableApps()) {
          _log('  ${app.label}  ${app.packageName}');
        }
      case CommandKind.heartbeat:
        await _heartbeat(Duration(seconds: int.parse(argument!)));
    }
  }

  Future<void> _act(ActionRequest request) async {
    final result = await _host.perform(request);
    _log(
      result.success
          ? '  结果: 成功（${result.method}）'
          : '  结果: 失败 ${result.error ?? ''}',
    );
    await _settleAndObserve();
  }

  Future<void> _settleAndObserve({int timeoutMs = 5000}) async {
    final before = _lastText;
    final watch = Stopwatch()..start();
    final settled = await _host.waitForIdle(400, timeoutMs);
    final observation = await _observe();
    final change = before == null
        ? ''
        : (_lastText == before ? ' · 界面无变化' : ' · 界面已变化');
    _log(
      '  ${settled ? '界面稳定' : '等待超时'} ${watch.elapsedMilliseconds} ms'
      ' · 前台 ${observation.packageName}'
      ' · ${observation.elements.length} 个元素$change',
    );
  }

  Future<Observation> _observe() async {
    final observation = await _host.observe();
    _last = observation;
    _lastText = formatObservation(observation);
    return observation;
  }

  /// 根据数字编号或文本的最佳匹配结果，解析出元素编号。
  /// 完全匹配优先于部分匹配，可交互元素优先于纯文本元素。
  Future<int> _resolveElement(String target) async {
    final id = int.tryParse(target);
    final observation = _last ?? await _observe();
    if (id != null) return id;

    final query = target.replaceAll('"', '').toLowerCase();
    UiElement? best;
    var bestScore = -1;
    for (final element in observation.elements) {
      final labels = [
        element.text,
        element.description,
      ].whereType<String>().map((s) => s.toLowerCase());
      if (!labels.any((label) => label.contains(query))) continue;
      final score =
          (labels.contains(query) ? 2 : 0) + (_isInteractive(element) ? 1 : 0);
      if (score > bestScore) {
        best = element;
        bestScore = score;
      }
    }
    if (best == null) throw StateError('屏幕上找不到 "$query"');
    _log('  "$query" → [${best.id}] ${describeElement(best)}');
    return best.id;
  }

  bool _isInteractive(UiElement e) =>
      e.clickable || e.longClickable || e.editable || e.checkable;

  (ScrollDirection, String?) _parseScroll(String? argument) {
    final words = (argument ?? '')
        .split(' ')
        .where((w) => w.isNotEmpty)
        .toList();
    final direction = ScrollDirection.values
        .where((d) => d.name == words.firstOrNull)
        .firstOrNull;
    final rest = (direction == null ? words : words.skip(1)).join(' ');
    return (direction ?? ScrollDirection.down, rest.isEmpty ? null : rest);
  }

  Future<void> _heartbeat(Duration total) async {
    final watch = Stopwatch()..start();
    var beat = 0;
    while (!_cancelled && watch.elapsed < total) {
      beat++;
      final observation = await _observe();
      final line =
          '心跳 #$beat · ${watch.elapsed.inSeconds}s · 前台 ${observation.packageName}'
          ' · ${observation.elements.length} 个元素';
      _log('  $line');
      await _showOverlay(line);
      await _pause(const Duration(seconds: 5));
    }
  }

  /// Waits [duration], returning early once the run is cancelled.
  Future<void> _pause(Duration duration) async {
    final end = _watch.elapsed + duration;
    while (!_cancelled && _watch.elapsed < end) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  bool _overlayFailed = false;

  /// A failing overlay should not stop the run, but is worth one log line.
  Future<void> _showOverlay(String text) async {
    try {
      await _host.showOverlay(text);
    } catch (e) {
      if (_overlayFailed) return;
      _overlayFailed = true;
      _log('  悬浮条显示失败: $e');
    }
  }
}
