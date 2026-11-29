import 'package:andrent/core/storage/database.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase database;

  setUp(() => database = AppDatabase(NativeDatabase.memory()));
  tearDown(() => database.close());

  test('添加模型时跳过已有的，第一个加进来的模型成为默认模型', () async {
    final id = await database.saveProvider(
      name: ' DeepSeek ',
      baseUrl: 'https://api.deepseek.com',
    );

    await database.addModels(id, ['deepseek-flash', 'deepseek-pro']);
    await database.addModels(id, ['deepseek-flash', 'deepseek-chat']);

    final models = await database.watchModels(id).first;
    expect(models.map((m) => m.modelId), [
      'deepseek-chat',
      'deepseek-flash',
      'deepseek-pro',
    ]);
    final defaultModel = await database.defaultModel();
    expect(defaultModel?.model.modelId, 'deepseek-flash');
    expect(defaultModel?.provider.name, 'DeepSeek');
  });

  test('删除服务商会连带删除它的模型，默认模型随之失效', () async {
    final id = await database.saveProvider(
      name: 'DeepSeek',
      baseUrl: 'https://api.deepseek.com',
    );
    await database.addModels(id, ['deepseek-flash']);

    await database.deleteProvider(id);

    expect(await database.watchAllModels().first, isEmpty);
    expect(await database.defaultModel(), isNull);
  });

  test('可以改默认模型和看图能力', () async {
    final deepseek = await database.saveProvider(
      name: 'DeepSeek',
      baseUrl: 'https://api.deepseek.com',
    );
    final other = await database.saveProvider(
      name: 'OpenRouter',
      baseUrl: 'https://openrouter.ai/api/v1',
    );
    await database.addModels(deepseek, ['deepseek-flash']);
    await database.addModels(other, ['qwen-vl']);
    final qwen = (await database.watchModels(other).first).single;

    await database.setDefaultModel(qwen.id);
    await database.setVision(qwen.id, true);

    final defaultModel = await database.defaultModel();
    expect(defaultModel?.model.modelId, 'qwen-vl');
    expect(defaultModel?.model.vision, isTrue);
    expect(defaultModel?.provider.baseUrl, 'https://openrouter.ai/api/v1');
  });

  test('修改服务商不会新建一条', () async {
    final id = await database.saveProvider(
      name: 'DeepSeek',
      baseUrl: 'https://api.deepseek.com',
    );

    await database.saveProvider(
      id: id,
      name: 'DeepSeek 官方',
      baseUrl: 'https://api.deepseek.com/v1',
    );

    final providers = await database.watchProviders().first;
    expect(providers.single.name, 'DeepSeek 官方');
    expect(providers.single.baseUrl, 'https://api.deepseek.com/v1');
  });
}
