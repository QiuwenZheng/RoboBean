import 'dart:convert';
import 'dart:typed_data';

/// OpenAI 兼容协议（`/chat/completions`）里的一条消息。
sealed class ChatMessage {
  const ChatMessage();

  Map<String, dynamic> toJson();
}

class SystemMessage extends ChatMessage {
  const SystemMessage(this.content);

  final String content;

  @override
  Map<String, dynamic> toJson() => {'role': 'system', 'content': content};
}

class UserMessage extends ChatMessage {
  const UserMessage(this.content, {this.images = const []});

  final String content;

  /// 图片（截图、照片），按 OpenAI 的多段内容格式和文字一起发送，模型要支持图片输入。
  final List<Uint8List> images;

  @override
  Map<String, dynamic> toJson() => {
    'role': 'user',
    // 没有图片时仍发纯文本：不支持多段内容的服务也能用。
    'content': images.isEmpty
        ? content
        : [
            // 只发图片时不带空的文字段。
            if (content.isNotEmpty) {'type': 'text', 'text': content},
            for (final image in images)
              {
                'type': 'image_url',
                'image_url': {
                  'url':
                      'data:${imageMimeType(image)};base64,${base64Encode(image)}',
                },
              },
          ],
  };
}

/// 按文件头判断图片格式：截图是 PNG，照片多半是 JPEG，data URL 里要写对。认不出时按 JPEG。
String imageMimeType(Uint8List bytes) {
  bool startsWith(List<int> magic, [int offset = 0]) {
    if (bytes.length < offset + magic.length) return false;
    for (var i = 0; i < magic.length; i++) {
      if (bytes[offset + i] != magic[i]) return false;
    }
    return true;
  }

  if (startsWith([0x89, 0x50, 0x4E, 0x47])) return 'image/png';
  if (startsWith(ascii.encode('GIF8'))) return 'image/gif';
  if (startsWith(ascii.encode('WEBP'), 8)) return 'image/webp';
  return 'image/jpeg';
}

class AssistantMessage extends ChatMessage {
  const AssistantMessage({
    this.content,
    this.reasoning,
    this.toolCalls = const [],
  });

  final String? content;

  /// 思考内容（DeepSeek 等返回的 `reasoning_content`）。历史里有就原样回传：
  /// 请求带工具时，DeepSeek 要求把之前每一轮的思考都传回去，否则返回 400（设计文档 8.2）。
  final String? reasoning;
  final List<ToolCall> toolCalls;

  @override
  Map<String, dynamic> toJson() => {
    'role': 'assistant',
    'content': content,
    if (reasoning?.isNotEmpty ?? false) 'reasoning_content': reasoning,
    if (toolCalls.isNotEmpty)
      'tool_calls': [for (final call in toolCalls) call.toJson()],
  };
}

/// 一个工具的执行结果。模型一次要求调用几个工具，后面就要紧跟几条，用 [toolCallId] 对应。
class ToolMessage extends ChatMessage {
  const ToolMessage(this.toolCallId, this.content);

  final String toolCallId;
  final String content;

  @override
  Map<String, dynamic> toJson() => {
    'role': 'tool',
    'tool_call_id': toolCallId,
    'content': content,
  };
}

/// 模型要求调用的一个工具。[arguments] 是模型生成的 JSON 字符串，不一定合法。
class ToolCall {
  const ToolCall({
    required this.id,
    required this.name,
    required this.arguments,
  });

  /// 从接口返回的格式读取，[toJson] 的逆过程。
  factory ToolCall.fromJson(Map<String, dynamic> json) {
    final function = json['function'] as Map?;
    return ToolCall(
      id: json['id'] as String? ?? '',
      name: function?['name'] as String? ?? '',
      arguments: function?['arguments'] as String? ?? '',
    );
  }

  final String id;
  final String name;
  final String arguments;

  /// 解析参数。模型给的不是 JSON 对象时抛出 [FormatException]。
  Map<String, dynamic> decodeArguments() {
    final decoded = jsonDecode(arguments.trim().isEmpty ? '{}' : arguments);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('工具参数不是 JSON 对象');
    }
    return decoded;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': 'function',
    'function': {'name': name, 'arguments': arguments},
  };
}

/// 提供给模型的一个工具：名字、说明和参数的 JSON Schema。
class ToolSpec {
  const ToolSpec({
    required this.name,
    required this.description,
    required this.parameters,
  });

  final String name;
  final String description;
  final Map<String, dynamic> parameters;

  Map<String, dynamic> toJson() => {
    'type': 'function',
    'function': {
      'name': name,
      'description': description,
      'parameters': parameters,
    },
  };
}

class ChatUsage {
  const ChatUsage({
    this.promptTokens = 0,
    this.completionTokens = 0,
    this.cachedPromptTokens = 0,
  });

  final int promptTokens;
  final int completionTokens;

  /// 命中服务商上下文缓存的输入 token，计费更便宜。
  final int cachedPromptTokens;

  ChatUsage operator +(ChatUsage other) => ChatUsage(
    promptTokens: promptTokens + other.promptTokens,
    completionTokens: completionTokens + other.completionTokens,
    cachedPromptTokens: cachedPromptTokens + other.cachedPromptTokens,
  );
}

/// 流式响应里的一小段增量。
class ChatDelta {
  const ChatDelta({
    this.content = '',
    this.reasoning = '',
    this.toolCalls = const [],
    this.usage,
  });

  final String content;
  final String reasoning;

  /// 只在最后一段里有：参数是一片片传来的，拼完整了才给出来。
  final List<ToolCall> toolCalls;

  /// 只在最后一段里有（请求时带了 `stream_options.include_usage`）。
  final ChatUsage? usage;
}

class ChatResponse {
  const ChatResponse({
    required this.message,
    this.finishReason,
    this.usage = const ChatUsage(),
  });

  final AssistantMessage message;
  final String? finishReason;
  final ChatUsage usage;
}

/// 请求模型失败：网络错误、HTTP 错误码，或返回内容看不懂。
class LlmException implements Exception {
  const LlmException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() =>
      statusCode == null ? message : 'HTTP $statusCode：$message';
}

/// 能进行对话补全的模型。Agent 和聊天只依赖这个接口，测试里可以换成假的实现。
abstract interface class ChatModel {
  /// 能看图：设置里模型的"能看图"标记（设计文档 8.2）。为 false 时不发图片，Agent 只用 UI 树。
  bool get vision;

  /// 一次性返回完整回复，Agent 用。
  /// [requireTool] 为 true 时要求模型必须调用一个工具。
  /// [cancel] 完成时放弃这次请求。
  Future<ChatResponse> chat(
    List<ChatMessage> messages, {
    List<ToolSpec> tools = const [],
    bool requireTool = false,
    Future<void>? cancel,
  });

  /// 流式返回回复，聊天用。取消订阅就会中断请求。
  Stream<ChatDelta> stream(
    List<ChatMessage> messages, {
    List<ToolSpec> tools = const [],
  });
}

/// 组装 `/chat/completions` 的请求体。
Map<String, dynamic> buildChatRequest({
  required String model,
  required List<ChatMessage> messages,
  List<ToolSpec> tools = const [],
  String? toolChoice,
}) => {
  'model': model,
  'messages': [for (final message in messages) message.toJson()],
  if (tools.isNotEmpty) 'tools': [for (final tool in tools) tool.toJson()],
  if (tools.isNotEmpty && toolChoice != null) 'tool_choice': toolChoice,
};

/// 解析 `/chat/completions` 的响应体。
ChatResponse parseChatResponse(Map<String, dynamic> json) {
  final choices = json['choices'];
  if (choices is! List || choices.isEmpty) {
    throw const LlmException('响应里没有 choices');
  }
  final choice = choices.first as Map<String, dynamic>;
  final message = (choice['message'] as Map<String, dynamic>?) ?? const {};
  final toolCalls = <ToolCall>[
    for (final raw in (message['tool_calls'] as List?) ?? const [])
      if (raw is Map<String, dynamic>) ToolCall.fromJson(raw),
  ];

  final usage = json['usage'] as Map<String, dynamic>?;
  return ChatResponse(
    message: AssistantMessage(
      content: message['content'] as String?,
      reasoning: message['reasoning_content'] as String?,
      toolCalls: toolCalls,
    ),
    finishReason: choice['finish_reason'] as String?,
    usage: usage == null ? const ChatUsage() : _parseUsage(usage),
  );
}

/// 解析流式响应（SSE）：每个事件是一行 `data: {json}`，最后一行是 `data: [DONE]`。
/// 空行、`: keep-alive` 这样的注释行跳过。没读到 `[DONE]` 连接就关了（网络断开、
/// 代理超时），说明回复不完整，抛出 [LlmException]。
Stream<ChatDelta> parseChatStream(Stream<List<int>> bytes) async* {
  // 用 bind 而不是 transform：dio 给的是 Stream<Uint8List>，transform 在运行时会类型不匹配。
  final lines = const LineSplitter().bind(utf8.decoder.bind(bytes));
  final toolCalls = <int, ToolCall>{};
  await for (final line in lines) {
    if (!line.startsWith('data:')) continue;
    final data = line.substring(5).trim();
    if (data == '[DONE]') {
      if (toolCalls.isNotEmpty) {
        yield ChatDelta(toolCalls: [...toolCalls.values]);
      }
      return;
    }
    final json = jsonDecode(data) as Map<String, dynamic>;
    // 有的服务在流中途出错时发一个 error 事件。
    final error = json['error'];
    if (error != null) {
      throw LlmException('${error is Map ? error['message'] : error}');
    }
    final choices = json['choices'] as List? ?? const [];
    final delta = choices.isEmpty
        ? null
        : (choices.first as Map<String, dynamic>)['delta'] as Map?;
    // 第一片带 id 和名字，后面的只带参数的一段，按 index 拼起来。
    for (final raw in delta?['tool_calls'] as List? ?? const []) {
      final part = ToolCall.fromJson(raw as Map<String, dynamic>);
      toolCalls.update(
        raw['index'] as int? ?? 0,
        (call) => ToolCall(
          id: call.id,
          name: call.name,
          arguments: call.arguments + part.arguments,
        ),
        ifAbsent: () => part,
      );
    }
    final usage = json['usage'] as Map<String, dynamic>?;
    yield ChatDelta(
      content: delta?['content'] as String? ?? '',
      reasoning: delta?['reasoning_content'] as String? ?? '',
      usage: usage == null ? null : _parseUsage(usage),
    );
  }
  throw const LlmException('连接中断，回复不完整');
}

ChatUsage _parseUsage(Map<String, dynamic> usage) => ChatUsage(
  promptTokens: (usage['prompt_tokens'] as num?)?.toInt() ?? 0,
  completionTokens: (usage['completion_tokens'] as num?)?.toInt() ?? 0,
  // DeepSeek 用 prompt_cache_hit_tokens，OpenAI 用 prompt_tokens_details.cached_tokens。
  cachedPromptTokens:
      ((usage['prompt_cache_hit_tokens'] ??
                  (usage['prompt_tokens_details'] as Map?)?['cached_tokens'])
              as num?)
          ?.toInt() ??
      0,
);
