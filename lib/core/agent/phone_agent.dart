import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

import '../llm/chat_types.dart';
import '../platform/automation.dart';
import '../storage/database.dart' show AgentOutcome;
import 'phone_tools.dart';
import 'risk.dart';
import 'run_record.dart';
import 'run_recorder.dart';
import 'screen_formatter.dart';
import 'timing.dart';
import 'user_request.dart';

export '../storage/database.dart' show AgentOutcome;

/// 连续这么多步没有新进展就停。对一个新的对象按下发送、保存这类按钮算有进展（设计文档 6.3）。
const _maxIdleSteps = 30;

/// 有进展也不能超过的总量，免得一直花钱。
const _maxSteps = 300;
const _maxDuration = Duration(minutes: 30);

/// 模型连续这么多次请求失败或没给出可用的工具调用，就放弃。
const _maxModelErrors = 3;

/// 会按下元素的工具。
const _taps = {'tap', 'long_press'};

/// 按输入法回车发出去时，记录里写的按钮名。
const _enter = '回车';

/// 写的是对谁、对哪一个做的输入框。
final _nameField = RegExp(
  r'收件人|收信人|联系人|标题|主题|标签|名|recipient|title|subject|label|name|\bto\b',
  caseSensitive: false,
);

final _save = RegExp(r'^((确认|确定)?保存|save)$', caseSensitive: false);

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
/// 等界面稳定，直到模型调用 finish 或触发停止条件。
///
/// 无障碍服务是否连着、前台服务、收起悬浮条、停止请求都由调用方负责。
class PhoneAgent {
  PhoneAgent({
    required this._automation,
    required this._model,
    this._log = _noLog,
    this._recorder,
    this.screenshots = ScreenshotMode.auto,
    this.replyTimeout = const Duration(minutes: 5),
    DateTime Function()? clock,
    Timing? timing,
  }) : _clock = clock ?? DateTime.now,
       _timing = timing ?? Timing();

  final Automation _automation;
  final ChatModel _model;
  final void Function(String message) _log;

  /// 把每一步存进数据库；调试脚本只看日志，不存。
  final RunRecorder? _recorder;
  final DateTime Function() _clock;
  final Timing _timing;

  final ScreenshotMode screenshots;

  /// 等用户回答或操作，超过这么久就当他不在。
  final Duration replyTimeout;

  /// 实际的附图方式：模型不能看图时一律不附图（设计文档 8.2）。
  ScreenshotMode get _screenshotMode =>
      _model.vision ? screenshots : ScreenshotMode.never;

  /// 停止任务时完成。每一步换一个新的：每次等待都会在它上面留下监听，监听又引用着请求和截图，
  /// 整个任务共用一个的话，每一步的请求都要等任务结束才释放。
  var _stop = Completer<void>();

  /// 整个操作过程：每一屏、模型的思考和动作、执行结果，每一步都全部发给模型。
  /// 只追加，前面的内容能命中服务商的上下文缓存（设计文档 6.2）。
  final _messages = <ChatMessage>[const SystemMessage(phoneAgentSystemPrompt)];
  late Observation _observation;

  /// 当前这一屏，用原生层的编号，比较界面有没有变化时用。
  String _screen = '';

  /// 给模型看的这一屏。编号在整个任务里不重复（设计文档 5.2）：界面变了就接着往下数，
  /// 模型误用之前的编号时什么都对不上，不会点到新页面上同号的东西。
  String _shown = '';

  /// 模型看到的编号减去它，就是原生层的编号。
  int _offset = 0;

  /// 已经给模型用掉了多少个编号。
  int _numbered = 0;

  /// 上次编号之后动过手机。
  bool _acted = false;
  String? _feedback;

  /// 用户的要求，和已经按下去的操作。
  late RunRecord _record;

  /// 点过的、同一屏上还有同名的行。
  final _opened = <Opened>[];

  /// 问过一次没人回应，之后不再等。
  bool _absent = false;

  /// 有一步要用户亲自做，但没人回应。这时模型说成功也不算。
  bool _undone = false;

  /// 在哪个应用里输入过文字，还没有保存。没输入过时，编辑页上没保存的内容是用户的（设计文档 16.22）。
  String? _typedIn;

  /// 写了对象、但这一屏上没有的保存按钮（应用和按钮名），之后不能去掉 final_for 再点。
  final _unproved = <(String, String)>{};

  /// 连续多少步没有新进展。
  int _idle = 0;
  List<AppInfo>? _apps;
  ChatUsage _usage = const ChatUsage();
  String? _lastAction;
  int _repeats = 0;

  /// 在哪些界面上做过什么，用来发现兜圈子。连续做同一个动作只记一次：连点几下加号不算兜圈子。
  final _visits = <(String, Set<String>)>[];

  /// 任务用时，不算等用户的时间。
  final _watch = Stopwatch();

  /// 下一步要附截图：模型调用了 look_at_screen，或者上一步之后界面没变化。
  bool _wantScreenshot = false;

  /// 这一步发给模型的截图，没附图时为空。
  Uint8List? _attached;

  AutomationHostApi get _host => _automation.host;

  bool get _cancelled => _stop.isCompleted;

  void cancel() {
    if (!_cancelled) _stop.complete();
  }

  /// 执行任务 [goal]。[record] 里是用户的原话，接着做时还有上次按过的操作；不给就把 [goal] 当成原话。
  /// 不会抛出异常：出错也作为 [AgentResult] 返回。
  Future<AgentResult> run(String goal, {RunRecord? record}) async {
    _record = record ?? (RunRecord()..ask(goal));
    _watch.start();
    var steps = 0;
    var modelErrors = 0;

    AgentResult end(AgentOutcome outcome, String text) {
      // 不止按了一下，或者没做完时，附上程序记的，不能只听模型说。
      final pressed = _record.describe();
      final summary =
          pressed.isEmpty ||
              outcome == AgentOutcome.succeeded &&
                  _record.presses.length == 1 &&
                  _record.presses.single.times == 1 &&
                  !_record.presses.single.failed
          ? text
          : '$text（程序记录：$pressed）';
      final seconds = (_watch.elapsedMilliseconds / 1000).toStringAsFixed(1);
      _log(
        '◆ 任务结束：${outcome.label} · $steps 步 · $seconds s'
        ' · 输入 ${_usage.promptTokens} tokens（缓存命中 ${_usage.cachedPromptTokens}）'
        ' · 输出 ${_usage.completionTokens} · $summary',
      );
      _log('用时：$_timing');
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
        _stop = Completer<void>();
        // 由代码强制停下，不交给模型判断：M1 实测模型会把锁屏当成"系统遮罩"，还会尝试上滑解锁。
        if (_observation.locked) {
          return end(AgentOutcome.needsUser, '手机锁屏了。请先解锁再重新运行任务，机手包豆不会替你解锁。');
        }
        // 到了上限再问模型一次，只能总结：最后一步刚好做完时，也得有机会说。
        final (AgentOutcome, String)? limit = switch (steps) {
          _ when _watch.elapsed > _maxDuration => (
            AgentOutcome.timeLimit,
            '超过 ${_maxDuration.inMinutes} 分钟上限',
          ),
          >= _maxSteps => (AgentOutcome.stepLimit, '达到 $_maxSteps 步上限'),
          _ when _idle >= _maxIdleSteps => (
            AgentOutcome.stepLimit,
            '连续 $_maxIdleSteps 步没有新进展',
          ),
          _ => null,
        };
        if (limit != null) {
          _feedback = '${limit.$2}，不能再操作了。现在就调用 finish，说清楚哪些做完了、哪些没做、哪些不确定';
        }

        final observation = _observation;
        _number();
        _log(
          '── 观察 #${observation.observationId} · ${observation.packageName}'
          ' · ${observation.elements.length} 个元素',
        );
        _log(_shown);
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
          response = await _timing.measure(
            '子 Agent 模型',
            () => _unlessCancelled(
              _model.chat(
                [..._messages, prompt],
                tools: phoneTools,
                cancel: _stop.future,
              ),
            ),
          );
        } on LlmException catch (e) {
          modelErrors++;
          _log('  ✖ 模型请求失败（$modelErrors/$_maxModelErrors）：$e');
          if (modelErrors >= _maxModelErrors) {
            return end(AgentOutcome.error, '模型连续 $_maxModelErrors 次请求失败：$e');
          }
          await _pause(Duration(seconds: 2 * modelErrors));
          continue;
        }
        if (response == null) continue;

        _usage += response.usage;
        _timing.usage += response.usage;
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
          if (modelErrors >= _maxModelErrors) {
            return end(
              AgentOutcome.error,
              '模型连续 $_maxModelErrors 次没有给出可用的工具调用',
            );
          }
          continue;
        }
        modelErrors = 0;
        if (response.message.toolCalls.length > 1) {
          _timing.mark(
            '没执行 ${response.message.toolCalls.skip(1).map((c) => c.name).join('、')}',
          );
          _feedback =
              '你一次调用了 ${response.message.toolCalls.length} 个工具，只执行了第一个（${call!.name}）。每次只调用一个。';
        }

        if (limit != null &&
            (call!.name != 'finish' || args!['success'] != true)) {
          final summary = _string(args!['summary']);
          return end(limit.$1, [limit.$2, ?summary].join('。'));
        }

        steps++;
        _idle++;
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
    _timing.mark('▶ $name');
    final description = _describeCall(name, args);
    // finish 和 ask_user 没有 purpose，用它们给用户的话。
    final purpose = _string(
      args['purpose'] ?? args['summary'] ?? args['question'],
    );
    _log('▶ 步骤 $step：$description${purpose == null ? '' : '（$purpose）'}');
    await _host.showOverlay('步骤 $step：${purpose ?? description}');
    final recorder = _recorder;
    if (recorder != null) {
      // 任务结束时补一张截图，用户能看到最后停在哪；这一步发给模型的截图就是同一屏，有就不用补。
      final ending = name == 'finish';
      await recorder.start(
        step,
        action: description,
        purpose: purpose,
        screen: _shown,
        modelOutput: modelOutput,
        screenshot:
            _attached ?? (ending ? await _screenshot(marks: false) : null),
      );
    }
    // 更新悬浮条、存步骤期间用户可能按了停止。
    if (_cancelled) return null;

    final before = _screen;
    final refused = _refusal(name, args);
    final owner = _ownerReason(name, args);
    // 按之前就记下来存好：按下之后进程被杀，也知道按过。
    final planned = refused == null && owner == null
        ? _pressOf(name, args)
        : null;
    // 对这个对象还没按过，或者还没到用户说的次数，才算新进展。重试、模型自己要再来一次的都不算。
    final known = planned == null
        ? null
        : _record.find(planned.app, planned.name, planned.from);
    final progress = known == null || known.expected;
    final press = planned == null
        ? null
        : _record.add(planned.app, planned.name, planned.label, planned.from);
    if (press != null) await recorder?.save(_record);
    String result;
    switch (name) {
      case _ when refused != null:
        result = refused;
      case _ when owner != null:
        result = await _handOver(owner);
      case 'finish':
        return (
          args['success'] == true && !_undone
              ? AgentOutcome.succeeded
              : _absent
              ? AgentOutcome.needsUser
              : AgentOutcome.failed,
          _string(args['summary']) ?? '',
        );
      case 'ask_user':
        final answer = await _prompt(purpose ?? '需要你处理一下');
        result = switch (answer) {
          null => '用户没有回应，之后也不用再问。跳过这一项，先把别的做完，最后在 finish 里说明还要用户决定什么',
          '' => '用户点了继续，可能已经在手机上处理好了，看看现在的屏幕',
          _ => '用户回答：$answer',
        };
      case 'hand_over':
        result = await _handOver(args['reason']);
      case 'tap':
        _noteRow(_target(args)!);
        result = await _perform(ActionType.tap, args);
      case 'long_press':
        result = await _perform(ActionType.longPress, args);
      case 'type_text':
        result = await _typeText(args);
      case 'scroll':
        result = await _perform(ActionType.scroll, args);
      case 'back':
        result = await _perform(ActionType.back, args);
      case 'home':
        result = await _perform(ActionType.home, args);
      case 'open_app':
        result = await _openApp(args);
      case 'list_apps':
        await _listApps();
        result = _apps!.map((app) => app.label).join('、');
      case 'search_contacts':
        result = await _searchContacts(args);
      case 'compose_sms':
        result = await _composeSms(args);
      case 'wait':
        final seconds = (_int(args['seconds']) ?? 2).clamp(1, 10);
        await _timing.measure(
          '模型要求的等待',
          () => _pause(Duration(seconds: seconds)),
        );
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

    await _settleAndObserve();
    // 页面打开要一会儿，这时读到的还是原来的界面、机手包豆自己，或者什么都没有。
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
    if (press != null) {
      if (result.contains('失败')) {
        _record.undo(press);
      } else {
        // 失败提示要是新出现的。发的内容就是"发送失败"这种时分不清，不算，免得又发一遍。
        if (!failureHint.hasMatch('"${planned!.content}"') &&
            _newLines(before).any(failureHint.hasMatch)) {
          press.fail();
          result = '$result，屏幕上出现了失败提示';
        } else {
          _typedIn = null;
        }
        if (progress && changed) {
          _idle = 0;
          _repeats = 0;
          _visits.clear();
        }
      }
      await recorder?.save(_record);
    }
    // 文字描述看不出为什么没变化，下一步附上截图（设计文档 5.2）。提问和查询本来就不会改变界面。
    if (!changed &&
        !const {
          'ask_user',
          'hand_over',
          'list_apps',
          'search_contacts',
        }.contains(name)) {
      _wantScreenshot = true;
    }
    final outcome = '$result，${changed ? '界面已变化' : '文字描述没变化'}';
    _messages.add(ToolMessage(call.id, outcome));
    _log('  $outcome');
    await recorder?.finish(step, result: result, changed: changed);

    // 等待和提问本来就可能没变化，不算重复。
    if (const {'wait', 'ask_user', 'hand_over'}.contains(name)) return null;
    await _checkLoop(_withoutNumbers(description), before, changed: changed);
    return null;
  }

  bool get _launching =>
      !_cancelled &&
      (_observation.packageName == robobeanPackage ||
          _observation.packageName.isEmpty);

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
        '机手包豆好像在原地打转，一直在做：$action\n可以告诉它接下来怎么做，也可以停止任务。',
      );
      _feedback = switch (answer) {
        null => '你一直在原地打转，用户没有回应。跳过这一项做别的，没有别的就 finish 说明',
        '' => '你一直在原地打转，用户点了继续',
        _ => '你一直在原地打转，用户说：$answer',
      };
      _repeats = 0;
      _visits.clear();
    } else if (_repeats == 2 || visits >= 3) {
      _feedback =
          '你又回到差不多的界面，做同样的操作（$action）。先想想任务是不是已经做完了：'
          '做完了，或者剩下的要等别人、做不到，就直接 finish 说明。不要为了换做法去碰任务以外的东西。';
    }
  }

  /// 弹出面板等用户，返回他的回答。任务被停止，或者用户一直没回应时为 null。
  Future<String?> _prompt(String text, {bool takeOver = false}) async {
    if (_absent) return null;
    _log('  ⏸ 等用户：$text');
    _watch.stop();
    // 用户可能动过手机，之前的编号不能再用。
    _acted = true;
    try {
      final answer = await _timing.measure(
        '等用户',
        () => _unlessCancelled(
          _host.prompt(text, takeOver, replyTimeout.inMilliseconds),
        ),
      );
      if (answer == null && !_cancelled) {
        _absent = true;
        _log('  用户没有回应');
      }
      // 回答也是用户的要求："发吧""再发一次"，接着做时也要知道。
      if (answer != null && answer.isNotEmpty) {
        _record.ask(answer);
        await _recorder?.save(_record);
      }
      return answer;
    } finally {
      _watch.start();
    }
  }

  /// 请用户亲自做一步。文字是固定的：模型自己写时，会问用户要不要它代点（设计文档 16.14）。
  Future<String> _handOver(Object? reason) async {
    final what = ownerReasons[reason];
    if (what == null) return '失败：reason 只能是 ${ownerReasons.keys.join('、')}';
    final answer = await _prompt(
      '这一步要你亲自来：$what。\n机手包豆不会替你做。请核对后直接在手机上操作，'
      '完成了再点"我处理好了"，它会看屏幕核对，然后接着做；不想做就点"停止"。',
      takeOver: true,
    );
    if (answer == null) {
      _undone = true;
      return '这一步（$what）要用户亲自做，用户没有回应，所以没有做。不要自己点，先把别的做完，最后在 finish 里说明';
    }
    return '这一步（$what）交给了用户，用户说处理好了。看现在的屏幕核对：成功了就接着做；'
        '没看到成功，就 finish 如实说明，不要自己点';
  }

  /// 这一步要用户亲自做时，返回 [ownerReasons] 里的键（设计文档 9.1）。
  String? _ownerReason(String name, Map<String, dynamic> args) {
    final target = _target(args);
    if (target == null || !_taps.contains(name)) return null;
    final page = [
      for (final e in _observation.elements) ?e.text ?? e.description,
    ].join('\n');
    return ownerReason(
      _labelOf(target),
      page: page,
      package: _observation.windows[target.windowIndex].packageName,
    );
  }

  /// 执行前的检查：编号、方向写得不对的，还有用户明说不要做的，都不做。
  /// 返回不执行的原因，可以执行时为 null。
  String? _refusal(String name, Map<String, dynamic> args) {
    final target = _target(args);
    if (args['element'] != null && target == null) {
      return '失败：当前屏幕没有编号 ${args['element']}，界面变了编号就会换，用最新一屏的';
    }
    if (name == 'scroll' && !_directions.containsKey(args['direction'])) {
      return '失败：没有 ${args['direction']} 这个方向，只能是 ${_directions.keys.join('、')}';
    }
    final tapping = _taps.contains(name);
    if (tapping && target == null) return '失败：没有写要点的编号 element';
    if (tapping && !tapMethods.contains(args['method'] ?? 'auto')) {
      return '失败：没有 ${args['method']} 这种点法，method 只能是 ${tapMethods.join('、')}';
    }
    final label = tapping ? _labelOf(target!) : '';
    final meant = _string(args['label']);
    if (tapping &&
        meant != label &&
        _observation.elements.any((e) => _labelOf(e) == meant)) {
      return '失败：没有点。编号 ${args['element']} 是「$label」，不是「$meant」，看清楚编号再点';
    }
    // 聊天软件里回车就是发送，搜索框、网址栏里的不算。
    final entering = args['submit'] == true && !_isSearch(target);
    final banned = bannedButtons(_record.requests);
    if (banned != null && tapping && banned.hasMatch(label)) {
      return '失败：用户说了不要这样做，不能点「$label」。别的都做完了就 finish，告诉用户停在了哪里';
    }
    if (banned != null && entering && banned.hasMatch('发送')) {
      return '失败：用户说了不要发送，回车可能会发出去，去掉 submit 再输入';
    }

    if (tapping && discardButton.hasMatch(label.trim())) {
      const instead = '正好是任务要的就回去保存，不是就用 ask_user 问';
      final may = mayDiscard(_record.requests);
      if (may == false) return '失败：没有点。用户说了不要丢掉没保存的内容。$instead';
      if (may == null && _typedIn != _observation.packageName) {
        return '失败：没有点。你没有在这里输入过内容，「$label」丢掉的是用户没保存的。$instead';
      }
    }

    final press = _pressOf(name, args);
    if (press == null) {
      if (entering) {
        return '失败：回车可能会发出去，要在 final_for 里写明是发给谁的，照抄这一屏上的名字。'
            '不是要发送的，去掉 submit，改点界面上的按钮';
      }
      return tapping &&
              (sendButton.hasMatch(label) ||
                  _record.isFinal(
                    _observation.packageName,
                    _buttonOf(target!),
                  ) ||
                  _unproved.contains((
                    _observation.packageName,
                    _buttonOf(target),
                  )))
          ? '失败：这一下会真正发出去或者保存，要在 final_for 里写明是对谁、对哪一个做的，照抄这一屏上的名字'
          : null;
    }
    if (!_isShown(press.name)) {
      if (_save.hasMatch(press.label)) {
        _unproved.add((press.app, press.label));
      }
      return '失败：这一屏上没有「${press.name}」。先确认没有进错页面，final_for 要照抄这一屏上的名字；'
          '名字滚出去了，就滚回能看见它的地方再点。备注、正文里写的不算名字';
    }
    return _record.refusal(
      press.app,
      press.name,
      press.label,
      repeat: args['repeat'] == true,
      from: press.from,
    );
  }

  /// 要输入的框是不是搜索框、网址栏，没写编号就是有焦点的那个。看控件自己的说明，
  /// 不看里面写了什么：写着"我帮你搜一下"的还是聊天框。
  bool _isSearch(UiElement? target) {
    final field =
        target ??
        _observation.elements.where((e) => e.editable && e.focused).firstOrNull;
    return RegExp(
      '搜|网址|search|url',
      caseSensitive: false,
    ).hasMatch('${field?.hint} ${field?.description} ${field?.viewId}');
  }

  /// 这一屏上有没有 [name]，不看空格和换行。输入框里的字不算：在小李的聊天里写着"小王"，
  /// 备注里写着"已核对"，都不说明这是谁、是哪一条。写明是收件人、标题的框里整个就是它才算，
  /// 后面可以带分隔符。名字后面紧跟着别的字的也不算："小王子"不是小王。
  bool _isShown(String name) {
    String bare(String? s) => (s ?? '').replaceAll(RegExp(r'[\s,，;；、<>]'), '');
    final page = [for (final window in _observation.windows) ?window.title];
    UiElement? before;
    for (final e in _observation.elements) {
      // 有的框自己没有说明，写在前面："收件人：""闹钟名"。
      final about = [
        e.hint,
        e.description,
        e.viewId,
        if (before?.editable == false) before!.text,
      ].join(' ');
      page.addAll([
        ?e.description,
        ?e.hint,
        if (!e.editable ||
            _nameField.hasMatch(about) && bare(e.text) == bare(name))
          ?e.text,
      ]);
      before = e;
    }
    final letters = plain(name).runes
        .map((r) => RegExp.escape(String.fromCharCode(r)))
        .join(r'\s*');
    return RegExp(
      '$letters(?![\\p{L}\\p{N}])',
      unicode: true,
    ).hasMatch(page.join('|'));
  }

  /// 要点的这一行，同一屏上还有同名的就记下来，之后靠它分清是哪一个（[RunRecord.find]）。
  /// 列表里的一行常常是合在一起的："王伟 我：谢谢 已回复"，QQ 是"王伟, ,谢谢,12/29"。
  void _noteRow(UiElement target) {
    String first(String row) => row.split(RegExp(r'[\s,，]')).first;
    final row = _labelOf(target);
    final others = [
      for (final e in _observation.elements)
        if (e.id != target.id && first(_labelOf(e)) == first(row)) _labelOf(e),
    ];
    if (others.isNotEmpty) _opened.add(Opened(row, others));
  }

  /// 这一下会真正发出、提交、保存或删除时，返回在哪个应用、对谁、从哪一行进来的、按哪个按钮，
  /// 和输入框里的内容。
  ({String app, String name, Opened? from, String label, String content})?
  _pressOf(String name, Map<String, dynamic> args) {
    // 只留名字。模型有时把消息也写上（"王伟：周末打球吗"），不去掉就成了另一个人，重复也认不出来。
    // 时间里的冒号不算。"张三（同事）"屏幕上有，括号就是名字的一部分；没有就是模型加的说明。
    var who = _string(args['final_for'])?.replaceFirst(
      RegExp(r'(?<=\S)\s*((?<!\d)[：:]|[：:](?!\d)).*', dotAll: true),
      '',
    );
    if (who != null && !_isShown(who)) {
      who = who.replaceFirst(RegExp(r'(?<=\S)\s*[（(].*', dotAll: true), '');
    }
    final target = _target(args);
    final tapping = _taps.contains(name) && target != null;
    if (who == null || !tapping && args['submit'] != true) return null;
    return (
      app: _observation.packageName,
      name: who,
      from: _opened
          .where((o) => plain(o.row).startsWith(plain(who!)))
          .lastOrNull,
      label: tapping ? _buttonOf(target) : _enter,
      content: tapping
          ? [
              for (final e in _observation.elements)
                if (e.editable) ?e.text,
            ].join('\n')
          : _string(args['text']) ?? '',
    );
  }

  /// 和 [before] 相比新出现的行，不看编号和数字。
  Iterable<String> _newLines(String before) {
    final old = before.split('\n').map(_withoutNumbers).toList();
    return _screen.split('\n').where((l) => !old.remove(_withoutNumbers(l)));
  }

  String _labelOf(UiElement element) =>
      element.text ?? element.description ?? '';

  /// 记录里写的按钮名。只有图标的按钮用控件 id 区分。
  String _buttonOf(UiElement element) => _withoutNumbers(
    element.text ?? element.description ?? element.viewId ?? '',
  );

  Future<String> _typeText(Map<String, dynamic> args) async {
    final text = _string(args['text']);
    if (text == null) return '失败：缺少要输入的 text';
    final result = await _perform(ActionType.setText, args, text: text);
    if (!result.startsWith('成功')) return result;
    if (!_isSearch(_target(args))) _typedIn = _observation.packageName;
    if (args['submit'] != true) return result;
    // 回车发给刚输入的那个输入框：SET_TEXT 不会移动焦点，不指定的话会落到当前有焦点的别的输入框上。
    return '$result；回车${await _perform(ActionType.imeEnter, args)}';
  }

  Future<String> _openApp(Map<String, dynamic> args) async {
    final query = _string(args['app']);
    if (query == null) return '失败：缺少 app';
    final apps = await _listApps();
    if (_cancelled) return '已停止，没有执行';
    final app = matchApp(apps, query);
    if (app == null) return '失败：已安装的应用里找不到"$query"';
    if (!await _act(() => _host.launchApp(app.packageName))) {
      return '失败：无法启动 ${app.label}';
    }
    // 启动要一会儿，也可能被系统拦下，或者弹出来的是别的应用，看到它在前台才算打开。
    for (var i = 0; i < 6 && !_cancelled; i++) {
      await _settleAndObserve();
      if (_observation.packageName == app.packageName) {
        return '已打开 ${app.label}（${app.packageName}）';
      }
    }
    return '失败：${app.label} 没有到前台，现在前台是 ${_observation.packageName}。再试一次还不行就告诉用户';
  }

  Future<String> _searchContacts(Map<String, dynamic> args) async {
    final name = _string(args['name']);
    if (name == null) return '失败：缺少 name';
    final found = await _act(() => _host.searchContacts(name));
    if (found == null) {
      return '失败：没有通讯录权限。打开联系人应用去查';
    }
    return found.isEmpty ? '没有找到名字里有"$name"的联系人' : found.join('；');
  }

  Future<String> _composeSms(Map<String, dynamic> args) async {
    final number = _string(args['number']);
    final text = _string(args['text']);
    if (number == null || text == null) return '失败：需要 number 和 text';
    return await _act(() => _host.composeSms(number, text))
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
    return await _act(
          () => _host.setAlarm(hour, minute, _string(args['label'])),
        )
        ? '已请求设置 $time 的闹钟'
        : '失败：没有应用能处理设闹钟';
  }

  Future<String> _openSettings(Map<String, dynamic> args) async {
    final page = args['page'];
    final (description, action) = settingsPages[page] ?? (null, null);
    if (action == null) return '失败：不认识的设置页 $page';
    return await _act(() => _host.openSettings(action))
        ? '已打开设置页：$description'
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
    final opened = await _act(
      () => _host.insertCalendarEvent(
        title,
        start.millisecondsSinceEpoch,
        end.millisecondsSinceEpoch,
        _string(args['location']),
        _string(args['notes']),
      ),
    );
    return opened ? '已打开新建日程页面并填好内容，还需要点保存' : '失败：没有日历应用能新建日程';
  }

  Future<List<AppInfo>> _listApps() async =>
      _apps ??= await _act<List<AppInfo>>(_host.listLaunchableApps);

  /// 让手机做一件事，记下用时。
  Future<T> _act<T>(Future<T> Function() run) {
    _acted = true;
    return _timing.measure('动作', run);
  }

  /// 执行一个动作，[args] 里有元素编号就作用在那个元素上。
  Future<String> _perform(
    ActionType type,
    Map<String, dynamic> args, {
    String? text,
  }) async {
    // 一个工具可能连发两个动作（输入后回车），停止后后面那个不能再发。
    if (_cancelled) return '已停止，没有执行';
    final request = ActionRequest(
      type: type,
      observationId: _observation.observationId,
      elementId: _target(args)?.id,
      text: text,
      direction: _directions[args['direction']],
      gesture: args['method'] == 'gesture',
    );
    final result = await _act(() => _host.perform(request));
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
    prompt.writeln('当前屏幕（观察 #${_observation.observationId}）：');
    if (_observation.packageName == robobeanPackage) {
      prompt.writeln('（这是机手包豆自己的界面，不要在这里操作）');
    }
    if (_attached != null) {
      prompt.writeln('（附图是这一屏的截图，可交互元素和图片画了框，框上的编号和下面一致）');
    }
    prompt.write(_shown);
    return prompt.toString();
  }

  /// 给这一屏的元素编号。只是看了看、界面也没变时编号不变：模型看完截图，还能用看之前就想好的编号。
  /// 动过手机就一定换一批：照片翻到下一页，文字描述可能和上一页一模一样。
  void _number() {
    if (!_acted && formatObservation(_observation, offset: _offset) == _shown) {
      return;
    }
    _acted = false;
    _offset = _numbered;
    _numbered += _observation.elements.length;
    _shown = formatObservation(_observation, offset: _offset);
  }

  /// 模型指定的元素。没有指定、写得不对，或者是之前屏幕上的编号，就是 null。
  UiElement? _target(Map<String, dynamic> args) {
    final id = '${args['element']}';
    return _observation.elements
        .where((e) => '${e.id + _offset}' == id)
        .firstOrNull;
  }

  /// 日志里的一行，例如 `tap [12]「显示和亮度」`。
  String _describeCall(String name, Map<String, dynamic> args) {
    // purpose 只用于说明，label 只用来核对编号，剩下的才决定动作。
    final rest = Map.of(args)
      ..remove('purpose')
      ..remove('label');
    final id = rest.remove('element');
    final element = _target(args);
    final label = element?.text ?? element?.description ?? element?.viewId;
    final target = id == null ? '' : ' [$id]${label == null ? '' : '「$label」'}';
    return '$name$target${rest.isEmpty ? '' : ' ${jsonEncode(rest)}'}';
  }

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

  /// 读一次屏幕；停止之后不再读。
  Future<void> _observe() async {
    if (_cancelled) return;
    final observation = await _timing.measure('读屏', _host.observe);
    _observation = observation;
    _screen = formatObservation(observation);
  }

  /// 截一张图，[marks] 为 true 时按当前这次观察标上编号；任务被停止或截图失败时返回 null。
  /// 截图只是补充信息：失败时这一步照常只用文字描述，不让本来能做的任务出错结束。
  Future<Uint8List?> _screenshot({required bool marks}) async {
    if (_cancelled) return null;
    try {
      final shot = await _timing.measure(
        '截图',
        () => _unlessCancelled(_host.screenshot(marks ? _offset : null)),
      );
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
    final settled = await _timing.measure(
      '等界面稳定',
      () => _unlessCancelled(_host.waitForIdle(400, 5000)),
    );
    if (settled == null) return;
    if (!settled) _timing.mark('超时，界面还在变');
    await _observe();
  }

  /// 等 [future] 完成；任务被取消时立即返回 null，不再等它。
  Future<T?> _unlessCancelled<T>(Future<T> future) =>
      Future.any<T?>([future, _stop.future.then((_) => null)]);

  Future<void> _pause(Duration duration) async {
    await _unlessCancelled(Future<void>.delayed(duration));
  }
}

void _noLog(String message) {}

/// 机手包豆自己的包名：Agent 不应该操作它自己的界面。
const robobeanPackage = 'io.github.qiuwenzheng.robobean';

const _methodLabels = {'node': '控件动作', 'gesture': '手势', 'global': '系统按键'};

/// 横着翻不让模型说左右：它容易当成手指划的方向，翻反（设计文档 16.13）。
const _directions = {
  'up': ScrollDirection.up,
  'down': ScrollDirection.down,
  'next': ScrollDirection.right,
  'previous': ScrollDirection.left,
};

/// 同一种系统应用在不同手机上的叫法，例如荣耀的相册叫"图库"。
const _appAliases = [
  {'相册', '图库'},
  {'短信', '信息'},
  {'通讯录', '联系人'},
  {'应用商店', '应用市场'},
];

/// 按包名、名称完全一致、别名、名称开头、名称包含的顺序找应用。别名排在后两种前面：
/// 说"相册"多半是指系统相册，不是名字里带"相册"的其他应用。
AppInfo? matchApp(List<AppInfo> apps, String query) {
  final q = query.trim().toLowerCase();
  final aliases = _appAliases.where((names) => names.contains(q)).firstOrNull;
  bool label(AppInfo app, bool Function(String) test) =>
      test(app.label.toLowerCase());
  return apps.where((a) => a.packageName.toLowerCase() == q).firstOrNull ??
      apps.where((a) => label(a, (l) => l == q)).firstOrNull ??
      apps.where((a) => aliases?.contains(a.label) ?? false).firstOrNull ??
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

/// 去掉元素编号和其他数字，比较两屏是不是同一个界面时用。
String _withoutNumbers(String text) =>
    text.replaceAll(RegExp(r'\[\d+\]|\d+'), '').trim();
