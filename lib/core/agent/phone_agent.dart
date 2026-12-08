import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

import '../llm/chat_types.dart';
import '../platform/automation.dart';
import '../storage/database.dart' show AgentOutcome;
import 'phone_tools.dart';
import 'risk.dart';
import 'run_recorder.dart';
import 'screen_formatter.dart';

export '../storage/database.dart' show AgentOutcome;

typedef AgentLog = void Function(String message);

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
/// 等界面稳定，直到模型调用 finish 或触发停止条件。发送、删除这类操作先让用户确认。
///
/// 无障碍服务是否连着、前台服务、收起悬浮条、停止请求都由调用方负责。
class PhoneAgent {
  PhoneAgent({
    required this._automation,
    required this._model,
    this._log = _noLog,
    this._recorder,
    this.maxSteps = 30,
    this.maxDuration = const Duration(minutes: 10),
    this.maxModelErrors = 3,
    this.replyTimeout = const Duration(minutes: 5),
    this.screenshots = ScreenshotMode.auto,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final Automation _automation;
  final ChatModel _model;
  final AgentLog _log;

  /// 把每一步存进数据库；调试脚本只看日志，不存。
  final RunRecorder? _recorder;
  final DateTime Function() _clock;
  final int maxSteps;
  final Duration maxDuration;

  /// 模型连续这么多次请求失败或没给出可用的工具调用，就放弃。
  final int maxModelErrors;

  /// 等用户确认或回答，超过这么久就结束任务。
  final Duration replyTimeout;

  final ScreenshotMode screenshots;

  /// 实际的附图方式：模型不能看图时一律不附图（设计文档 8.2）。
  ScreenshotMode get _screenshotMode =>
      _model.vision ? screenshots : ScreenshotMode.never;

  final _stop = Completer<void>();

  /// 整个操作过程：每一屏、模型的思考和动作、执行结果，每一步都全部发给模型。
  /// 只追加，前面的内容能命中服务商的上下文缓存（设计文档 6.2）。
  final _messages = <ChatMessage>[const SystemMessage(phoneAgentSystemPrompt)];
  Observation? _observation;
  String _screen = '';
  String? _feedback;
  List<AppInfo>? _apps;
  ChatUsage _usage = const ChatUsage();
  String? _lastAction;
  int _repeats = 0;

  /// 在哪些界面上做过什么，用来发现兜圈子。连续做同一个动作只记一次：连点几下加号不算兜圈子。
  final _visits = <(String, Set<String>)>[];

  /// 任务用时，不算等用户的时间。
  final _watch = Stopwatch();
  bool _overlayFailed = false;

  /// 下一步要附截图：模型调用了 look_at_screen，或者上一步之后界面没变化。
  bool _wantScreenshot = false;

  /// 这一步发给模型的截图，没附图时为空。
  Uint8List? _attached;

  AutomationHostApi get _host => _automation.host;

  bool get _cancelled => _stop.isCompleted;

  void cancel() {
    if (!_cancelled) _stop.complete();
  }

  /// 执行任务 [goal]。不会抛出异常：出错也作为 [AgentResult] 返回。
  Future<AgentResult> run(String goal) async {
    _watch.start();
    var steps = 0;
    var modelErrors = 0;

    AgentResult end(AgentOutcome outcome, String summary) {
      final seconds = (_watch.elapsedMilliseconds / 1000).toStringAsFixed(1);
      _log(
        '◆ 任务结束：${outcome.label} · $steps 步 · $seconds s'
        ' · 输入 ${_usage.promptTokens} tokens（缓存命中 ${_usage.cachedPromptTokens}）'
        ' · 输出 ${_usage.completionTokens} · $summary',
      );
      return AgentResult(
        outcome: outcome,
        summary: summary,
        steps: steps,
        elapsed: _watch.elapsed,
        usage: _usage,
      );
    }

    _log('◆ 任务：$goal');
    if (_screenshotMode != screenshots) {
      _log('  模型没有标记"能看图"，这次只用 UI 树');
    }
    try {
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
        if (_watch.elapsed > maxDuration) {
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
        final attach = switch (_screenshotMode) {
          ScreenshotMode.never => false,
          ScreenshotMode.auto => _wantScreenshot,
          ScreenshotMode.always => true,
        };
        final image = attach ? await _screenshot(marks: true) : null;
        // 截图期间可能按了停止，这时不能再去请求模型。
        if (_cancelled) continue;
        _wantScreenshot = false;
        _attached = image;
        _dropOldScreenshots();
        final prompt = UserMessage(_buildPrompt(goal), images: [?image]);
        _feedback = null;

        final modelWatch = Stopwatch()..start();
        final ChatResponse? response;
        try {
          response = await _unlessCancelled(
            _model.chat(
              [..._messages, prompt],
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
        final AssistantMessage(:content, :reasoning) = response.message;
        // 每个工具调用都要有对应的结果，没执行的就不留在过程里。
        _messages
          ..add(prompt)
          ..add(
            AssistantMessage(
              content: content,
              reasoning: reasoning,
              toolCalls: [call!],
            ),
          );
        final stop = await _runTool(
          steps,
          call,
          args!,
          [?reasoning, ?content].join('\n\n'),
        );
        if (stop != null) return end(stop.$1, stop.$2);
      }
    } on TimeoutException {
      return end(
        AgentOutcome.needsUser,
        '等了 ${replyTimeout.inMinutes} 分钟，用户没有回应',
      );
    } catch (e) {
      return end(AgentOutcome.error, '出错：$e');
    }
  }

  /// 执行一个工具。返回非 null 表示任务到此结束。
  Future<(AgentOutcome, String)?> _runTool(
    int step,
    ToolCall call,
    Map<String, dynamic> args,
    String modelOutput,
  ) async {
    final name = call.name;
    final description = _describeCall(name, args);
    // finish 和 ask_user 没有 purpose，用它们给用户的话。
    final purpose = _string(
      args['purpose'] ?? args['summary'] ?? args['question'],
    );
    _log('▶ 步骤 $step：$description${purpose == null ? '' : '（$purpose）'}');
    await _showOverlay('步骤 $step：${purpose ?? description}');
    final recorder = _recorder;
    if (recorder != null) {
      // 任务结束时补一张截图，用户能看到最后停在哪；这一步发给模型的截图就是同一屏，有就不用补。
      final ending = name == 'finish';
      await recorder.start(
        step,
        action: description,
        purpose: purpose,
        screen: _screen,
        modelOutput: modelOutput,
        screenshot:
            _attached ?? (ending ? await _screenshot(marks: false) : null),
      );
    }
    // 更新悬浮条、存步骤期间用户可能按了停止。
    if (_cancelled) return null;

    final before = _screen;
    final refused = await _guard(name, args, purpose);
    if (_cancelled) return null;
    String result;
    switch (name) {
      case _ when refused != null:
        result = refused;
      case 'finish':
        return (
          args['success'] == true
              ? AgentOutcome.succeeded
              : AgentOutcome.failed,
          _string(args['summary']) ?? '',
        );
      case 'ask_user':
        final answer = await _prompt(purpose ?? '需要你处理一下', question: true);
        result = answer == '' ? '用户点了继续，可能已经在手机上处理好了，看看现在的屏幕' : '用户回答：$answer';
      case 'tap':
        result = await _elementAction(ActionType.tap, args);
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
      case 'list_apps':
        _apps ??= await _host.listLaunchableApps();
        result = _apps!.map((app) => app.label).join('、');
      case 'search_contacts':
        result = await _searchContacts(args);
      case 'compose_sms':
        result = await _composeSms(args);
      case 'wait':
        final seconds = (_int(args['seconds']) ?? 2).clamp(1, 10);
        await _pause(Duration(seconds: seconds));
        result = '等了 $seconds 秒';
      case 'look_at_screen':
        _wantScreenshot = true;
        result = _screenshotMode == ScreenshotMode.never
            ? '失败：这次任务不附截图，只能根据文字描述操作'
            : _attached != null
            ? '这一步已经附了截图，再看一张也差不多，按看到的判断'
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
    if (_confirmed) result = '用户点了执行，$result';

    await _settleAndObserve();
    // 页面打开要一会儿，这时读到的还是原来的界面、Andrent 自己，或者什么都没有。
    final opening =
        const {
          'open_settings',
          'set_alarm',
          'create_calendar_event',
          'compose_sms',
        }.contains(name) &&
        !result.startsWith('失败');
    for (
      var i = 0;
      i < 5 && opening && (_launching || _screen == before);
      i++
    ) {
      await _settleAndObserve();
    }
    final changed = _screen != before;
    // 文字描述看不出为什么没变化，下一步附上截图（设计文档 5.2）。提问和查询本来就不会改变界面。
    if (!changed &&
        !const {'ask_user', 'list_apps', 'search_contacts'}.contains(name)) {
      _wantScreenshot = true;
    }
    final outcome = '$result，${changed ? '界面已变化' : '文字描述没变化'}';
    _messages.add(ToolMessage(call.id, outcome));
    _log('  $outcome');
    await recorder?.finish(step, result: result, changed: changed);

    // 等待和提问本来就可能没变化，不算重复。
    if (name == 'wait' || name == 'ask_user') return null;
    await _checkLoop(_withoutNumbers(description), before, changed: changed);
    return null;
  }

  bool get _launching =>
      !_cancelled &&
      (_observation!.packageName == andrentPackage ||
          _observation!.packageName.isEmpty);

  /// 发现在原地打转就先提醒模型，还不改就问用户。
  Future<void> _checkLoop(
    String action,
    String screen, {
    required bool changed,
  }) async {
    final consecutive = action == _lastAction;
    _lastAction = action;
    _repeats = changed ? 0 : (consecutive ? _repeats + 1 : 1);

    final lines = {for (final l in screen.split('\n')) _withoutNumbers(l)};
    if (!consecutive) _visits.add((action, lines));
    // 界面每次都变，但过一会儿又回来做同一件事。时间、计数一直在变，八成以上相同就算同一个界面。
    final visits = _visits.where((visit) {
      final same = visit.$2.intersection(lines).length;
      return visit.$1 == action &&
          same >= 0.8 * (visit.$2.length + lines.length - same);
    }).length;

    if (_repeats >= 3 || visits >= 5) {
      final answer = await _prompt(
        'Andrent 好像在原地打转，一直在做：$action\n可以告诉它接下来怎么做，也可以停止任务。',
        question: true,
      );
      _feedback = '你一直在原地打转，用户${answer == '' ? '点了继续' : '说：$answer'}';
      _repeats = 0;
      _visits.clear();
    } else if (_repeats == 2 || visits >= 3) {
      _feedback =
          '你又回到差不多的界面，做同样的操作（$action）。先想想任务是不是已经做完了：'
          '做完了，或者剩下的要等别人、做不到，就直接 finish 说明。不要为了换做法去碰任务以外的东西。';
    }
  }

  /// 请用户确认，或者向用户提问，返回值见 [AutomationHostApi.prompt]。
  Future<String?> _prompt(String text, {required bool question}) async {
    _watch.stop();
    try {
      return await _unlessCancelled(_host.prompt(text, question))
          .timeout(replyTimeout);
    } finally {
      _watch.start();
    }
  }

  /// 这一步是用户在确认面板上点了执行的。
  var _confirmed = false;

  /// 执行前的风险判断（设计文档 9.2）：付款不做，发送、删除这类先让用户确认。
  /// 返回不执行的原因，可以执行时返回 null。
  Future<String?> _guard(
    String name,
    Map<String, dynamic> args,
    String? purpose,
  ) async {
    _confirmed = false;
    if (!const {'tap', 'long_press', 'type_text'}.contains(name)) return null;
    final elements = _observation!.elements;
    final target = elements.where((e) => e.id == _int(args['element']));
    final label = name == 'type_text'
        ? ''
        : target.map((e) => e.text ?? e.description).firstOrNull ?? '';
    final risk = riskOf(
      label: label,
      submit: args['submit'] == true,
      purpose: purpose,
    );
    if (risk == Risk.payment) {
      return '失败：「$label」涉及付款，Andrent 不点。需要的话用 ask_user 交给用户';
    }
    if (risk == Risk.none && args['needs_confirm'] != true) return null;

    // 只有 purpose 是模型说的，其余都是实际要做的动作和屏幕上的内容，用户拿来核对。
    final typed = elements
        .where((e) => e.editable && !e.password)
        .map((e) => e.text)
        .nonNulls;
    final allowed = await _prompt(
      [
        '要执行这一步吗？请核对屏幕上的对象和内容。',
        '目的：${purpose ?? '没有说明'}',
        if (name == 'type_text')
          '操作：输入「${args['text']}」${args['submit'] == true ? '并按回车' : ''}'
        else ...[
          '操作：${name == 'tap' ? '点击' : '长按'}${label.isEmpty ? '一个没有文字的按钮' : '「$label」'}',
          if (typed.isNotEmpty) '输入框里是：${typed.join('；')}',
        ],
      ].join('\n'),
      question: false,
    );
    if (allowed == null) {
      return '用户不同意，没有执行。不要换个方式做同样的事；没法继续就 finish 说明';
    }
    _confirmed = true;
    // 等确认时来了新消息、换了聊天对象，按钮可能还是那个"发送"，只有整屏对得上才执行。
    final shown = _screen;
    await _observe();
    return _screen == shown ? null : '失败：等用户确认时屏幕内容变了，没有执行。按现在的屏幕重新判断';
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
    if (!await _host.launchApp(app.packageName)) return '失败：无法启动 ${app.label}';
    // 启动要一会儿，也可能被系统拦下，或者弹出来的是别的应用，看到它在前台才算打开。
    for (var i = 0; i < 6 && !_cancelled; i++) {
      await _settleAndObserve();
      if (_observation!.packageName == app.packageName) {
        return '已打开 ${app.label}（${app.packageName}）';
      }
    }
    return '失败：${app.label} 没有到前台，现在前台是 ${_observation!.packageName}。再试一次还不行就告诉用户';
  }

  Future<String> _searchContacts(Map<String, dynamic> args) async {
    final name = _string(args['name']);
    if (name == null) return '失败：缺少 name';
    final found = await _host.searchContacts(name);
    if (found == null) {
      return '失败：没有通讯录权限。打开联系人应用去查';
    }
    return found.isEmpty ? '没有找到名字里有"$name"的联系人' : found.join('；');
  }

  Future<String> _composeSms(Map<String, dynamic> args) async {
    final number = _string(args['number']);
    final text = _string(args['text']);
    if (number == null || text == null) return '失败：需要 number 和 text';
    return await _host.composeSms(number, text)
        ? '已打开短信编辑页面并填好内容，还需要点发送'
        : '失败：没有短信应用';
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

  /// 请求体有大小上限（DeepSeek 是 48 MiB），旧截图也要每步重传。一张一般 0.5 MB，
  /// 照片、视频画面实测有 5 MB。总共超过 10 MB 时，从最早的开始去掉。
  void _dropOldScreenshots() {
    var bytes = 0;
    for (var i = _messages.length - 1; i >= 0; i--) {
      final message = _messages[i];
      if (message is! UserMessage || message.images.isEmpty) continue;
      bytes += message.images.single.length;
      if (bytes > 10 * 1024 * 1024) {
        _messages[i] = UserMessage('${message.content}\n（这张旧截图已经去掉）');
      }
    }
  }

  String _buildPrompt(String goal) {
    final prompt = StringBuffer();
    // 任务只在最前面写一次，后面每一步都能看到。
    if (_messages.length == 1) prompt.writeln('任务：$goal');
    prompt.writeln('当前时间：${formatAgentTime(_clock())}');
    final feedback = _feedback;
    if (feedback != null) prompt.writeln('注意：$feedback');
    prompt.writeln('当前屏幕（观察 #${_observation!.observationId}）：');
    if (_observation!.packageName == andrentPackage) {
      prompt.writeln('（这是 Andrent 自己的界面，不要在这里操作）');
    }
    if (_attached != null) {
      prompt.writeln('（附图是这一屏的截图，可交互元素画了框，框上的编号和下面一致）');
    }
    prompt.write(_screen);
    return prompt.toString();
  }

  /// 日志里的一行，例如 `tap [12]「显示和亮度」`。
  String _describeCall(String name, Map<String, dynamic> args) {
    final rest = _actionArgs(args);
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

  /// 截一张图，[marks] 为 true 时按当前这次观察标上编号；任务被停止或截图失败时返回 null。
  /// 截图只是补充信息：失败时这一步照常只用文字描述，不让本来能做的任务出错结束。
  Future<Uint8List?> _screenshot({required bool marks}) async {
    try {
      final shot = await _unlessCancelled(_host.screenshot(marks));
      if (shot != null) {
        _log(
          '  截图 ${shot.width}×${shot.height} · ${shot.png.length ~/ 1024} KB',
        );
      }
      return shot?.png;
    } on PlatformException catch (e) {
      _log('  ✖ ${e.message}，这一步没有截图');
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
}

void _noLog(String message) {}

/// Andrent 自己的包名：Agent 不应该操作它自己的界面。
const andrentPackage = 'io.github.qiuwenzheng.andrent';

const _methodLabels = {'node': '控件动作', 'gesture': '手势', 'global': '系统按键'};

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

/// 去掉只用于说明和确认的参数，剩下的才是真正决定动作的。
Map<String, dynamic> _actionArgs(Map<String, dynamic> args) => Map.of(args)
  ..remove('purpose')
  ..remove('needs_confirm');

/// 去掉元素编号和其他数字，比较两屏是不是同一个界面时用。
String _withoutNumbers(String text) =>
    text.replaceAll(RegExp(r'\[\d+\]|\d+'), '').trim();
