import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../storage/database.dart';
import 'chat_types.dart';
import 'openai_compatible_client.dart';

/// 把数据库里的服务商和模型，加上加密存储里的 API Key，组装成能直接用的模型客户端。
/// API Key 存在 flutter_secure_storage（Android Keystore 加密），不进数据库。
class ModelCatalog {
  ModelCatalog(this._db);

  static const _storage = FlutterSecureStorage();

  final AppDatabase _db;

  Future<String> apiKey(int providerId) async =>
      await _storage.read(key: _keyName(providerId)) ?? '';

  Future<void> setApiKey(int providerId, String apiKey) =>
      _storage.write(key: _keyName(providerId), value: apiKey.trim());

  /// 删除服务商和它的模型，连同 API Key。
  Future<void> deleteProvider(int providerId) async {
    await _db.deleteProvider(providerId);
    await _storage.delete(key: _keyName(providerId));
  }

  Future<ChatModel> chatModel(ResolvedModel resolved) async =>
      OpenAiCompatibleClient(
        baseUrl: resolved.provider.baseUrl,
        apiKey: await apiKey(resolved.provider.id),
        model: resolved.model.modelId,
        vision: resolved.model.vision,
      );

  /// 默认模型。没有时抛出异常，说明会直接显示给用户。
  Future<ResolvedModel> defaultModel() async =>
      await _db.defaultModel() ??
      (throw const LlmException('还没有默认模型，先到设置里添加服务商和模型'));

  static String _keyName(int providerId) => 'provider.$providerId.apiKey';
}

final modelCatalogProvider = Provider<ModelCatalog>(
  (ref) => ModelCatalog(ref.watch(databaseProvider)),
);

final defaultModelProvider = StreamProvider<ResolvedModel?>(
  (ref) => ref.watch(databaseProvider).watchDefaultModel(),
);
