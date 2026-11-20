import 'package:dio/dio.dart';

import 'chat_types.dart';

/// OpenAI 兼容协议的客户端（设计文档 8.3）。DeepSeek、通义、智谱、OpenRouter、
/// 局域网里的 Ollama 等都能用它。M1 只做非流式请求。
class OpenAiCompatibleClient implements ChatModel {
  OpenAiCompatibleClient({
    required String baseUrl,
    required String apiKey,
    required this.model,
    Dio? dio,
  }) : _baseUrl = _normalize(baseUrl),
       _dio = dio ?? _createDio(apiKey);

  final String _baseUrl;
  final Dio _dio;
  final String model;

  /// 有的服务不支持 `tool_choice: required`，碰到一次后就改用 `auto`。
  bool _requiredToolChoiceRejected = false;

  /// 列出服务商提供的模型 ID（`GET /models`）。
  static Future<List<String>> listModels({
    required String baseUrl,
    required String apiKey,
    Dio? dio,
  }) async {
    final client = dio ?? _createDio(apiKey);
    try {
      final response = await client.get<Map<String, dynamic>>(
        '${_normalize(baseUrl)}/models',
      );
      final data = response.data?['data'];
      if (data is! List) throw const LlmException('响应里没有 data 列表');
      return [
        for (final item in data)
          if (item is Map && item['id'] is String) item['id'] as String,
      ]..sort();
    } on DioException catch (e) {
      throw _toLlmException(e);
    }
  }

  @override
  Future<ChatResponse> chat(
    List<ChatMessage> messages, {
    List<ToolSpec> tools = const [],
    bool requireTool = false,
    Future<void>? cancel,
  }) async {
    final cancelToken = CancelToken();
    cancel?.then((_) => cancelToken.cancel());
    final useRequired = requireTool && !_requiredToolChoiceRejected;
    try {
      return await _post(
        messages,
        tools,
        useRequired ? 'required' : null,
        cancelToken,
      );
    } on LlmException catch (e) {
      if (!useRequired ||
          e.statusCode != 400 ||
          !e.message.contains('tool_choice')) {
        rethrow;
      }
      _requiredToolChoiceRejected = true;
      return _post(messages, tools, null, cancelToken);
    }
  }

  Future<ChatResponse> _post(
    List<ChatMessage> messages,
    List<ToolSpec> tools,
    String? toolChoice,
    CancelToken cancelToken,
  ) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '$_baseUrl/chat/completions',
        data: buildChatRequest(
          model: model,
          messages: messages,
          tools: tools,
          toolChoice: toolChoice,
        ),
        cancelToken: cancelToken,
      );
      final data = response.data;
      if (data == null) throw const LlmException('响应为空');
      return parseChatResponse(data);
    } on DioException catch (e) {
      throw _toLlmException(e);
    }
  }

  static Dio _createDio(String apiKey) => Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 120),
      headers: {'Authorization': 'Bearer $apiKey'},
    ),
  );

  /// 去掉末尾的斜杠；路径自己拼接，不用 Dio 的 baseUrl，免得丢掉 `/v1` 这样的前缀。
  static String _normalize(String baseUrl) =>
      baseUrl.trim().replaceFirst(RegExp(r'/+$'), '');

  static LlmException _toLlmException(DioException e) {
    final status = e.response?.statusCode;
    final body = e.response?.data;
    // 兼容服务一般返回 {"error": {"message": "..."}}。
    final message = body is Map
        ? ((body['error'] is Map ? body['error']['message'] : body['error']) ??
                  body)
              .toString()
        : (body?.toString() ?? e.message ?? e.type.name);
    return LlmException(message, statusCode: status);
  }
}
