import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/database.dart';
import '../../core/storage/image_store.dart';
import '../../l10n/app_localizations.dart';
import 'image_thumbnail.dart';

/// 聊天里某条工具调用消息对应的手机任务。
final runProvider = StreamProvider.autoDispose.family<AgentRun?, int>(
  (ref, messageId) => ref.watch(databaseProvider).watchRun(messageId),
);

final runStepsProvider = StreamProvider.autoDispose
    .family<List<AgentStep>, int>(
      (ref, runId) => ref.watch(databaseProvider).watchSteps(runId),
    );

String describeStep(AgentStep step) =>
    '${step.number}. ${step.purpose ?? step.action}';

/// 回放一次手机任务：每一步的动作和结果，点开看当时的截图、模型的思考和屏幕描述。
class RunPage extends ConsumerWidget {
  const RunPage(this.messageId, {super.key});

  final int messageId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final run = ref.watch(runProvider(messageId)).value;
    if (run == null) return Scaffold(appBar: AppBar());
    final steps = ref.watch(runStepsProvider(run.id)).value ?? const [];
    final store = ref.watch(imageStoreProvider).value;
    final seconds = run.endedAt?.difference(run.startedAt).inSeconds;
    return Scaffold(
      appBar: AppBar(title: Text(l.taskReplay)),
      body: SelectionArea(
        child: ListView.builder(
          itemCount: steps.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return ListTile(
                title: Text(run.goal),
                subtitle: Text(
                  [
                    if (run.outcome != null) l.taskOutcome(run.outcome!.name),
                    l.taskSteps(steps.length),
                    if (seconds != null) l.taskSeconds(seconds),
                  ].join(' · '),
                ),
              );
            }
            final step = steps[index - 1];
            final result = step.result;
            return ExpansionTile(
              // 列表回收后再滑回来，展开状态还在。
              key: PageStorageKey(step.number),
              title: Text(describeStep(step)),
              subtitle: Text([step.action, ?result].join('\n')),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (store != null && step.screenshot != null)
                  ImageThumbnail(
                    store.file(step.screenshot!),
                    width: 180,
                    height: 392,
                  ),
                _Section(l.modelOutput, step.modelOutput),
                _Section(l.screenText, step.screen),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title, this.text);

  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.labelLarge),
          const SizedBox(height: 4),
          Text(text, style: theme.bodySmall),
        ],
      ),
    );
  }
}
