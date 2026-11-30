import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import 'package:go_router/go_router.dart';

import '../../core/llm/model_catalog.dart';
import '../../core/platform/automation.dart';
import '../../core/storage/database.dart';
import 'pending_script.dart';
import 'running_script.dart';
import 'script.dart';
import 'script_runner.dart';

const _defaultScript = '''
# 打开设置，读屏，向下滚动，再读屏，回到桌面
open com.android.settings
observe
scroll down
observe
home''';

const _maxLogLines = 3000;

const _grantCommand =
    'adb shell pm grant io.github.qiuwenzheng.andrent android.permission.WRITE_SECURE_SETTINGS';

/// M1 开发者页面：服务状态、调试脚本及其日志。
class DebugPage extends ConsumerStatefulWidget {
  const DebugPage({super.key});

  @override
  ConsumerState<DebugPage> createState() => _DebugPageState();
}

class _DebugPageState extends ConsumerState<DebugPage> {
  final _script = TextEditingController(text: _defaultScript);
  final _task = TextEditingController();
  final _logs = <String>[];
  late final AppLifecycleListener _lifecycle;
  StreamSubscription<bool>? _serviceState;
  ServiceStatus? _status;
  String? _statusError;

  /// 日志的副本，供 adb 读取，因为有些 ROM（如 MagicOS）会丢弃 error 级别以下的 App 日志：
  /// `adb shell run-as io.github.qiuwenzheng.andrent cat app_flutter/debug.log`
  File? _logFile;
  late final Future<void> _logFileReady;

  /// 存在字段里：一次运行可能比这个页面活得久，而页面销毁后就不能再用 `ref` 了。
  late final Automation _automation;
  late final ModelCatalog _catalog;
  late final RunningScript _running;

  @override
  void initState() {
    super.initState();
    _automation = ref.read(automationProvider);
    _catalog = ref.read(modelCatalogProvider);
    _running = ref.read(runningScriptProvider.notifier);
    _logFileReady = _openLogFile();
    _lifecycle = AppLifecycleListener(onResume: _refreshStatus);
    _serviceState = _automation.serviceState.listen((_) => _refreshStatus());
    ref.listenManual<String?>(pendingScriptProvider, (_, script) {
      if (script == null) return;
      // 这个回调可能在 initState 里触发，而 Riverpod 不允许在那时修改 provider。
      Future.microtask(() {
        ref.read(pendingScriptProvider.notifier).set(null);
        _script.text = script;
        _run();
      });
    }, fireImmediately: true);
    _refreshStatus();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _serviceState?.cancel();
    _script.dispose();
    _task.dispose();
    super.dispose();
  }

  Future<void> _refreshStatus() async {
    try {
      final status = await _automation.host.getStatus();
      if (!mounted) return;
      setState(() {
        _status = status;
        _statusError = null;
      });
    } on PlatformException catch (e) {
      if (mounted) setState(() => _statusError = e.message ?? e.code);
    }
  }

  Future<void> _openLogFile() async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      _logFile = File('${directory.path}/debug.log');
    } on Exception {
      // 组件测试里没有 path_provider，屏幕上的日志照常可用。
    }
  }

  void _log(String message) {
    final lines = message.trimRight().split('\n');
    for (final line in lines) {
      debugPrint('[andrent] $line');
    }
    _logFile?.writeAsStringSync('${lines.join('\n')}\n', mode: FileMode.append);
    if (!mounted) return;
    setState(() {
      _logs.addAll(lines);
      if (_logs.length > _maxLogLines) {
        _logs.removeRange(0, _logs.length - _maxLogLines);
      }
    });
  }

  /// 运行 [commands]；不传时运行脚本框里的内容。
  Future<void> _run({List<ScriptCommand>? commands}) async {
    if (ref.read(runningScriptProvider) != null) {
      _log('已有任务在运行，先停止它再开始新的');
      return;
    }
    final runner = ScriptRunner(
      _automation,
      _log,
      createModel: _catalog.defaultChatModel,
    );
    _running.set(runner);
    try {
      await _logFileReady;
      _logFile?.writeAsStringSync('');
      await runner.run(commands ?? parseScript(_script.text));
    } on ScriptParseException catch (e) {
      _log('✖ 脚本有误: $e');
    } catch (e) {
      _log('✖ 运行出错: $e');
    } finally {
      // 不管怎么结束都要复位，否则"运行"按钮会一直是禁用状态。页面可能已经关了，所以用保存好的 notifier。
      _running.set(null);
    }
    if (mounted) await _refreshStatus();
  }

  void _runTask() {
    final goal = _task.text.trim();
    if (goal.isEmpty) return;
    // 直接构造命令，不经过脚本解析：任务里可能有分号或换行。
    _run(
      commands: [
        ScriptCommand(CommandKind.agent, 'agent $goal', argument: goal),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final runner = ref.watch(runningScriptProvider);
    final running = runner != null;
    return Scaffold(
      appBar: AppBar(title: const Text('调试')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _StatusCard(
            status: _status,
            error: _statusError,
            onRefresh: _refreshStatus,
            onAction: (action) async {
              await action(_automation.host);
            },
          ),
          const SizedBox(height: 16),
          _ModelTile(ref.watch(defaultModelProvider).value),
          const SizedBox(height: 16),
          Text('任务', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          TextField(
            controller: _task,
            enabled: !running,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              hintText: '例如：明天早上 7 点叫我起床',
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              FilledButton.icon(
                onPressed: running ? null : _runTask,
                icon: const Icon(Icons.smart_toy_outlined),
                label: const Text('运行任务'),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: runner?.cancel,
                icon: const Icon(Icons.stop),
                label: const Text('停止'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text('脚本', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          TextField(
            controller: _script,
            enabled: !running,
            minLines: 4,
            maxLines: 10,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
            decoration: const InputDecoration(border: OutlineInputBorder()),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              FilledButton.icon(
                onPressed: running ? null : _run,
                icon: const Icon(Icons.play_arrow),
                label: const Text('运行'),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: runner?.cancel,
                icon: const Icon(Icons.stop),
                label: const Text('停止'),
              ),
            ],
          ),
          const ExpansionTile(
            title: Text('命令说明'),
            tilePadding: EdgeInsets.zero,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  scriptHelp,
                  style: TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
              ),
            ],
          ),
          Row(
            children: [
              Text('日志', style: Theme.of(context).textTheme.titleMedium),
              const Spacer(),
              TextButton(
                onPressed: _logs.isEmpty
                    ? null
                    : () => Clipboard.setData(
                        ClipboardData(text: _logs.join('\n')),
                      ),
                child: const Text('复制'),
              ),
              TextButton(
                onPressed: _logs.isEmpty ? null : () => setState(_logs.clear),
                child: const Text('清空'),
              ),
            ],
          ),
          SelectableText(
            _logs.isEmpty ? '（暂无）' : _logs.join('\n'),
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.status,
    required this.error,
    required this.onRefresh,
    required this.onAction,
  });

  final ServiceStatus? status;
  final String? error;
  final VoidCallback onRefresh;
  final Future<void> Function(Future<void> Function(AutomationHostApi host))
  onAction;

  @override
  Widget build(BuildContext context) {
    final status = this.status;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('服务状态', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            if (status == null)
              Text(error == null ? '读取中…' : '无法读取：$error')
            else ...[
              _StatusRow('无障碍服务已开启', status.enabled),
              _StatusRow('无障碍服务已连接', status.connected),
              _StatusRow('已忽略电池优化', status.ignoringBatteryOptimizations),
              _StatusRow('允许通知', status.notificationsAllowed),
              _StatusRow('自动恢复已授权', status.autoRestoreGranted),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  onPressed: () =>
                      onAction((host) => host.openAccessibilitySettings()),
                  child: const Text('无障碍设置'),
                ),
                OutlinedButton(
                  onPressed: () =>
                      onAction((host) => host.openAppDetailsSettings()),
                  child: const Text('应用详情'),
                ),
                OutlinedButton(
                  onPressed: () => onAction(
                    (host) => host.requestIgnoreBatteryOptimizations(),
                  ),
                  child: const Text('忽略电池优化'),
                ),
                TextButton(onPressed: onRefresh, child: const Text('刷新')),
              ],
            ),
            if (kDebugMode && status != null && !status.enabled)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '在无障碍设置里找到"Andrent 手机操作"并开启。开关是灰色时，先到"应用详情"右上角菜单里允许受限设置。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            if (status != null && status.restoredThisLaunch)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '无障碍服务之前被系统关掉了，这次打开时已自动重新开启。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            if (status != null && !status.autoRestoreGranted) ...[
              const SizedBox(height: 8),
              Text(
                '可选：在电脑上运行下面这条命令授权一次。之后系统清理后台把无障碍关掉时，打开 App 就会自动重新开启。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              Row(
                children: [
                  const Expanded(
                    child: SelectableText(
                      _grantCommand,
                      style: TextStyle(fontFamily: 'monospace', fontSize: 12),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Clipboard.setData(
                      const ClipboardData(text: _grantCommand),
                    ),
                    child: const Text('复制'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// agent 和 ask 命令用的模型，就是设置里的默认模型。
class _ModelTile extends StatelessWidget {
  const _ModelTile(this.model);

  final ResolvedModel? model;

  @override
  Widget build(BuildContext context) {
    final model = this.model;
    return Card(
      child: ListTile(
        leading: const Icon(Icons.smart_toy_outlined),
        title: Text('模型：${model?.model.modelId ?? '未选择'}'),
        subtitle: Text(model?.provider.name ?? '到设置里添加服务商和模型'),
        trailing: TextButton(
          onPressed: () => context.push('/settings'),
          child: const Text('设置'),
        ),
      ),
    );
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow(this.label, this.ok);

  final String label;
  final bool ok;

  @override
  Widget build(BuildContext context) {
    final color = ok ? Colors.green : Theme.of(context).colorScheme.error;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Icon(ok ? Icons.check_circle : Icons.cancel, size: 18, color: color),
          const SizedBox(width: 8),
          Text(label),
        ],
      ),
    );
  }
}
