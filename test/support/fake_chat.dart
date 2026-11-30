import 'dart:async';

import 'package:andrent/core/llm/chat_types.dart';
import 'package:andrent/core/llm/model_catalog.dart';
import 'package:andrent/core/storage/database.dart';

/// 每次请求返回一个由测试控制的流，记下发给模型的历史。
class StreamModel implements ChatModel {
  final requests = <List<ChatMessage>>[];
  late StreamController<ChatDelta> reply;

  @override
  bool get vision => false;

  @override
  Stream<ChatDelta> stream(List<ChatMessage> messages) {
    requests.add(messages);
    reply = StreamController();
    return reply.stream;
  }

  @override
  Future<ChatResponse> chat(
    List<ChatMessage> messages, {
    List<ToolSpec> tools = const [],
    bool requireTool = false,
    Future<void>? cancel,
  }) => throw UnimplementedError();
}

/// 不管选的是哪个模型，都返回给定的假模型。
class FakeCatalog extends ModelCatalog {
  FakeCatalog(super.db, this.model);

  final ChatModel model;

  @override
  Future<ChatModel> chatModel(ResolvedModel resolved) async => model;
}

/// 加一个服务商和一个模型 flash，它自动成为默认模型。
Future<void> addDefaultModel(AppDatabase database) async {
  final providerId = await database.saveProvider(name: 'p', baseUrl: 'u');
  await database.addModels(providerId, ['flash']);
}
