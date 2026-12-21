import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/database.dart';
import '../../core/storage/image_store.dart';
import '../../l10n/app_localizations.dart';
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
    final l = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.deleteConversationTitle(conversation.title)),
        content: Text(l.deleteConversationBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l.delete),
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
    final l = AppLocalizations.of(context);
    final current = ref.watch(currentConversationProvider).value;
    // 正在生成回复的会话不能删：生成结束时还要把回复写回去。
    final generating = ref.watch(
      chatControllerProvider.select(
        (live) => live?.status == MessageStatus.streaming
            ? live!.conversationId
            : null,
      ),
    );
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
                decoration: InputDecoration(
                  hintText: l.searchConversations,
                  prefixIcon: const Icon(Icons.search),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            Expanded(
              child: conversations.isEmpty
                  ? Center(
                      child: Text(
                        _keyword.trim().isEmpty
                            ? l.noConversations
                            : l.noResults,
                      ),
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
                              tooltip: l.more,
                              onSelected: (action) => switch (action) {
                                _Action.rename => _rename(conversation),
                                _Action.delete => _delete(conversation),
                              },
                              itemBuilder: (context) => [
                                PopupMenuItem(
                                  value: _Action.rename,
                                  child: Text(l.rename),
                                ),
                                PopupMenuItem(
                                  value: _Action.delete,
                                  enabled: conversation.id != generating,
                                  child: Text(l.delete),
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
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l.rename),
      content: TextField(controller: _title, autofocus: true),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, _title.text),
          child: Text(l.save),
        ),
      ],
    );
  }
}
