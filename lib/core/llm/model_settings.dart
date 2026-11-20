import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 调用模型需要的三项配置。M2 会换成数据库里的服务商和模型表。
class ModelSettings {
  const ModelSettings({
    this.baseUrl = defaultBaseUrl,
    this.apiKey = '',
    this.model = '',
  });

  static const defaultBaseUrl = 'https://api.deepseek.com';

  final String baseUrl;
  final String apiKey;
  final String model;

  bool get isComplete =>
      baseUrl.trim().isNotEmpty &&
      apiKey.trim().isNotEmpty &&
      model.trim().isNotEmpty;
}

/// 用 flutter_secure_storage（Android Keystore 加密）保存模型配置，API Key 不落明文。
class ModelSettingsStore {
  ModelSettingsStore([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  static const _baseUrlKey = 'llm.baseUrl';
  static const _apiKeyKey = 'llm.apiKey';
  static const _modelKey = 'llm.model';

  Future<ModelSettings> load() async => ModelSettings(
    baseUrl:
        await _storage.read(key: _baseUrlKey) ?? ModelSettings.defaultBaseUrl,
    apiKey: await _storage.read(key: _apiKeyKey) ?? '',
    model: await _storage.read(key: _modelKey) ?? '',
  );

  Future<void> save(ModelSettings settings) async {
    await _storage.write(key: _baseUrlKey, value: settings.baseUrl.trim());
    await _storage.write(key: _apiKeyKey, value: settings.apiKey.trim());
    await _storage.write(key: _modelKey, value: settings.model.trim());
  }
}

final modelSettingsStoreProvider = Provider<ModelSettingsStore>(
  (ref) => ModelSettingsStore(),
);
