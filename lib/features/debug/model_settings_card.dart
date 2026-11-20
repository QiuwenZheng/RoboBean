import 'package:flutter/material.dart';

import '../../core/llm/model_settings.dart';
import '../../core/llm/openai_compatible_client.dart';

/// 调试页上的模型配置：Base URL、API Key、模型 ID，可以从服务商拉取模型列表来选。
class ModelSettingsCard extends StatefulWidget {
  const ModelSettingsCard({super.key, required this.store});

  final ModelSettingsStore store;

  @override
  State<ModelSettingsCard> createState() => _ModelSettingsCardState();
}

class _ModelSettingsCardState extends State<ModelSettingsCard> {
  final _baseUrl = TextEditingController(text: ModelSettings.defaultBaseUrl);
  final _apiKey = TextEditingController();
  final _model = TextEditingController();
  var _obscureKey = true;
  var _busy = false;
  List<String>? _models;
  String? _message;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _baseUrl.dispose();
    _apiKey.dispose();
    _model.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final settings = await widget.store.load();
      if (!mounted) return;
      setState(() {
        _baseUrl.text = settings.baseUrl;
        _apiKey.text = settings.apiKey;
        _model.text = settings.model;
      });
    } on Exception {
      // 组件测试里没有 flutter_secure_storage 插件，保持默认值即可。
    }
  }

  Future<void> _save() async {
    try {
      await widget.store.save(
        ModelSettings(
          baseUrl: _baseUrl.text,
          apiKey: _apiKey.text,
          model: _model.text,
        ),
      );
      _show('已保存');
    } on Exception catch (e) {
      _show('保存失败：$e');
    }
  }

  Future<void> _fetchModels() async {
    setState(() => _busy = true);
    try {
      final models = await OpenAiCompatibleClient.listModels(
        baseUrl: _baseUrl.text,
        apiKey: _apiKey.text,
      );
      if (!mounted) return;
      setState(() => _models = models);
      _show(models.isEmpty ? '服务商没有返回任何模型' : '共 ${models.length} 个模型，点一个选中');
    } on Exception catch (e) {
      _show('获取失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _show(String message) {
    if (mounted) setState(() => _message = message);
  }

  @override
  Widget build(BuildContext context) {
    final models = _models;
    final message = _message;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('模型', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            TextField(
              controller: _baseUrl,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'Base URL',
                helperText: 'OpenAI 兼容地址，例如 https://api.deepseek.com',
              ),
            ),
            TextField(
              controller: _apiKey,
              obscureText: _obscureKey,
              decoration: InputDecoration(
                labelText: 'API Key',
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscureKey ? Icons.visibility : Icons.visibility_off,
                  ),
                  onPressed: () => setState(() => _obscureKey = !_obscureKey),
                ),
              ),
            ),
            TextField(
              controller: _model,
              decoration: const InputDecoration(labelText: '模型 ID'),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: _busy ? null : _fetchModels,
                  child: const Text('获取模型列表'),
                ),
                FilledButton(onPressed: _save, child: const Text('保存')),
              ],
            ),
            if (models != null && models.isNotEmpty)
              Wrap(
                spacing: 8,
                children: [
                  for (final id in models)
                    ChoiceChip(
                      label: Text(id),
                      selected: _model.text == id,
                      onSelected: (_) => setState(() => _model.text = id),
                    ),
                ],
              ),
            if (message != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  message,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
