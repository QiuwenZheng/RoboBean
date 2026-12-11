import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/llm/model_catalog.dart';
import '../../core/platform/automation.dart';
import '../../core/storage/database.dart';
import '../../core/storage/image_store.dart';
import '../../core/update/updater.dart';
import '../../l10n/app_localizations.dart';
import 'chat_controller.dart';
import 'conversation_drawer.dart';
import 'image_thumbnail.dart';
import 'task_card.dart';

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
  final _picker = ImagePicker();

  /// 选好还没发出去的图片。
  final _pending = <XFile>[];

  /// 这次打开 App 期间不再提示开启手机操作。
  var _setupDismissed = false;

  /// 这次打开 App 期间不再提示更新。
  var _updateDismissed = false;

  @override
  void initState() {
    super.initState();
    _recoverLostImages();
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  /// 拍照、选图时 App 在后台，可能被系统杀掉（MagicOS 退到后台十几秒就会清理，见设计文档第 12 节）。
  /// 重新打开时把刚才拍的、选的图取回来。
  Future<void> _recoverLostImages() async {
    final LostDataResponse lost;
    try {
      lost = await _picker.retrieveLostData();
    } on MissingPluginException {
      return; // 组件测试里没有这个插件。
    }
    final files = lost.files;
    if (files != null && mounted) setState(() => _pending.addAll(files));
  }

  Future<void> _pickImages() async {
    final l = AppLocalizations.of(context);
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: Text(l.takePhoto),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: Text(l.pickFromGallery),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;
    // 不传尺寸和质量参数，拿到的就是原图：客户端不缩放、不压缩（设计文档 8.4）。
    final picked = switch (source) {
      ImageSource.camera => [?await _picker.pickImage(source: source)],
      ImageSource.gallery => await _picker.pickMultiImage(),
    };
    if (mounted) setState(() => _pending.addAll(picked));
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    final images = List.of(_pending);
    final controller = ref.read(chatControllerProvider.notifier);
    // 上一条还在存图片、写数据库（还没出现停止按钮）时发送会被忽略，草稿留着。
    if (text.isEmpty && images.isEmpty || controller.busy) return;
    _input.clear();
    setState(_pending.clear);
    try {
      await controller.send(text, images: images);
    } catch (e) {
      // 存图片或写数据库失败，消息没发出去：草稿放回输入框，可以再发。
      // 等待期间又输入了内容就接在后面，不覆盖。
      if (!mounted) return;
      _input.text = [text, _input.text].where((s) => s.isNotEmpty).join('\n');
      setState(() => _pending.addAll(images));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context).sendFailed('$e'))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final conversationId = ref.watch(currentConversationProvider).value;
    final model = ref.watch(defaultModelProvider);
    final live = ref.watch(chatControllerProvider);
    final busy = live?.status == MessageStatus.streaming;
    final vision = model.value?.model.vision ?? false;
    final controller = ref.read(chatControllerProvider.notifier);
    final messages = conversationId == null
        ? const <Message>[]
        : ref.watch(_messagesProvider(conversationId)).value ?? const [];
    final title = conversationId == null
        ? null
        : ref.watch(_conversationProvider(conversationId)).value?.title;

    final phoneOff = ref.watch(serviceStatusProvider).value?.enabled == false;
    final newRelease = ref.watch(updatePromptProvider).value;

    return Scaffold(
      drawer: const ConversationDrawer(),
      appBar: AppBar(
        title: Text(title ?? l.appName),
        actions: [
          IconButton(
            tooltip: l.newChat,
            icon: const Icon(Icons.add_comment_outlined),
            onPressed: conversationId == null
                ? null
                : () =>
                      ref.read(currentConversationProvider.notifier).open(null),
          ),
          if (kDebugMode)
            IconButton(
              tooltip: l.debug,
              icon: const Icon(Icons.bug_report_outlined),
              onPressed: () => context.push('/debug'),
            ),
          IconButton(
            tooltip: l.settings,
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push('/settings'),
          ),
        ],
      ),
      body: Column(
        children: [
          if (phoneOff && !_setupDismissed)
            MaterialBanner(
              content: Text(l.phoneControlOff),
              actions: [
                TextButton(
                  onPressed: () => setState(() => _setupDismissed = true),
                  child: Text(l.later),
                ),
                TextButton(
                  onPressed: () => context.push('/settings/phone'),
                  child: Text(l.turnOn),
                ),
              ],
            ),
          // 回答和手机任务进行中不提示：安装更新会关掉 App。
          if (newRelease != null && !_updateDismissed && !busy)
            MaterialBanner(
              content: Text(l.newVersion(newRelease.version)),
              actions: [
                TextButton(
                  onPressed: () => setState(() => _updateDismissed = true),
                  child: Text(l.later),
                ),
                TextButton(
                  onPressed: () => context.push('/settings/update'),
                  child: Text(l.view),
                ),
              ],
            ),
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
                        if (message.role == MessageRole.tool) {
                          return TaskCard(message);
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
              padding: const EdgeInsets.fromLTRB(4, 8, 8, 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_pending.isNotEmpty)
                    _PendingImages(
                      _pending,
                      onRemove: (image) =>
                          setState(() => _pending.remove(image)),
                    ),
                  _inputRow(model, vision: vision, busy: busy),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _inputRow(
    AsyncValue<ResolvedModel?> model, {
    required bool vision,
    required bool busy,
  }) {
    final controller = ref.read(chatControllerProvider.notifier);
    final l = AppLocalizations.of(context);
    return Row(
      children: [
        IconButton(
          tooltip: vision ? l.addImage : l.modelCannotSeeImages,
          icon: const Icon(Icons.add_photo_alternate_outlined),
          onPressed: vision ? _pickImages : null,
        ),
        Expanded(
          child: TextField(
            controller: _input,
            enabled: model.value != null,
            minLines: 1,
            maxLines: 6,
            decoration: InputDecoration(
              hintText: l.messageHint,
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ),
        const SizedBox(width: 8),
        busy
            ? IconButton.filledTonal(
                tooltip: l.stop,
                icon: const Icon(Icons.stop),
                onPressed: controller.stop,
              )
            : IconButton.filled(
                tooltip: l.send,
                icon: const Icon(Icons.arrow_upward),
                onPressed: model.value == null ? null : _send,
              ),
      ],
    );
  }
}

class _EmptyHint extends StatelessWidget {
  const _EmptyHint(this.model);

  final AsyncValue<ResolvedModel?> model;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = AppLocalizations.of(context);
    return Center(
      child: switch (model) {
        AsyncData(value: null) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l.addProviderInSettings),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => context.push('/settings'),
              child: Text(l.goToSettings),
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

class _UserMessage extends ConsumerWidget {
  const _UserMessage(this.message);

  final Message message;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(imageStoreProvider).value;
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.only(left: 48, top: 8, bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.secondaryContainer,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            if (store != null && message.images.isNotEmpty)
              Wrap(
                spacing: 4,
                runSpacing: 4,
                alignment: WrapAlignment.end,
                children: [
                  for (final name in message.images)
                    ImageThumbnail(store.file(name)),
                ],
              ),
            if (message.content.isNotEmpty) Text(message.content),
          ],
        ),
      ),
    );
  }
}

/// 选好还没发出去的图片，点右上角的叉去掉。
class _PendingImages extends StatelessWidget {
  const _PendingImages(this.images, {required this.onRemove});

  final List<XFile> images;
  final ValueChanged<XFile> onRemove;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 72,
    child: ListView(
      scrollDirection: Axis.horizontal,
      children: [
        for (final image in images)
          Padding(
            padding: const EdgeInsets.only(left: 8, bottom: 8),
            child: Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.file(
                    File(image.path),
                    width: 64,
                    height: 64,
                    fit: BoxFit.cover,
                    cacheWidth: 192,
                  ),
                ),
                Positioned(
                  top: 2,
                  right: 2,
                  child: GestureDetector(
                    onTap: () => onRemove(image),
                    child: const CircleAvatar(
                      radius: 10,
                      backgroundColor: Colors.black54,
                      child: Icon(Icons.close, size: 14, color: Colors.white),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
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
    final l = AppLocalizations.of(context);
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
          // 要求操作手机的那条回复后面还有任务卡片和最后的回复，不用显示模型和按钮。
          if (!streaming && message.toolCalls.isEmpty)
            Row(
              children: [
                Text(
                  [
                    message.model,
                    if (message.status == MessageStatus.stopped) l.stopped,
                  ].join(' · '),
                  style: muted,
                ),
                const Spacer(),
                if (message.content.isNotEmpty)
                  IconButton(
                    tooltip: l.copy,
                    iconSize: 18,
                    icon: const Icon(Icons.copy_outlined),
                    onPressed: () =>
                        Clipboard.setData(ClipboardData(text: message.content)),
                  ),
                if (onRegenerate != null)
                  IconButton(
                    tooltip: l.regenerate,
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
                Text(
                  widget.thinking
                      ? AppLocalizations.of(context).thinking
                      : AppLocalizations.of(context).thought,
                  style: style,
                ),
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
