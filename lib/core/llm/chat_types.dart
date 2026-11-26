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

  /// JPEG 图片（截图），按 OpenAI 的多段内容格式和文字一起发送，模型要支持图片输入。
  final List<Uint8List> images;

  @override
  Map<String, dynamic> toJson() => {
    'role': 'user',
    // 没有图片时仍发纯文本：不支持多段内容的服务也能用。
    'content': images.isEmpty
        ? content
        : [
            {'type': 'text', 'text': content},
            for (final image in images)
              {
                'type': 'image_url',
                'image_url': {
                  'url': 'data:image/jpeg;base64,${base64Encode(image)}',
                },
              },
          ],
  };
}

class AssistantMessage extends ChatMessage {
  const AssistantMessage({
    this.content,
    this.reasoning,
    this.toolCalls = const [],
  });

  final String? content;

  /// 思考内容（DeepSeek 等返回的 `reasoning_content`）。只用于日志，不回传给模型。
  final String? reasoning;
  final List<ToolCall> toolCalls;

  @override
  Map<String, dynamic> toJson() => {
    'role': 'assistant',
    'content': content,
    if (toolCalls.isNotEmpty)
      'tool_calls': [for (final call in toolCalls) call.toJson()],
  };
}

/// 模型要求调用的一个工具。[arguments] 是模型生成的 JSON 字符串，不一定合法。
class ToolCall {
  const ToolCall({
    required this.id,
    required this.name,
    required this.arguments,
  });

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

/// 能进行一次对话补全的模型。Agent 只依赖这个接口，测试里可以换成假的实现。
abstract interface class ChatModel {
  /// [requireTool] 为 true 时要求模型必须调用一个工具。
  /// [cancel] 完成时放弃这次请求。
  Future<ChatResponse> chat(
    List<ChatMessage> messages, {
    List<ToolSpec> tools = const [],
    bool requireTool = false,
    Future<void>? cancel,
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
      if (raw is Map<String, dynamic>)
        ToolCall(
          id: raw['id'] as String? ?? '',
          name: (raw['function'] as Map?)?['name'] as String? ?? '',
          arguments: (raw['function'] as Map?)?['arguments'] as String? ?? '',
        ),
  ];

  final usage = json['usage'] as Map<String, dynamic>?;
  return ChatResponse(
    message: AssistantMessage(
      content: message['content'] as String?,
      reasoning: message['reasoning_content'] as String?,
      toolCalls: toolCalls,
    ),
    finishReason: choice['finish_reason'] as String?,
    usage: ChatUsage(
      promptTokens: (usage?['prompt_tokens'] as num?)?.toInt() ?? 0,
      completionTokens: (usage?['completion_tokens'] as num?)?.toInt() ?? 0,
      // DeepSeek 用 prompt_cache_hit_tokens，OpenAI 用 prompt_tokens_details.cached_tokens。
      cachedPromptTokens:
          ((usage?['prompt_cache_hit_tokens'] ??
                      (usage?['prompt_tokens_details']
                          as Map?)?['cached_tokens'])
                  as num?)
              ?.toInt() ??
          0,
    ),
  );
}
