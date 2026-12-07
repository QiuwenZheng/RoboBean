import 'dart:async';
import 'dart:convert';

import 'package:andrent/core/llm/chat_types.dart';
import 'package:andrent/core/llm/model_catalog.dart';
import 'package:andrent/core/storage/database.dart';

/// 每次请求返回一个由测试控制的流，记下发给模型的历史（不含系统提示词）。
class StreamModel implements ChatModel {
  final requests = <List<ChatMessage>>[];
  late StreamController<ChatDelta> reply;

  /// 下一次流式请求发出时完成。
  var requested = Completer<void>();

  /// 手机子 Agent 的每一步怎么回复。
  Future<ChatResponse> Function()? onChat;

  @override
  bool vision = false;

  @override
  Stream<ChatDelta> stream(
    List<ChatMessage> messages, {
    List<ToolSpec> tools = const [],
  }) {
    requests.add(messages.skip(1).toList());
    reply = StreamController();
    requested.complete();
    requested = Completer();
    return reply.stream;
  }

  @override
  Future<ChatResponse> chat(
    List<ChatMessage> messages, {
    List<ToolSpec> tools = const [],
    bool requireTool = false,
    Future<void>? cancel,
  }) => onChat!();
}

/// 模型要求用 operate_phone 做 [goal]。
ChatDelta operatePhone(String goal, {String id = 'call_1'}) => ChatDelta(
  toolCalls: [
    ToolCall(
      id: id,
      name: 'operate_phone',
      arguments: jsonEncode({'goal': goal}),
    ),
  ],
);

/// 模型决定留在当前页面。
const stayInApp = ChatDelta(
  toolCalls: [ToolCall(id: 'call_2', name: 'stay_in_app', arguments: '')],
);

/// 手机子 Agent 调用一个工具。
ChatResponse toolReply(String name, Map<String, dynamic> args) => ChatResponse(
  message: AssistantMessage(
    toolCalls: [ToolCall(id: 'call', name: name, arguments: jsonEncode(args))],
  ),
  usage: const ChatUsage(promptTokens: 100, completionTokens: 10),
);

/// 不管选的是哪个模型，都返回给定的假模型。
class FakeCatalog extends ModelCatalog {
  FakeCatalog(super.db, this.model);

  final ChatModel model;

  /// 测试可以让读模型配置卡住，真实情况下这时在读加密存储里的 API Key。
  Future<void> Function() loading = () async {};

  @override
  Future<ChatModel> chatModel(ResolvedModel resolved) async {
    await loading();
    return model;
  }
}

/// 加一个服务商和一个模型 flash，它自动成为默认模型。
Future<void> addDefaultModel(AppDatabase database) async {
  final providerId = await database.saveProvider(name: 'p', baseUrl: 'u');
  await database.addModels(providerId, ['flash']);
}
