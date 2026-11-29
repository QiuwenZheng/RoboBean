import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/llm/chat_types.dart';
import '../../core/llm/model_catalog.dart';
import '../../core/storage/database.dart';

/// 当前打开的会话。null 表示新对话，发第一条消息时才建。启动时打开最近的会话。
final currentConversationProvider =
    AsyncNotifierProvider<CurrentConversation, int?>(CurrentConversation.new);

class CurrentConversation extends AsyncNotifier<int?> {
  @override
  Future<int?> build() => ref.read(databaseProvider).latestConversationId();

  void open(int? id) => state = AsyncData(id);
}

/// 正在生成（或刚生成完）的那条回复。界面上这条消息显示这里的内容：
/// 生成中的内容只在内存里，结束时才写进数据库。同一时间只生成一条。
final chatControllerProvider = NotifierProvider<ChatController, Message?>(
  ChatController.new,
);

class ChatController extends Notifier<Message?> {
  StreamSubscription<ChatDelta>? _subscription;
  final _content = StringBuffer();
  final _reasoning = StringBuffer();
  Timer? _refresh;

  /// 从开始发送到生成结束。连点发送或重新生成时，后面几次直接忽略：
  /// 开始生成前要先读数据库和加密存储，这段时间界面上还没显示停止按钮。
  var _busy = false;

  AppDatabase get _db => ref.read(databaseProvider);

  @override
  Message? build() {
    ref.onDispose(() {
      _subscription?.cancel();
      _refresh?.cancel();
    });
    return null;
  }

  Future<void> send(String text) async {
    if (_busy) return;
    _busy = true;
    final conversationId =
        await ref.read(currentConversationProvider.future) ??
        await _db.createConversation(_title(text));
    ref.read(currentConversationProvider.notifier).open(conversationId);
    await _db.addMessage(
      MessagesCompanion.insert(
        conversationId: conversationId,
        role: MessageRole.user,
        content: Value(text),
        status: MessageStatus.done,
      ),
    );
    await _reply(conversationId);
  }

  /// 删掉这条回复，用当前的默认模型重新生成。失败时原回复不恢复，
  /// 出错信息显示在新的回复上，可以再点重新生成。
  Future<void> regenerate(Message reply) async {
    if (_busy) return;
    _busy = true;
    await _db.deleteMessage(reply.id);
    await _reply(reply.conversationId);
  }

  void stop() {
    final subscription = _subscription;
    // 刚好在点停止的同时生成完了。
    if (subscription == null) return;
    subscription.cancel();
    _finish(MessageStatus.stopped);
  }

  Future<void> _reply(int conversationId) async {
    // 先读历史再插入这条空回复，它不会进历史。
    final history = [
      for (final m in await _db.messagesOf(conversationId))
        if (m.role == MessageRole.user)
          UserMessage(m.content)
        // 出错的回复不发（可能有半截内容）；停止的回复把已生成的部分发过去。
        else if (m.status != MessageStatus.error && m.content.isNotEmpty)
          AssistantMessage(content: m.content),
    ];
    state = await _db.addMessage(
      MessagesCompanion.insert(
        conversationId: conversationId,
        role: MessageRole.assistant,
        status: MessageStatus.streaming,
      ),
    );
    _content.clear();
    _reasoning.clear();
    final ChatModel model;
    try {
      final resolved = await _db.defaultModel();
      if (resolved == null) {
        throw const LlmException('还没有默认模型，先到设置里添加服务商和模型');
      }
      state = state!.copyWith(model: Value(resolved.model.modelId));
      model = await ref.read(modelCatalogProvider).chatModel(resolved);
    } catch (e) {
      // 读默认模型或 API Key 出错也记在这条回复上：界面上看得到，忙碌标志也会清掉。
      return _finish(MessageStatus.error, error: '$e');
    }
    _subscription = model
        .stream(history)
        .listen(
          (delta) {
            _content.write(delta.content);
            _reasoning.write(delta.reasoning);
            // 每个分片都刷新界面太频繁，攒 50 毫秒刷新一次。
            _refresh ??= Timer(const Duration(milliseconds: 50), () {
              _refresh = null;
              state = state!.copyWith(
                content: '$_content',
                reasoning: '$_reasoning',
              );
            });
          },
          onError: (Object e) => _finish(MessageStatus.error, error: '$e'),
          onDone: () => _finish(MessageStatus.done),
          cancelOnError: true,
        );
  }

  Future<void> _finish(MessageStatus status, {String? error}) async {
    _busy = false;
    _subscription = null;
    _refresh?.cancel();
    _refresh = null;
    final message = state!.copyWith(
      content: '$_content',
      reasoning: '$_reasoning',
      status: status,
      error: Value(error),
    );
    state = message;
    await _db.saveMessage(message);
  }

  /// 第一条消息的第一行，最多 30 个字。
  static String _title(String text) =>
      String.fromCharCodes(text.trim().split('\n').first.runes.take(30));
}
