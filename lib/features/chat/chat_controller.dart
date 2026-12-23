import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart' show XFile;

import '../../core/agent/operate_phone.dart';
import '../../core/agent/timing.dart';
import '../../core/llm/chat_types.dart';
import '../../core/llm/model_catalog.dart';
import '../../core/storage/database.dart';
import '../../core/storage/image_store.dart';

/// 当前打开的会话。null 表示新对话，发第一条消息时才建。启动时打开最近的会话。
final currentConversationProvider =
    AsyncNotifierProvider<CurrentConversation, int?>(CurrentConversation.new);

class CurrentConversation extends AsyncNotifier<int?> {
  @override
  Future<int?> build() => ref.read(databaseProvider).latestConversationId();

  void open(int? id) => state = AsyncData(id);
}

/// 正在生成（或刚生成完）的那条回复，或者正在执行的工具。界面上这条消息显示这里的内容：
/// 生成中的内容只在内存里，结束时才写进数据库。同一时间只有一条。
final chatControllerProvider = NotifierProvider<ChatController, Message?>(
  ChatController.new,
);

class ChatController extends Notifier<Message?> {
  final _content = StringBuffer();
  final _reasoning = StringBuffer();
  Timer? _refresh;

  /// 从开始发送到生成结束。连点发送或重新生成时，后面几次直接忽略：
  /// 插入生成中的回复前要先存图片、写数据库，这段时间界面上还没显示停止按钮。
  var _busy = false;

  /// 这时发送会被忽略，界面就不清空输入框。
  bool get busy => _busy;

  /// 点停止时完成。每轮回复换一个新的。
  var _stop = Completer<void>();

  AppDatabase get _db => ref.read(databaseProvider);

  /// 正在生成的回复，内容是到目前为止收到的。
  Message get _current =>
      state!.copyWith(content: '$_content', reasoning: '$_reasoning');

  @override
  Message? build() => null;

  /// 发一条消息，可以带图片（界面上只有默认模型能看图时才能选图）。
  /// 存图片或写数据库出错时消息没发出去，抛出异常，界面把草稿放回输入框。
  Future<void> send(String text, {List<XFile> images = const []}) async {
    if (_busy) return;
    _busy = true;
    final timing = Timing();
    final int conversationId;
    try {
      // 点发送时就定下发到哪个会话：存图片期间用户可能切到了别的会话。
      final current = await ref.read(currentConversationProvider.future);
      final store = await ref.read(imageStoreProvider.future);
      final names = [for (final image in images) await store.save(image)];
      conversationId = current ?? await _db.createConversation(_title(text));
      await _db.addMessage(
        MessagesCompanion.insert(
          conversationId: conversationId,
          role: MessageRole.user,
          content: Value(text),
          images: Value(names),
          status: MessageStatus.done,
        ),
      );
      // 新对话要切到刚建的会话；用户已经切到别的会话就留在那里。
      if (ref.read(currentConversationProvider).value == current) {
        ref.read(currentConversationProvider.notifier).open(conversationId);
      }
    } catch (_) {
      _busy = false;
      rethrow;
    }
    await _reply(conversationId, timing);
  }

  /// 删掉这条回复，用当前的默认模型重新生成。前面的手机任务和它的结果留在历史里，不用重做。
  /// 失败时原回复不恢复，出错信息显示在新的回复上，可以再点重新生成。
  Future<void> regenerate(Message reply) async {
    if (_busy) return;
    _busy = true;
    final timing = Timing();
    await _db.deleteMessage(reply.id);
    await _reply(reply.conversationId, timing);
  }

  /// 停掉正在生成的回复，或者正在执行的手机任务。
  void stop() {
    if (!_stop.isCompleted) _stop.complete();
  }

  Future<void> _reply(int conversationId, Timing timing) async {
    _stop = Completer<void>();
    final phone = OperatePhone(ref, stop: stop, stopped: _stop, timing: timing);
    // 模型要求操作手机就去执行，把结果交给它再问一次，直到它直接回答。
    try {
      while (await _generate(conversationId, phone, timing)) {}
    } finally {
      await timing.measure('收尾', phone.end);
      debugPrint('[robobean] 用时：$timing');
    }
  }

  /// 请求一次模型，并执行它要求的工具。返回 true 表示工具执行完了，还要再请求一次。
  Future<bool> _generate(
    int conversationId,
    OperatePhone phone,
    Timing timing,
  ) async {
    // 先读历史再插入这条空回复，它不会进历史。
    final rows = await _db.messagesOf(conversationId);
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
    final List<ToolCall> calls;
    try {
      final catalog = ref.read(modelCatalogProvider);
      final resolved = await catalog.defaultModel();
      state = state!.copyWith(model: Value(resolved.model.modelId));
      model = await catalog.chatModel(resolved);
      final history = await _history(rows, vision: model.vision);
      calls = await timing.measure(
        '主对话模型',
        () => _stream(model, history, timing),
      );
    } catch (e) {
      // 读默认模型、API Key 或图片出错也记在这条回复上：界面上看得到，忙碌标志也会清掉。
      await _finish(MessageStatus.error, error: '$e');
      return false;
    }
    if (_stop.isCompleted || calls.isEmpty) {
      await _finish(
        _stop.isCompleted ? MessageStatus.stopped : MessageStatus.done,
      );
      return false;
    }

    final results = await _db.saveToolCalls(
      _current.copyWith(status: MessageStatus.done, toolCalls: calls),
    );
    for (final (i, call) in calls.indexed) {
      // 执行完也先不改 state 里的状态，下一条消息会接上：中间闪一下"已完成"，发送按钮就露出来了。
      state = results[i];
      String content;
      try {
        content = _stop.isCompleted
            ? '用户停止了，没有执行'
            : await phone.call(
                call,
                request: rows
                    .lastWhere((m) => m.role == MessageRole.user)
                    .content,
                messageId: results[i].id,
                model: model,
              );
      } catch (e) {
        content = '失败：$e';
      }
      results[i] = results[i].copyWith(
        content: content,
        status: _stop.isCompleted ? MessageStatus.stopped : MessageStatus.done,
      );
      await _db.saveMessage(results[i]);
    }
    if (!_stop.isCompleted) return true;
    _busy = false;
    state = results.last;
    return false;
  }

  /// 流式生成，返回模型要求调用的工具。点了停止就中断请求，提前返回。
  Future<List<ToolCall>> _stream(
    ChatModel model,
    List<ChatMessage> history,
    Timing timing,
  ) async {
    // 准备阶段（读 API Key 和图片）就点了停止，不发请求。
    if (_stop.isCompleted) return const [];
    var calls = const <ToolCall>[];
    final done = Completer<void>();
    final subscription = model
        .stream(history, tools: OperatePhone.tools)
        .listen(
          (delta) {
            _content.write(delta.content);
            _reasoning.write(delta.reasoning);
            if (delta.toolCalls.isNotEmpty) calls = delta.toolCalls;
            if (delta.usage case final usage?) timing.usage += usage;
            // 每个分片都刷新界面太频繁，攒 50 毫秒刷新一次。
            _refresh ??= Timer(const Duration(milliseconds: 50), () {
              _refresh = null;
              state = _current;
            });
          },
          onError: done.completeError,
          onDone: done.complete,
          cancelOnError: true,
        );
    void cancel() {
      unawaited(subscription.cancel());
      _refresh?.cancel();
      _refresh = null;
    }

    // 控制器在生成途中被销毁也要清理。生成完就注销，不让这次请求和里面的图片一直留着。
    final removeListener = ref.onDispose(cancel);
    try {
      await Future.any([done.future, _stop.future]);
    } finally {
      removeListener();
      cancel();
    }
    return calls;
  }

  Future<void> _finish(MessageStatus status, {String? error}) async {
    _busy = false;
    final message = _current.copyWith(status: status, error: Value(error));
    state = message;
    await _db.saveMessage(message);
  }

  /// 发给模型的系统提示词和历史。之前的图片每次都要重新发：接口是无状态的。
  /// 模型不能看图时（比如中途换了默认模型）不发图片，只在文字前注明有几张，免得发出空消息。
  Future<List<ChatMessage>> _history(
    List<Message> rows, {
    required bool vision,
  }) async {
    final store = await ref.read(imageStoreProvider.future);
    return [
      const SystemMessage(chatSystemPrompt),
      for (final m in rows)
        if (m.role == MessageRole.tool)
          // 没有内容说明执行到一半时进程被杀了。
          ToolMessage(
            m.toolCallId!,
            m.content.isEmpty ? '任务中断了，不知道做到了哪一步' : m.content,
          )
        else if (m.role == MessageRole.user)
          vision || m.images.isEmpty
              ? UserMessage(
                  m.content,
                  images: [for (final name in m.images) await store.read(name)],
                )
              : UserMessage(
                  '[${m.images.length} 张图片]${m.content.isEmpty ? '' : '\n${m.content}'}',
                )
        // 出错的回复不发（可能有半截内容）；停止的回复把已生成的部分发过去。
        else if (m.status != MessageStatus.error &&
            (m.content.isNotEmpty || m.toolCalls.isNotEmpty))
          AssistantMessage(
            content: m.content,
            reasoning: m.reasoning,
            toolCalls: m.toolCalls,
          ),
    ];
  }

  /// 第一条消息的第一行，最多 30 个字；只发了图片时叫"图片"。
  static String _title(String text) {
    final line = text.trim().split('\n').first;
    return line.isEmpty ? '图片' : String.fromCharCodes(line.runes.take(30));
  }
}
