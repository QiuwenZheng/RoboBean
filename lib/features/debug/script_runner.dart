import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/agent/phone_agent.dart';
import '../../core/agent/run_record.dart';
import '../../core/agent/screen_formatter.dart';
import '../../core/llm/chat_types.dart';
import '../../core/platform/automation.dart';
import 'script.dart';

/// 按 Agent 执行一步的方式运行调试脚本：执行动作，等待界面稳定，重新观察，并报告界面是否变化。
/// 每次运行新建一个。
class ScriptRunner {
  ScriptRunner(this._automation, this._log, this._createModel);

  final Automation _automation;
  final void Function(String message) _log;

  /// `agent` 和 `ask` 命令用它创建模型客户端。
  final Future<ChatModel> Function() _createModel;

  /// 正在执行的任务。结束后清空：它保存着整个过程的截图，脚本可能连着跑几十个任务。
  PhoneAgent? _agent;
  Observation? _last;
  String? _lastText;
  final _stop = Completer<void>();
  final _watch = Stopwatch();
  Duration? _cancelledAt;
  int _screenshots = 0;

  /// 每个 agent 任务历次运行的结果，脚本结束时汇总。
  final _results = <String, List<AgentResult>>{};

  /// `vision` 命令设置，之后创建的 Agent 按它附截图。
  ScreenshotMode _screenshotMode = ScreenshotMode.auto;

  /// `patience` 命令设置，之后的 Agent 提问时最多等这么久。
  Duration _patience = const Duration(minutes: 5);

  /// 上一个 agent 任务的记录和结果，`resume` 用。停止会结束整个脚本，所以要跨脚本保留。
  static (RunRecord, AgentResult)? _previous;

  AutomationHostApi get _host => _automation.host;

  bool get _cancelled => _stop.isCompleted;

  void cancel() {
    if (_cancelled) return;
    _cancelledAt = _watch.elapsed;
    _stop.complete();
    _agent?.cancel();
  }

  /// 运行脚本。命令出错和停止都只记日志，只有收尾失败时才抛出异常。
  Future<void> run(List<ScriptCommand> commands) async {
    final stopRequests = _automation.stopRequests.listen((_) {
      // 先停再记日志：写日志失败也不能让停止失效。
      cancel();
      _log('收到停止请求');
    });
    _watch.start();
    try {
      if (!(await _host.getStatus()).connected) {
        _log('✖ 无障碍服务未连接，先到设置 > 手机操作里开启');
        return;
      }
      await _host.startForegroundRun();
      for (var i = 0; i < commands.length && !_cancelled; i++) {
        final command = commands[i];
        final step = '${i + 1}/${commands.length}  ${command.source}';
        _log('▶ $step');
        await _host.showOverlay(step);
        if (_cancelled) break;
        await _execute(command);
      }
      _logResults();
      final cancelledAt = _cancelledAt;
      _log(
        cancelledAt != null
            ? '■ 已停止，从按下停止到结束用了 ${(_watch.elapsed - cancelledAt).inMilliseconds} ms'
            : '■ 完成，用时 ${_watch.elapsedMilliseconds} ms',
      );
    } catch (e) {
      _log('✖ 出错: $e');
    } finally {
      await stopRequests.cancel();
      try {
        await _host.hideOverlay();
      } finally {
        await _host.stopForegroundRun();
      }
    }
  }

  Future<void> _execute(ScriptCommand command) async {
    final argument = command.argument;
    switch (command.kind) {
      case CommandKind.open:
        final launched = await _host.launchApp(argument!);
        _log(launched ? '  已启动 $argument' : '  找不到应用 $argument');
        await _settleAndObserve();
      case CommandKind.tap ||
          CommandKind.longPress ||
          CommandKind.gesture ||
          CommandKind.longGesture:
        final id = await _resolveElement(argument!);
        await _act(
          ActionRequest(
            type: command.kind.name.startsWith('long')
                ? ActionType.longPress
                : ActionType.tap,
            gesture: command.kind.name.toLowerCase().contains('gesture'),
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
            observationId: _last?.observationId,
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
      case CommandKind.screenshot:
        await _screenshot();
      case CommandKind.apps:
        for (final app in await _host.listLaunchableApps()) {
          _log('  ${app.label}  ${app.packageName}');
        }
      case CommandKind.heartbeat:
        await _heartbeat(Duration(seconds: int.parse(argument!)));
      case CommandKind.ask:
        await _ask(argument!);
      case CommandKind.vision:
        _screenshotMode = switch (argument) {
          'on' => ScreenshotMode.always,
          'off' => ScreenshotMode.never,
          _ => ScreenshotMode.auto,
        };
      case CommandKind.patience:
        _patience = Duration(seconds: int.parse(argument!));
      case CommandKind.agent || CommandKind.resume:
        final previous = command.kind == CommandKind.resume ? _previous : null;
        final record = previous?.$1 ?? RunRecord();
        final goal = [
          argument!,
          if (previous != null)
            resumeNote(record, previous.$2.outcome.label, previous.$2.summary),
        ].join('\n');
        record.ask(argument);
        final agent = PhoneAgent(
          automation: _automation,
          model: await _createModel(),
          log: _log,
          screenshots: _screenshotMode,
          replyTimeout: _patience,
        );
        // 创建模型期间可能按了停止，这时不能再读屏。
        if (_cancelled) return;
        _agent = agent;
        final result = await agent.run(goal, record: record);
        _previous = (record, result);
        (_results[argument] ??= []).add(result);
        _agent = null;
        // Agent 操作过屏幕，之前的观察已经过时。
        _last = null;
        _lastText = null;
    }
  }

  /// 成功与否是模型自己说的，真正做没做对还要看日志或手机。
  void _logResults() {
    for (final MapEntry(key: goal, value: results) in _results.entries) {
      String average(num Function(AgentResult r) of) =>
          (results.map(of).reduce((a, b) => a + b) / results.length)
              .toStringAsFixed(1);
      final outcomes = results.map((r) => r.outcome.label).join('、');
      _log(
        '◆ 汇总「$goal」：$outcomes · 平均 ${average((r) => r.steps)} 步'
        ' · ${average((r) => r.elapsed.inMilliseconds / 1000)} s'
        ' · 输入 ${average((r) => r.usage.promptTokens)} tokens'
        '（缓存命中 ${average((r) => r.usage.cachedPromptTokens)}）',
      );
    }
  }

  Future<void> _act(ActionRequest request) async {
    // 按文字找元素要先读屏，这期间可能按了停止。
    if (_cancelled) return;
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
    final settled = await _unlessCancelled(_host.waitForIdle(400, timeoutMs));
    if (settled == null || _cancelled) return;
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

  /// 截图存进 App 私有目录，用 adb 取出来看：
  /// `adb exec-out run-as io.github.qiuwenzheng.robobean cat app_flutter/screenshot-1.png > shot.png`
  Future<Screenshot?> _screenshot() async {
    // 先等界面稳定再读屏：原生层按最近一次观察画框，那次观察可能早已过时（比如上一轮脚本最后停在桌面），
    // 而 adb 刚把 App 调到前台时开屏动画还没放完（实测）。
    await _settleAndObserve();
    if (_cancelled) return null;
    final watch = Stopwatch()..start();
    final Screenshot shot;
    try {
      shot = await _host.screenshot(0);
    } on PlatformException catch (e) {
      // 只记日志不中断脚本，方便连着截几张测系统的最短截图间隔。
      _log('  ✖ ${e.message}');
      return null;
    }
    final milliseconds = watch.elapsedMilliseconds;
    final name = 'screenshot-${++_screenshots}.png';
    final directory = await getApplicationDocumentsDirectory();
    await File('${directory.path}/$name').writeAsBytes(shot.png);
    _log(
      '  截图 ${shot.width}×${shot.height} · ${shot.png.length ~/ 1024} KB'
      ' · $milliseconds ms → app_flutter/$name',
    );
    return shot;
  }

  /// 只把截图和问题发给模型，不带 UI 树，看它能不能看懂截图、认出编号。
  Future<void> _ask(String question) async {
    final model = await _createModel();
    final shot = await _screenshot();
    // 截图期间可能按了停止：截图本身没法打断，但不能再去请求模型。
    if (shot == null || _cancelled) return;
    final watch = Stopwatch()..start();
    final response = await _unlessCancelled(
      model.chat([
        UserMessage(question, images: [shot.png]),
      ], cancel: _stop.future),
    );
    if (response == null) return;
    final usage = response.usage;
    _log(
      '  模型 ${watch.elapsedMilliseconds} ms · 输入 ${usage.promptTokens} tokens'
      ' · 输出 ${usage.completionTokens}',
    );
    _log('  模型说：${response.message.content?.trim()}');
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
    final direction = ScrollDirection.values.asNameMap()[words.firstOrNull];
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
      await _host.showOverlay(line);
      await _pause(const Duration(seconds: 5));
    }
  }

  /// 等 [future] 完成；运行被取消时立即返回 null，不再等它（它在原生侧会自己超时结束）。
  Future<T?> _unlessCancelled<T>(Future<T> future) =>
      Future.any<T?>([future, _stop.future.then((_) => null)]);

  /// 等待 [duration]，运行被取消时提前返回。
  Future<void> _pause(Duration duration) async {
    await _unlessCancelled(Future<void>.delayed(duration));
  }
}
