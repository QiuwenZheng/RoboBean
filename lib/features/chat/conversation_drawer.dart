import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/database.dart';
import '../../core/storage/image_store.dart';
import 'chat_controller.dart';

final _conversationsProvider = StreamProvider.autoDispose
    .family<List<Conversation>, String>(
      (ref, keyword) => ref.watch(databaseProvider).watchConversations(keyword),
    );

enum _Action { rename, delete }

/// 聊天页的侧边栏：会话列表，可以搜索、切换、重命名、删除。
class ConversationDrawer extends ConsumerStatefulWidget {
  const ConversationDrawer({super.key});

  @override
  ConsumerState<ConversationDrawer> createState() => _ConversationDrawerState();
}

class _ConversationDrawerState extends ConsumerState<ConversationDrawer> {
  var _keyword = '';

  AppDatabase get _db => ref.read(databaseProvider);

  void _open(int id) {
    ref.read(currentConversationProvider.notifier).open(id);
    Navigator.pop(context);
  }

  Future<void> _rename(Conversation conversation) async {
    final title = await showDialog<String>(
      context: context,
      builder: (context) => _RenameDialog(conversation.title),
    );
    if (title != null && title.trim().isNotEmpty) {
      await _db.renameConversation(conversation.id, title);
    }
  }

  Future<void> _delete(Conversation conversation) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('删除「${conversation.title}」？'),
        content: const Text('会话里的消息会一起删除，不能恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final current = ref.read(currentConversationProvider.notifier);
    if (ref.read(currentConversationProvider).value == conversation.id) {
      current.open(null);
    }
    final images = await _db.deleteConversation(conversation.id);
    await (await ref.read(imageStoreProvider.future)).delete(images);
  }

  @override
  Widget build(BuildContext context) {
    final current = ref.watch(currentConversationProvider).value;
    final live = ref.watch(chatControllerProvider);
    // 正在生成回复的会话不能删：生成结束时还要把回复写回去。
    final generating = live?.status == MessageStatus.streaming
        ? live!.conversationId
        : null;
    final conversations =
        ref.watch(_conversationsProvider(_keyword)).value ?? const [];

    return Drawer(
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                onChanged: (value) => setState(() => _keyword = value),
                decoration: const InputDecoration(
                  hintText: '搜索标题和消息',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            Expanded(
              child: conversations.isEmpty
                  ? Center(
                      child: Text(_keyword.trim().isEmpty ? '还没有会话' : '没有找到'),
                    )
                  : ListView(
                      children: [
                        for (final conversation in conversations)
                          ListTile(
                            title: Text(
                              conversation.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            selected: conversation.id == current,
                            onTap: () => _open(conversation.id),
                            trailing: PopupMenuButton<_Action>(
                              tooltip: '更多',
                              onSelected: (action) => switch (action) {
                                _Action.rename => _rename(conversation),
                                _Action.delete => _delete(conversation),
                              },
                              itemBuilder: (context) => [
                                const PopupMenuItem(
                                  value: _Action.rename,
                                  child: Text('重命名'),
                                ),
                                PopupMenuItem(
                                  value: _Action.delete,
                                  enabled: conversation.id != generating,
                                  child: const Text('删除'),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RenameDialog extends StatefulWidget {
  const _RenameDialog(this.title);

  final String title;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _title = TextEditingController(text: widget.title);

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('重命名'),
    content: TextField(controller: _title, autofocus: true),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context, _title.text),
        child: const Text('保存'),
      ),
    ],
  );
}
