import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import 'chat_types.dart';

/// OpenAI 兼容协议的客户端（设计文档 8.3）。DeepSeek、通义、智谱、OpenRouter、
/// 局域网里的 Ollama 等都能用它。
class OpenAiCompatibleClient implements ChatModel {
  OpenAiCompatibleClient({
    required String baseUrl,
    required String apiKey,
    required this.model,
    this.vision = false,
    Dio? dio,
  }) : _baseUrl = _normalize(baseUrl),
       _dio = dio ?? _createDio(apiKey);

  final String _baseUrl;
  final Dio _dio;
  final String model;

  @override
  final bool vision;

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

  /// 不直接写成 async*：async* 的流被取消时，要等函数走到下一个 yield 才结束。
  /// 还在等响应头、或者服务端排队时只发 keep-alive，请求就会一直挂着，服务端也接着生成。
  /// 这里取消订阅（用户点停止）时立刻中断请求。
  @override
  Stream<ChatDelta> stream(
    List<ChatMessage> messages, {
    List<ToolSpec> tools = const [],
  }) {
    final cancelToken = CancelToken();
    final controller = StreamController<ChatDelta>();
    // 不用 addStream：addStream 进行中被取消时，要等源流结束才调 onCancel，
    // 而源流正等着请求被取消，就卡住了。
    late StreamSubscription<ChatDelta> source;
    controller
      ..onListen = () {
        source = _stream(messages, tools, cancelToken).listen(
          controller.add,
          onError: controller.addError,
          onDone: controller.close,
        );
      }
      ..onCancel = () {
        cancelToken.cancel();
        return source.cancel();
      };
    return controller.stream;
  }

  Stream<ChatDelta> _stream(
    List<ChatMessage> messages,
    List<ToolSpec> tools,
    CancelToken cancelToken,
  ) async* {
    try {
      final response = await _dio.post<ResponseBody>(
        '$_baseUrl/chat/completions',
        data: {
          ...buildChatRequest(model: model, messages: messages, tools: tools),
          'stream': true,
          'stream_options': {'include_usage': true},
        },
        options: Options(responseType: ResponseType.stream),
        cancelToken: cancelToken,
      );
      // 用 await for 而不是 yield*：这样流里的 DioException 也会被下面的 catch 接住。
      await for (final delta in parseChatStream(response.data!.stream)) {
        yield delta;
      }
    } on DioException catch (e) {
      // 用户点了停止，没人再听了。
      if (CancelToken.isCancel(e)) return;
      final body = e.response?.data;
      if (body is! ResponseBody) throw _toLlmException(e);
      // 流式请求出错时，错误响应体也是流，要先读出来。
      final text = await utf8.decodeStream(body.stream);
      Object? json;
      try {
        json = jsonDecode(text);
      } on FormatException {
        json = text; // 网关返回的 HTML 错误页之类
      }
      throw _toLlmException(e, json);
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

  static LlmException _toLlmException(DioException e, [Object? body]) {
    final status = e.response?.statusCode;
    body ??= e.response?.data;
    // 兼容服务一般返回 {"error": {"message": "..."}}。
    final message = body is Map
        ? ((body['error'] is Map ? body['error']['message'] : body['error']) ??
                  body)
              .toString()
        : (body?.toString() ?? e.message ?? e.type.name);
    return LlmException(message, statusCode: status);
  }
}
