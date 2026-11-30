import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:gpt_markdown/gpt_markdown.dart';

import '../../core/llm/model_catalog.dart';
import '../../core/storage/database.dart';
import 'chat_controller.dart';
import 'conversation_drawer.dart';

final _messagesProvider = StreamProvider.autoDispose.family<List<Message>, int>(
  (ref, id) => ref.watch(databaseProvider).watchMessages(id),
);

final _conversationProvider = StreamProvider.autoDispose
    .family<Conversation?, int>(
      (ref, id) => ref.watch(databaseProvider).watchConversation(id),
    );

/// 首页：聊天。左上角打开会话列表。
class ChatPage extends ConsumerStatefulWidget {
  const ChatPage({super.key});

  @override
  ConsumerState<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends ConsumerState<ChatPage> {
  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _send() {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    _input.clear();
    ref.read(chatControllerProvider.notifier).send(text);
  }

  @override
  Widget build(BuildContext context) {
    final conversationId = ref.watch(currentConversationProvider).value;
    final model = ref.watch(defaultModelProvider);
    final live = ref.watch(chatControllerProvider);
    final busy = live?.status == MessageStatus.streaming;
    final controller = ref.read(chatControllerProvider.notifier);
    final messages = conversationId == null
        ? const <Message>[]
        : ref.watch(_messagesProvider(conversationId)).value ?? const [];
    final title = conversationId == null
        ? null
        : ref.watch(_conversationProvider(conversationId)).value?.title;

    return Scaffold(
      drawer: const ConversationDrawer(),
      appBar: AppBar(
        title: Text(title ?? 'Andrent'),
        actions: [
          IconButton(
            tooltip: '新对话',
            icon: const Icon(Icons.add_comment_outlined),
            onPressed: conversationId == null
                ? null
                : () =>
                      ref.read(currentConversationProvider.notifier).open(null),
          ),
          IconButton(
            tooltip: '调试',
            icon: const Icon(Icons.bug_report_outlined),
            onPressed: () => context.push('/debug'),
          ),
          IconButton(
            tooltip: '设置',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push('/settings'),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: messages.isEmpty
                ? _EmptyHint(model)
                : SelectionArea(
                    // 倒序排列，新内容在底部出现时列表自动贴着底部。
                    child: ListView.builder(
                      reverse: true,
                      padding: const EdgeInsets.all(16),
                      itemCount: messages.length,
                      itemBuilder: (context, index) {
                        final row = messages[messages.length - 1 - index];
                        final message = live?.id == row.id ? live! : row;
                        if (message.role == MessageRole.user) {
                          return _UserMessage(message);
                        }
                        return _AssistantMessage(
                          message,
                          // 没有默认模型时和发送一样不能用，否则会先删掉回复再报错。
                          onRegenerate:
                              index == 0 && !busy && model.value != null
                              ? () => controller.regenerate(message)
                              : null,
                        );
                      },
                    ),
                  ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      enabled: model.value != null,
                      minLines: 1,
                      maxLines: 6,
                      decoration: const InputDecoration(
                        hintText: '发消息',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  busy
                      ? IconButton.filledTonal(
                          tooltip: '停止',
                          icon: const Icon(Icons.stop),
                          onPressed: controller.stop,
                        )
                      : IconButton.filled(
                          tooltip: '发送',
                          icon: const Icon(Icons.arrow_upward),
                          onPressed: model.value == null ? null : _send,
                        ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyHint extends StatelessWidget {
  const _EmptyHint(this.model);

  final AsyncValue<ResolvedModel?> model;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: switch (model) {
        AsyncData(value: null) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('先到设置里添加服务商和模型'),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => context.push('/settings'),
              child: const Text('去设置'),
            ),
          ],
        ),
        AsyncData(:final value?) => Text(
          value.model.modelId,
          style: theme.textTheme.titleMedium?.copyWith(
            color: theme.colorScheme.outline,
          ),
        ),
        _ => const SizedBox(),
      },
    );
  }
}

class _UserMessage extends StatelessWidget {
  const _UserMessage(this.message);

  final Message message;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerRight,
    child: Container(
      margin: const EdgeInsets.only(left: 48, top: 8, bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(message.content),
    ),
  );
}

class _AssistantMessage extends StatelessWidget {
  const _AssistantMessage(this.message, {this.onRegenerate});

  final Message message;

  /// 只有最后一条回复、不在生成、并且有默认模型时才能重新生成。
  final VoidCallback? onRegenerate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final streaming = message.status == MessageStatus.streaming;
    final muted = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.outline,
    );
    final error = message.error;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (message.reasoning.isNotEmpty)
            _Reasoning(
              message.reasoning,
              thinking: streaming && message.content.isEmpty,
            ),
          if (message.content.isNotEmpty)
            GptMarkdown(message.content, useDollarSignsForLatex: true),
          if (streaming && message.content.isEmpty && message.reasoning.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          if (error != null)
            Text(error, style: TextStyle(color: theme.colorScheme.error)),
          if (!streaming)
            Row(
              children: [
                Text(
                  [
                    message.model,
                    if (message.status == MessageStatus.stopped) '已停止',
                  ].join(' · '),
                  style: muted,
                ),
                const Spacer(),
                if (message.content.isNotEmpty)
                  IconButton(
                    tooltip: '复制',
                    iconSize: 18,
                    icon: const Icon(Icons.copy_outlined),
                    onPressed: () =>
                        Clipboard.setData(ClipboardData(text: message.content)),
                  ),
                if (onRegenerate != null)
                  IconButton(
                    tooltip: '重新生成',
                    iconSize: 18,
                    icon: const Icon(Icons.refresh),
                    onPressed: onRegenerate,
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// 思考内容，默认折叠。
class _Reasoning extends StatefulWidget {
  const _Reasoning(this.text, {required this.thinking});

  final String text;

  /// 还在思考，正文没开始。
  final bool thinking;

  @override
  State<_Reasoning> createState() => _ReasoningState();
}

class _ReasoningState extends State<_Reasoning> {
  var _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: () => setState(() => _expanded = !_expanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(widget.thinking ? '思考中…' : '已思考', style: style),
                Icon(
                  _expanded ? Icons.expand_less : Icons.expand_more,
                  size: 18,
                  color: style?.color,
                ),
              ],
            ),
          ),
        ),
        if (_expanded)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.only(left: 10),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(color: theme.colorScheme.outlineVariant),
              ),
            ),
            child: Text(widget.text, style: style),
          ),
      ],
    );
  }
}
