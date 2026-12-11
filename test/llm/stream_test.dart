import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:robobean/core/llm/chat_types.dart';
import 'package:robobean/core/llm/openai_compatible_client.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// 按给定的分块返回响应体，记下请求体。
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.chunks, {this.statusCode = 200});

  final List<List<int>> chunks;
  final int statusCode;
  Map<String, dynamic>? request;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    request = options.data as Map<String, dynamic>;
    return ResponseBody(
      Stream.fromIterable(chunks.map(Uint8List.fromList)),
      statusCode,
    );
  }

  @override
  void close({bool force = false}) {}
}

/// 一直不返回响应头，记下请求有没有被取消。
class _HangingAdapter implements HttpClientAdapter {
  final started = Completer<void>();
  final cancelled = Completer<void>();

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    started.complete();
    cancelFuture?.then((_) => cancelled.complete());
    return Completer<ResponseBody>().future;
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('解析 SSE：跳过注释和空行，[DONE] 之后的内容不再读', () async {
    final text = [
      ': keep-alive',
      '',
      'data: {"choices":[{"delta":{"reasoning_content":"想"}}]}',
      '',
      'data: {"choices":[{"delta":{"content":"你好"}}]}',
      'data: {"choices":[],"usage":{"prompt_tokens":5,"completion_tokens":2,"prompt_cache_hit_tokens":3}}',
      'data: [DONE]',
      'data: {"choices":[{"delta":{"content":"多余"}}]}',
    ].join('\r\n');
    // 把“你”的三个字节拆到两个分块里，检查 UTF-8 能跨分块解码。
    final bytes = utf8.encode(text);
    final split = text.indexOf('你') + 1;
    final deltas = await parseChatStream(
      Stream.fromIterable([bytes.sublist(0, split), bytes.sublist(split)]),
    ).toList();

    expect(deltas.map((d) => d.reasoning).join(), '想');
    expect(deltas.map((d) => d.content).join(), '你好');
    expect(deltas.last.usage?.promptTokens, 5);
    expect(deltas.last.usage?.cachedPromptTokens, 3);
  });

  test('工具调用按 index 把分片的参数拼起来，最后一次给出', () async {
    String part(String call) =>
        'data: {"choices":[{"delta":{"tool_calls":[$call]}}]}';
    final deltas = await parseChatStream(
      Stream.value(
        utf8.encode(
          [
            part('{"index":0,"id":"a","function":{"name":"f","arguments":""}}'),
            part(r'{"index":0,"function":{"arguments":"{\"x\":"}}'),
            part(r'{"index":0,"function":{"arguments":"1}"}}'),
            part(
              '{"index":1,"id":"b","function":{"name":"g","arguments":"{}"}}',
            ),
            'data: [DONE]',
          ].join('\n'),
        ),
      ),
    ).toList();

    expect(deltas.take(4).expand((d) => d.toolCalls), isEmpty);
    expect(
      deltas.last.toolCalls.map((c) => '${c.id} ${c.name} ${c.arguments}'),
      ['a f {"x":1}', 'b g {}'],
    );
  });

  test('没读到 [DONE] 连接就关了，已收到的内容照常给出，最后报连接中断', () async {
    final deltas = <ChatDelta>[];
    final stream = parseChatStream(
      Stream.value(
        utf8.encode('data: {"choices":[{"delta":{"content":"半截"}}]}\n'),
      ),
    );
    await expectLater(
      stream.forEach(deltas.add),
      throwsA(
        isA<LlmException>().having((e) => e.message, 'message', '连接中断，回复不完整'),
      ),
    );
    expect(deltas.single.content, '半截');
  });

  test('流中途的 error 事件抛出 LlmException', () {
    final stream = parseChatStream(
      Stream.value(utf8.encode('data: {"error":{"message":"额度不足"}}\n')),
    );
    expect(
      stream.toList(),
      throwsA(isA<LlmException>().having((e) => e.message, 'message', '额度不足')),
    );
  });

  test('流式请求带 stream 参数；出错时读出流式响应体里的错误信息', () async {
    final ok = _FakeAdapter([
      utf8.encode('data: {"choices":[{"delta":{"content":"好"}}]}\n'),
      utf8.encode('data: [DONE]\n'),
    ]);
    final client = OpenAiCompatibleClient(
      baseUrl: 'https://example.com/v1/',
      apiKey: 'k',
      model: 'm',
      dio: Dio()..httpClientAdapter = ok,
    );
    final deltas = await client.stream(const [UserMessage('hi')]).toList();
    expect(deltas.single.content, '好');
    expect(ok.request?['stream'], isTrue);
    expect(ok.request?['stream_options'], {'include_usage': true});

    final failing = OpenAiCompatibleClient(
      baseUrl: 'https://example.com/v1',
      apiKey: 'k',
      model: 'm',
      dio: Dio()
        ..httpClientAdapter = _FakeAdapter([
          utf8.encode('{"error":{"message":"Insufficient Balance"}}'),
        ], statusCode: 402),
    );
    await expectLater(
      failing.stream(const [UserMessage('hi')]).toList(),
      throwsA(
        isA<LlmException>()
            .having((e) => e.statusCode, 'statusCode', 402)
            .having((e) => e.message, 'message', 'Insufficient Balance'),
      ),
    );
  });

  test('还没收到响应头时取消订阅，请求立刻中断', () async {
    final adapter = _HangingAdapter();
    final client = OpenAiCompatibleClient(
      baseUrl: 'https://example.com',
      apiKey: 'k',
      model: 'm',
      dio: Dio()..httpClientAdapter = adapter,
    );
    final subscription = client.stream(const [UserMessage('hi')]).listen(null);
    await adapter.started.future;

    await subscription.cancel();

    await adapter.cancelled.future.timeout(const Duration(seconds: 1));
  });
}
