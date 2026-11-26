import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

import '../llm/chat_types.dart';
import '../platform/automation.dart';
import 'phone_tools.dart';
import 'screen_formatter.dart';

typedef AgentLog = void Function(String message);

enum AgentOutcome {
  succeeded('成功'),
  failed('失败'),
  needsUser('需要用户处理'),
  cancelled('已停止'),
  stepLimit('超出步数'),
  timeLimit('超时'),
  error('出错');

  const AgentOutcome(this.label);

  final String label;
}

/// 什么时候给模型附截图（设计文档 5.2）。
enum ScreenshotMode {
  /// 从不附图，只用 UI 树：模型不支持图片，或者做只用 UI 树的对照。
  never,

  /// 模型调用 look_at_screen，或者上一步之后界面没变化时附图。
  auto,

  /// 每一步都附图（强制视觉模式，设计文档第 13 节）。
  always,
}

class AgentResult {
  const AgentResult({
    required this.outcome,
    required this.summary,
    required this.steps,
    required this.elapsed,
    required this.usage,
  });

  final AgentOutcome outcome;
  final String summary;
  final int steps;
  final Duration elapsed;
  final ChatUsage usage;
}

/// 手机操作子 Agent（设计文档 6.1–6.3）。每一步：观察屏幕，问模型下一步做什么，执行，
/// 等界面稳定，直到模型调用 finish 或触发停止条件。M1 版本没有风险确认，也不持久化。
class PhoneAgent {
  PhoneAgent({
    required this._automation,
    required this._model,
    required this._log,
    this.manageSession = true,
    this.maxSteps = 30,
    this.maxDuration = const Duration(minutes: 10),
    this.maxModelErrors = 3,
    this.screenshots = ScreenshotMode.auto,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final Automation _automation;
  final ChatModel _model;
  final AgentLog _log;
  final DateTime Function() _clock;

  /// 为 false 时由调用方负责前台服务、悬浮条和停止请求（调试脚本里的 agent 命令就是这样）。
  final bool manageSession;
  final int maxSteps;
  final Duration maxDuration;

  /// 模型连续这么多次请求失败或没给出可用的工具调用，就放弃。
  final int maxModelErrors;

  final ScreenshotMode screenshots;

  final _stop = Completer<void>();
  final _history = <String>[];
  Observation? _observation;
  String _screen = '';
  String? _feedback;
  List<AppInfo>? _apps;
  ChatUsage _usage = const ChatUsage();
  String? _lastSignature;
  int _repeats = 0;
  final _visits = <String, int>{};
  bool _overlayFailed = false;

  /// 下一步要附截图：模型调用了 look_at_screen，或者上一步之后界面没变化。
  bool _wantScreenshot = false;

  /// 这一步发给模型的请求里附了截图。只有这时才允许按坐标点击。
  bool _screenshotShown = false;

  AutomationHostApi get _host => _automation.host;

  bool get _cancelled => _stop.isCompleted;

  void cancel() {
    if (!_cancelled) _stop.complete();
  }

  /// 执行任务 [goal]。不会抛出异常：出错也作为 [AgentResult] 返回。
  Future<AgentResult> run(String goal) async {
    final watch = Stopwatch()..start();
    var steps = 0;
    var modelErrors = 0;
    StreamSubscription<void>? stopRequests;

    AgentResult end(AgentOutcome outcome, String summary) {
      final seconds = (watch.elapsedMilliseconds / 1000).toStringAsFixed(1);
      _log(
        '◆ 任务结束：${outcome.label} · $steps 步 · $seconds s'
        ' · 输入 ${_usage.promptTokens} tokens（缓存命中 ${_usage.cachedPromptTokens}）'
        ' · 输出 ${_usage.completionTokens} · $summary',
      );
      return AgentResult(
        outcome: outcome,
        summary: summary,
        steps: steps,
        elapsed: watch.elapsed,
        usage: _usage,
      );
    }

    _log('◆ 任务：$goal');
    try {
      if (manageSession) {
        stopRequests = _automation.stopRequests.listen((_) => cancel());
        if (!(await _host.getStatus()).connected) {
          return end(AgentOutcome.error, '无障碍服务未连接');
        }
        await _host.startForegroundRun('执行任务');
      }
      await _observe();

      while (true) {
        if (_cancelled) return end(AgentOutcome.cancelled, '用户停止了任务');
        // 由代码强制停下，不交给模型判断：M1 实测模型会把锁屏当成"系统遮罩"，还会尝试上滑解锁。
        if (_observation!.locked) {
          return end(
            AgentOutcome.needsUser,
            '手机锁屏了。请先解锁再重新运行任务，Andrent 不会替你解锁。',
          );
        }
        if (steps >= maxSteps) {
          return end(AgentOutcome.stepLimit, '达到 $maxSteps 步上限');
        }
        if (watch.elapsed > maxDuration) {
          return end(
            AgentOutcome.timeLimit,
            '超过 ${maxDuration.inMinutes} 分钟上限',
          );
        }

        final observation = _observation!;
        _log(
          '── 观察 #${observation.observationId} · ${observation.packageName}'
          ' · ${observation.elements.length} 个元素',
        );
        _log(_screen);
        final attach = switch (screenshots) {
          ScreenshotMode.never => false,
          ScreenshotMode.auto => _wantScreenshot,
          ScreenshotMode.always => true,
        };
        final image = attach ? await _screenshot() : null;
        // 截图期间可能按了停止，这时不能再去请求模型。
        if (_cancelled) continue;
        _wantScreenshot = false;
        _screenshotShown = image != null;
        final messages = [
          const SystemMessage(phoneAgentSystemPrompt),
          UserMessage(_buildPrompt(goal), images: [?image]),
        ];
        _feedback = null;

        final modelWatch = Stopwatch()..start();
        final ChatResponse? response;
        try {
          response = await _unlessCancelled(
            _model.chat(
              messages,
              tools: phoneTools,
              requireTool: true,
              cancel: _stop.future,
            ),
          );
        } on LlmException catch (e) {
          modelErrors++;
          _log('  ✖ 模型请求失败（$modelErrors/$maxModelErrors）：$e');
          if (modelErrors >= maxModelErrors) {
            return end(AgentOutcome.error, '模型连续 $maxModelErrors 次请求失败：$e');
          }
          await _pause(Duration(seconds: 2 * modelErrors));
          continue;
        }
        if (response == null) continue;

        _usage += response.usage;
        _logModelReply(response, modelWatch.elapsedMilliseconds);

        final call = response.message.toolCalls.firstOrNull;
        Map<String, dynamic>? args;
        String? problem;
        if (call == null) {
          problem = '你上一次没有调用工具。每一步都必须调用且只调用一个工具。';
        } else {
          try {
            args = call.decodeArguments();
          } on FormatException catch (e) {
            problem = '你上一次调用 ${call.name} 的参数不是合法的 JSON（${e.message}），请重新调用。';
          }
        }
        if (problem != null) {
          modelErrors++;
          _feedback = problem;
          _log('  ✖ $problem');
          if (modelErrors >= maxModelErrors) {
            return end(AgentOutcome.error, '模型连续 $maxModelErrors 次没有给出可用的工具调用');
          }
          continue;
        }
        modelErrors = 0;
        if (response.message.toolCalls.length > 1) {
          _feedback =
              '你一次调用了 ${response.message.toolCalls.length} 个工具，只执行了第一个（${call!.name}）。每次只调用一个。';
        }

        steps++;
        final stop = await _runTool(steps, call!.name, args!);
        if (stop != null) return end(stop.$1, stop.$2);
      }
    } catch (e) {
      return end(AgentOutcome.error, '出错：$e');
    } finally {
      await stopRequests?.cancel();
      if (manageSession) {
        await _cleanUp('隐藏悬浮条', _host.hideOverlay);
        await _cleanUp('停止前台服务', _host.stopForegroundRun);
      }
    }
  }

  /// 执行一个工具。返回非 null 表示任务到此结束。
  Future<(AgentOutcome, String)?> _runTool(
    int step,
    String name,
    Map<String, dynamic> args,
  ) async {
    final description = _describeCall(name, args);
    final purpose = _string(args['purpose']);
    final signature = '$name ${jsonEncode(_withoutCommentary(args))}';
    // 动作之前的界面 + 动作本身，用来发现在几个界面之间来回兜圈子。
    final visitKey = '${_screen.hashCode} $signature';
    _log('▶ 步骤 $step：$description${purpose == null ? '' : '（$purpose）'}');
    await _showOverlay('步骤 $step：${purpose ?? description}');
    // 等悬浮条更新期间用户可能按了停止。
    if (_cancelled) return null;

    final String result;
    switch (name) {
      case 'finish':
        return (
          args['success'] == true
              ? AgentOutcome.succeeded
              : AgentOutcome.failed,
          _string(args['summary']) ?? '',
        );
      case 'ask_user':
        return (AgentOutcome.needsUser, _string(args['question']) ?? '需要用户处理');
      case 'tap':
        result = await _tap(args);
      case 'long_press':
        result = await _elementAction(ActionType.longPress, args);
      case 'type_text':
        result = await _typeText(args);
      case 'scroll':
        result = await _scroll(args);
      case 'back':
        result = await _perform(ActionRequest(type: ActionType.back));
      case 'home':
        result = await _perform(ActionRequest(type: ActionType.home));
      case 'open_app':
        result = await _openApp(args);
      case 'wait':
        final seconds = (_int(args['seconds']) ?? 2).clamp(1, 10);
        await _pause(Duration(seconds: seconds));
        result = '等了 $seconds 秒';
      case 'look_at_screen':
        _wantScreenshot = true;
        result = screenshots == ScreenshotMode.never
            ? '失败：这次任务不附截图，只能根据文字描述操作'
            : '下一步会附上截图';
      case 'set_alarm':
        result = await _setAlarm(args);
      case 'open_settings':
        result = await _openSettings(args);
      case 'create_calendar_event':
        result = await _createEvent(args);
      default:
        result = '失败：没有叫 $name 的工具';
    }
    if (_cancelled) return null;

    final before = _screen;
    await _settleAndObserve();
    final changed = _screen != before;
    // 文字描述看不出为什么没变化，下一步附上截图（设计文档 5.2）。
    if (!changed) _wantScreenshot = true;
    final note = _string(args['note']);
    _history.add(
      '步骤 $step｜$description → $result，${changed ? '界面已变化' : '界面无变化'}'
      '${note == null ? '' : '｜记录：$note'}',
    );
    _log('  $result · ${changed ? '界面已变化' : '界面无变化'}');

    // 等待本来就可能连续几次没变化，不算重复。
    if (name == 'wait') return null;
    _repeats = !changed && signature == _lastSignature ? _repeats + 1 : 0;
    _lastSignature = signature;
    if (_repeats >= 2) {
      return (AgentOutcome.needsUser, '同一个动作连续 3 次界面都没有变化，已停下来');
    }
    // 界面每次都变，但在同一个界面上反复做同一件事，也是在兜圈子：先提醒，还不改就停。
    final visits = _visits[visitKey] = (_visits[visitKey] ?? 0) + 1;
    if (visits >= 5) {
      return (AgentOutcome.needsUser, '在同一个界面上把同一个操作重复了 5 次，已停下来');
    }
    if (visits >= 3) {
      _feedback =
          '你已经在同一个界面上做过 $visits 次完全相同的操作（$description），'
          '说明这条路走不通，或者结果早就确认过了。换一种做法，或者直接调用 finish。';
    }
    return null;
  }

  /// 优先按元素编号点；没有编号时按截图上的 0–1000 归一化坐标点（设计文档 5.3）。
  Future<String> _tap(Map<String, dynamic> args) async {
    if (args['element'] != null) return _elementAction(ActionType.tap, args);
    final point = args['point'];
    final x = point is List && point.length == 2 ? _int(point[0]) : null;
    final y = point is List && point.length == 2 ? _int(point[1]) : null;
    if (x == null || y == null || x < 0 || x > 1000 || y < 0 || y > 1000) {
      return '失败：需要 element，或者 0–1000 之间的 point 坐标 [x, y]';
    }
    // 坐标只能来自这一步的截图，否则就是在旧画面上盲点。
    if (!_screenshotShown) {
      return '失败：这一步没有截图，不能按坐标点击，先调用 look_at_screen';
    }
    final seen = _observation!;
    // 和原生层一样限制在屏幕内：x=1000 换算出的 1080 在屏幕外，原生层会点在 1079。
    // 核对的点和实际点下去的点必须是同一个。
    final px = (x * seen.screenWidth / 1000).clamp(0, seen.screenWidth - 1).toDouble();
    final py = (y * seen.screenHeight / 1000).clamp(0, seen.screenHeight - 1).toDouble();
    // 坐标手势没有节点可核对（元素编号由原生层核对，见设计文档 5.2）。模型看完截图要想几秒，
    // 这期间可能切了应用、转了屏、弹了窗，所以重新读屏：前台应用、屏幕尺寸或点击位置上的元素变了就不点。
    // 不比整屏：视频进度这类一直在变的内容会让坐标点击永远点不下去。
    await _observe();
    final now = _observation!;
    if (now.packageName != seen.packageName ||
        now.screenWidth != seen.screenWidth ||
        now.screenHeight != seen.screenHeight ||
        _targetAt(now, px, py) != _targetAt(seen, px, py)) {
      return '失败：截图之后屏幕方向或这个位置的内容变了，没有点击，请看新的屏幕再决定';
    }
    return _perform(ActionRequest(type: ActionType.tap, x: px, y: py));
  }

  /// 点在 ([x], [y]) 时会落到的元素的简述：最上层窗口里最深的那个；没有元素时为 null。
  /// 元素按窗口从上到下排列，同一窗口里越靠后越深。
  String? _targetAt(Observation observation, double x, double y) {
    UiElement? hit;
    for (final e in observation.elements) {
      if (hit != null && e.windowIndex != hit.windowIndex) break;
      if (x >= e.left && x < e.right && y >= e.top && y < e.bottom) hit = e;
    }
    if (hit == null) return null;
    return '${hit.role} ${hit.text} ${hit.description} '
        '${hit.left},${hit.top},${hit.right},${hit.bottom}';
  }

  Future<String> _elementAction(ActionType type, Map<String, dynamic> args) {
    final id = _int(args['element']);
    if (id == null || !_hasElement(id)) {
      return Future.value('失败：当前屏幕没有编号为 ${args['element']} 的元素');
    }
    return _perform(
      ActionRequest(
        type: type,
        observationId: _observation!.observationId,
        elementId: id,
      ),
    );
  }

  Future<String> _typeText(Map<String, dynamic> args) async {
    final text = _string(args['text']);
    if (text == null) return '失败：缺少要输入的 text';
    final id = _int(args['element']);
    if (id != null && !_hasElement(id)) {
      return '失败：当前屏幕没有编号为 $id 的元素';
    }
    final observationId = id == null ? null : _observation!.observationId;
    var result = await _perform(
      ActionRequest(
        type: ActionType.setText,
        text: text,
        observationId: observationId,
        elementId: id,
      ),
    );
    if (args['submit'] == true && result.startsWith('成功')) {
      // 回车发给刚输入的那个输入框：SET_TEXT 不会移动焦点，不指定的话会落到当前有焦点的别的输入框上。
      final enter = await _perform(
        ActionRequest(
          type: ActionType.imeEnter,
          observationId: observationId,
          elementId: id,
        ),
      );
      result = '$result；回车$enter';
    }
    return result;
  }

  Future<String> _scroll(Map<String, dynamic> args) {
    final direction =
        ScrollDirection.values
            .where((d) => d.name == args['direction'])
            .firstOrNull ??
        ScrollDirection.down;
    final id = _int(args['element']);
    if (id != null && !_hasElement(id)) {
      return Future.value('失败：当前屏幕没有编号为 $id 的元素');
    }
    return _perform(
      ActionRequest(
        type: ActionType.scroll,
        direction: direction,
        observationId: id == null ? null : _observation!.observationId,
        elementId: id,
      ),
    );
  }

  Future<String> _openApp(Map<String, dynamic> args) async {
    final query = _string(args['app']);
    if (query == null) return '失败：缺少 app';
    final apps = _apps ??= await _host.listLaunchableApps();
    final app = matchApp(apps, query);
    if (app == null) return '失败：已安装的应用里找不到"$query"';
    final launched = await _host.launchApp(app.packageName);
    return launched
        ? '已打开 ${app.label}（${app.packageName}）'
        : '失败：无法启动 ${app.label}';
  }

  Future<String> _setAlarm(Map<String, dynamic> args) async {
    final hour = _int(args['hour']);
    final minute = _int(args['minute']);
    if (hour == null ||
        minute == null ||
        hour < 0 ||
        hour > 23 ||
        minute < 0 ||
        minute > 59) {
      return '失败：hour 要在 0–23、minute 要在 0–59 之间';
    }
    final time = '${_two(hour)}:${_two(minute)}';
    return await _host.setAlarm(hour, minute, _string(args['label']))
        ? '已请求设置 $time 的闹钟'
        : '失败：没有应用能处理设闹钟';
  }

  Future<String> _openSettings(Map<String, dynamic> args) async {
    final page = _string(args['page']);
    if (page == null || !settingsPages.containsKey(page)) {
      return '失败：不认识的设置页 $page';
    }
    return await _host.openSettings(page)
        ? '已打开设置页：${settingsPages[page]}'
        : '失败：打不开设置页 $page';
  }

  Future<String> _createEvent(Map<String, dynamic> args) async {
    final title = _string(args['title']);
    final start = DateTime.tryParse(_string(args['start']) ?? '');
    if (title == null || start == null) {
      return '失败：需要 title 和 yyyy-MM-ddTHH:mm 格式的 start';
    }
    final end =
        DateTime.tryParse(_string(args['end']) ?? '') ??
        start.add(const Duration(hours: 1));
    final opened = await _host.insertCalendarEvent(
      title,
      start.millisecondsSinceEpoch,
      end.millisecondsSinceEpoch,
      _string(args['location']),
      _string(args['notes']),
    );
    return opened ? '已打开新建日程页面并填好内容，还需要点保存' : '失败：没有日历应用能新建日程';
  }

  Future<String> _perform(ActionRequest request) async {
    // 一个工具可能连发两个动作（输入后回车），停止后后面那个不能再发。
    if (_cancelled) return '已停止，没有执行';
    final result = await _host.perform(request);
    return result.success
        ? '成功（${_methodLabels[result.method] ?? result.method}）'
        : '失败：${result.error ?? '原因不明'}';
  }

  String _buildPrompt(String goal) {
    final prompt = StringBuffer()
      ..writeln('任务：$goal')
      ..writeln('当前时间：${formatAgentTime(_clock())}')
      ..writeln()
      ..writeln('已执行的步骤：');
    if (_history.isEmpty) {
      prompt.writeln('（还没有）');
    } else {
      _history.forEach(prompt.writeln);
    }
    final feedback = _feedback;
    if (feedback != null) {
      prompt
        ..writeln()
        ..writeln('注意：$feedback');
    }
    prompt
      ..writeln()
      ..writeln('当前屏幕（观察 #${_observation!.observationId}）：');
    if (_observation!.packageName == andrentPackage) {
      prompt.writeln('（这是 Andrent 自己的界面，不要在这里操作）');
    }
    if (_screenshotShown) {
      prompt.writeln('（附图是这一屏的截图，可交互元素画了框，框上的编号和下面一致）');
    }
    prompt.write(_screen);
    return prompt.toString();
  }

  /// 日志里的一行，例如 `tap [12]「显示和亮度」`。
  String _describeCall(String name, Map<String, dynamic> args) {
    final rest = _withoutCommentary(args);
    final id = _int(rest.remove('element'));
    final target = id == null ? '' : ' [$id]${_elementLabel(id)}';
    return '$name$target${rest.isEmpty ? '' : ' ${jsonEncode(rest)}'}';
  }

  String _elementLabel(int id) {
    final element = _observation?.elements.where((e) => e.id == id).firstOrNull;
    if (element == null) return '';
    final label = element.text ?? element.description ?? element.viewId;
    return label == null ? '' : '「$label」';
  }

  bool _hasElement(int id) =>
      _observation?.elements.any((e) => e.id == id) ?? false;

  void _logModelReply(ChatResponse response, int milliseconds) {
    final usage = response.usage;
    final reasoning = response.message.reasoning;
    _log(
      '  模型 $milliseconds ms · 输入 ${usage.promptTokens}（缓存命中 ${usage.cachedPromptTokens}）'
      ' · 输出 ${usage.completionTokens}'
      '${reasoning == null ? '' : ' · 思考 ${reasoning.length} 字'}',
    );
    final content = response.message.content?.trim();
    if (content != null && content.isNotEmpty) _log('  模型说：$content');
  }

  Future<void> _observe() async {
    final observation = await _host.observe();
    _observation = observation;
    _screen = formatObservation(observation);
  }

  /// 按当前这次观察截一张带编号的图；任务被停止或截图失败时返回 null。
  /// 截图只是补充信息：失败时这一步照常只用文字描述，不让本来能做的任务出错结束。
  Future<Uint8List?> _screenshot() async {
    try {
      final shot = await _unlessCancelled(_host.screenshot(_screenshotMaxEdge));
      if (shot != null) {
        _log('  附截图 ${shot.width}×${shot.height} · ${shot.jpeg.length ~/ 1024} KB');
      }
      return shot?.jpeg;
    } on PlatformException catch (e) {
      _log('  ✖ ${e.message}，这一步只用文字描述');
      return null;
    }
  }

  Future<void> _settleAndObserve() async {
    final settled = await _unlessCancelled(_host.waitForIdle(400, 5000));
    if (settled == null) return;
    await _observe();
  }

  /// 等 [future] 完成；任务被取消时立即返回 null，不再等它。
  Future<T?> _unlessCancelled<T>(Future<T> future) =>
      Future.any<T?>([future, _stop.future.then((_) => null)]);

  Future<void> _pause(Duration duration) async {
    await _unlessCancelled(Future<void>.delayed(duration));
  }

  Future<void> _showOverlay(String text) async {
    try {
      await _host.showOverlay(text);
    } catch (e) {
      if (_overlayFailed) return;
      _overlayFailed = true;
      _log('  悬浮条显示失败: $e');
    }
  }

  Future<void> _cleanUp(String what, Future<void> Function() step) async {
    try {
      await step();
    } catch (e) {
      _log('✖ $what失败: $e');
    }
  }
}

/// Andrent 自己的包名：Agent 不应该操作它自己的界面。
const andrentPackage = 'io.github.qiuwenzheng.andrent';

/// 截图长边的像素上限。M2 改成按模型能力配置（设计文档 8.2 的 maxImageEdge）。
const _screenshotMaxEdge = 1280;

const _methodLabels = {
  'node': '控件动作',
  'gesture': '手势',
  'global': '系统按键',
};

/// 按包名、名称完全一致、名称开头、名称包含的顺序找应用。
AppInfo? matchApp(List<AppInfo> apps, String query) {
  final q = query.trim().toLowerCase();
  bool label(AppInfo app, bool Function(String) test) =>
      test(app.label.toLowerCase());
  return apps.where((a) => a.packageName.toLowerCase() == q).firstOrNull ??
      apps.where((a) => label(a, (l) => l == q)).firstOrNull ??
      apps.where((a) => label(a, (l) => l.startsWith(q))).firstOrNull ??
      apps.where((a) => label(a, (l) => l.contains(q))).firstOrNull;
}

/// 例如 `2026-11-19 21:30 星期四`。
String formatAgentTime(DateTime time) {
  const weekdays = ['星期一', '星期二', '星期三', '星期四', '星期五', '星期六', '星期日'];
  // 只写 00:41 时模型会读成中午 12:41（M1 实测），所以带上时段。
  final period = switch (time.hour) {
    < 6 => '凌晨',
    < 12 => '上午',
    < 13 => '中午',
    < 18 => '下午',
    _ => '晚上',
  };
  return '${time.year}-${_two(time.month)}-${_two(time.day)}'
      ' ${_two(time.hour)}:${_two(time.minute)}（$period）${weekdays[time.weekday - 1]}';
}

String _two(int value) => value.toString().padLeft(2, '0');

String? _string(Object? value) {
  final text = value?.toString().trim();
  return text == null || text.isEmpty ? null : text;
}

int? _int(Object? value) => switch (value) {
  int v => v,
  num v => v.toInt(),
  String v => int.tryParse(v.trim()),
  _ => null,
};

/// 去掉只用于说明的 purpose 和 note，剩下的才是真正决定动作的参数。
Map<String, dynamic> _withoutCommentary(Map<String, dynamic> args) =>
    Map.of(args)
      ..remove('purpose')
      ..remove('note');
