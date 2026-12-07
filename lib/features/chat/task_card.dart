import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/database.dart';
import '../../core/storage/image_store.dart';
import '../../l10n/app_localizations.dart';
import 'chat_controller.dart';
import 'image_thumbnail.dart';

final _runProvider = StreamProvider.autoDispose.family<AgentRun?, int>(
  (ref, messageId) => ref.watch(databaseProvider).watchRun(messageId),
);

final _stepsProvider = StreamProvider.autoDispose.family<List<AgentStep>, int>(
  (ref, runId) => ref.watch(databaseProvider).watchSteps(runId),
);

/// 聊天里的手机任务：任务、当前步骤或结果、最后一张截图，点开看每一步。
class TaskCard extends ConsumerWidget {
  const TaskCard(this.message, {super.key});

  /// 工具调用的消息（role 是 tool）。
  final Message message;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final run = ref.watch(_runProvider(message.id)).value;
    final steps = run == null
        ? const <AgentStep>[]
        : ref.watch(_stepsProvider(run.id)).value ?? const [];
    final store = ref.watch(imageStoreProvider).value;
    final screenshot = steps.map((s) => s.screenshot).nonNulls.lastOrNull;
    final running = message.status == MessageStatus.streaming;
    final outcome = run?.outcome;

    final String status;
    if (outcome != null) {
      status = [
        l.taskOutcome(outcome.name),
        if (steps.isNotEmpty) l.taskSteps(steps.length),
      ].join(' · ');
    } else if (steps.isNotEmpty) {
      status = _describe(steps.last);
    } else {
      // 没有开始的任务只有一句原因，例如无障碍服务没开。
      status = running ? l.taskStarting : message.content;
    }

    return Card.outlined(
      margin: const EdgeInsets.symmetric(vertical: 8),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        // 收起时也要能看到停止按钮，所以执行中用它换掉展开箭头。
        trailing: running
            ? IconButton(
                tooltip: l.stop,
                icon: const Icon(Icons.stop_circle_outlined),
                onPressed: ref.read(chatControllerProvider.notifier).stop,
              )
            : null,
        shape: const Border(),
        leading: switch (outcome) {
          null when running => const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          AgentOutcome.succeeded => Icon(
            Icons.check_circle_outline,
            color: theme.colorScheme.primary,
          ),
          AgentOutcome.needsUser => Icon(
            Icons.back_hand_outlined,
            color: theme.colorScheme.tertiary,
          ),
          AgentOutcome.cancelled || AgentOutcome.interrupted => Icon(
            Icons.stop_circle_outlined,
            color: theme.colorScheme.outline,
          ),
          _ => Icon(Icons.error_outline, color: theme.colorScheme.error),
        },
        title: Text(run?.goal ?? l.phoneTask),
        subtitle: Text(status),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final step in steps)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(_describe(step), style: theme.textTheme.bodySmall),
            ),
          if (store != null && screenshot != null)
            ImageThumbnail(store.file(screenshot), width: 90, height: 196),
        ],
      ),
    );
  }

  static String _describe(AgentStep step) =>
      '${step.number}. ${step.purpose ?? step.action}';
}
