import 'dart:convert';
import 'dart:typed_data';

import 'package:robobean/core/llm/chat_types.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('请求体带上 OpenAI 格式的工具定义；只有提供工具时才发 tool_choice', () {
    const tool = ToolSpec(
      name: 'tap',
      description: '点击',
      parameters: {'type': 'object', 'properties': {}},
    );

    final withTools = buildChatRequest(
      model: 'm',
      messages: const [SystemMessage('s'), UserMessage('u')],
      tools: const [tool],
      toolChoice: 'required',
    );
    expect(withTools['messages'], [
      {'role': 'system', 'content': 's'},
      {'role': 'user', 'content': 'u'},
    ]);
    expect(withTools['tools'], [
      {
        'type': 'function',
        'function': {
          'name': 'tap',
          'description': '点击',
          'parameters': {'type': 'object', 'properties': {}},
        },
      },
    ]);
    expect(withTools['tool_choice'], 'required');

    final withoutTools = buildChatRequest(
      model: 'm',
      messages: const [UserMessage('u')],
      toolChoice: 'required',
    );
    expect(withoutTools.containsKey('tools'), isFalse);
    expect(withoutTools.containsKey('tool_choice'), isFalse);
  });

  test('带图片的用户消息拆成文字和 base64 图片两段；没有图片时仍是纯文本', () {
    final withImage = UserMessage(
      '看图',
      images: [
        Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]), // PNG 文件头
      ],
    ).toJson();
    expect(withImage['content'], [
      {'type': 'text', 'text': '看图'},
      {
        'type': 'image_url',
        'image_url': {'url': 'data:image/png;base64,iVBORw=='},
      },
    ]);
    expect(const UserMessage('u').toJson(), {'role': 'user', 'content': 'u'});
  });

  test('按文件头写图片类型，认不出按 JPEG；只发图片时不带空的文字段', () {
    final photo = UserMessage(
      '',
      images: [
        Uint8List.fromList([0xFF, 0xD8, 0xFF]), // JPEG 文件头
      ],
    ).toJson();
    expect(photo['content'], [
      {
        'type': 'image_url',
        'image_url': {'url': 'data:image/jpeg;base64,/9j/'},
      },
    ]);
    final webp = Uint8List.fromList([
      ...ascii.encode('RIFF'),
      0, 0, 0, 0, // 文件长度
      ...ascii.encode('WEBP'),
    ]);
    expect(imageMimeType(webp), 'image/webp');
    expect(
      imageMimeType(Uint8List.fromList(ascii.encode('GIF89a'))),
      'image/gif',
    );
  });

  test('解析工具调用、思考内容和 DeepSeek 的缓存命中字段', () {
    final response = parseChatResponse({
      'choices': [
        {
          'finish_reason': 'tool_calls',
          'message': {
            'role': 'assistant',
            'content': null,
            'reasoning_content': '先打开设置',
            'tool_calls': [
              {
                'id': 'call_1',
                'type': 'function',
                'function': {'name': 'open_app', 'arguments': '{"app":"设置"}'},
              },
            ],
          },
        },
      ],
      'usage': {
        'prompt_tokens': 1200,
        'completion_tokens': 30,
        'prompt_cache_hit_tokens': 1024,
      },
    });

    final call = response.message.toolCalls.single;
    expect(call.name, 'open_app');
    expect(call.decodeArguments(), {'app': '设置'});
    expect(response.message.reasoning, '先打开设置');
    expect(response.finishReason, 'tool_calls');
    expect(response.usage.promptTokens, 1200);
    expect(response.usage.cachedPromptTokens, 1024);
  });

  test('也认 OpenAI 的 prompt_tokens_details.cached_tokens', () {
    final response = parseChatResponse({
      'choices': [
        {
          'message': {'content': '你好'},
        },
      ],
      'usage': {
        'prompt_tokens': 10,
        'completion_tokens': 2,
        'prompt_tokens_details': {'cached_tokens': 8},
      },
    });

    expect(response.message.content, '你好');
    expect(response.message.toolCalls, isEmpty);
    expect(response.usage.cachedPromptTokens, 8);
  });

  test('参数不是 JSON 对象时抛出 FormatException', () {
    expect(
      () => const ToolCall(
        id: 'c',
        name: 'tap',
        arguments: '[1]',
      ).decodeArguments(),
      throwsFormatException,
    );
    expect(
      () => const ToolCall(
        id: 'c',
        name: 'tap',
        arguments: '{oops',
      ).decodeArguments(),
      throwsFormatException,
    );
    expect(
      const ToolCall(id: 'c', name: 'back', arguments: '').decodeArguments(),
      isEmpty,
    );
  });
}
