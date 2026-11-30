import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/llm/model_catalog.dart';
import '../../core/llm/openai_compatible_client.dart';
import '../../core/storage/database.dart';
import '../../l10n/app_localizations.dart';

final _modelsProvider = StreamProvider.family<List<ProviderModel>, int>(
  (ref, providerId) => ref.watch(databaseProvider).watchModels(providerId),
);

/// 新建或编辑一个服务商：名称、Base URL、API Key，以及选用它的哪些模型。
class ProviderPage extends ConsumerStatefulWidget {
  const ProviderPage({super.key, this.providerId});

  /// 为空时新建。
  final int? providerId;

  @override
  ConsumerState<ProviderPage> createState() => _ProviderPageState();
}

class _ProviderPageState extends ConsumerState<ProviderPage> {
  final _name = TextEditingController();
  final _baseUrl = TextEditingController();
  final _apiKey = TextEditingController();
  late int? _id = widget.providerId;
  var _obscureKey = true;
  var _busy = false;

  AppDatabase get _database => ref.read(databaseProvider);
  AppLocalizations get _l => AppLocalizations.of(context);
  ModelCatalog get _catalog => ref.read(modelCatalogProvider);

  @override
  void initState() {
    super.initState();
    final id = _id;
    if (id != null) _load(id);
  }

  @override
  void dispose() {
    _name.dispose();
    _baseUrl.dispose();
    _apiKey.dispose();
    super.dispose();
  }

  Future<void> _load(int id) async {
    final provider = await _database.getProvider(id);
    final apiKey = await _catalog.apiKey(id);
    if (!mounted || provider == null) return;
    setState(() {
      _name.text = provider.name;
      _baseUrl.text = provider.baseUrl;
      _apiKey.text = apiKey;
    });
  }

  /// 保存，返回服务商 id；名称或地址没填时返回 null。
  Future<int?> _save() async {
    if (_name.text.trim().isEmpty || _baseUrl.text.trim().isEmpty) {
      _show(_l.nameAndBaseUrlRequired);
      return null;
    }
    final id = await _database.saveProvider(
      id: _id,
      name: _name.text,
      baseUrl: _baseUrl.text,
    );
    await _catalog.setApiKey(id, _apiKey.text);
    if (mounted) setState(() => _id = id);
    return id;
  }

  /// 拉取服务商的模型列表，勾选要用的加进来。
  Future<void> _addModels() async {
    final id = await _save();
    if (id == null) return;
    setState(() => _busy = true);
    final List<String> remote;
    try {
      remote = await OpenAiCompatibleClient.listModels(
        baseUrl: _baseUrl.text,
        apiKey: _apiKey.text,
      );
    } on Exception catch (e) {
      _show(_l.fetchModelsFailed('$e'));
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    final added = {
      for (final m in await _database.watchModels(id).first) m.modelId,
    };
    final candidates = remote.where((m) => !added.contains(m)).toList();
    if (!mounted) return;
    if (candidates.isEmpty) {
      _show(_l.allModelsAdded);
      return;
    }
    final picked = await showDialog<List<String>>(
      context: context,
      builder: (context) => _PickModelsDialog(candidates),
    );
    if (picked != null && picked.isNotEmpty) {
      await _database.addModels(id, picked);
    }
  }

  Future<void> _delete() async {
    final id = _id;
    if (id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_l.deleteProviderTitle(_name.text)),
        content: Text(_l.deleteProviderBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(_l.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(_l.delete),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _catalog.deleteProvider(id);
    if (mounted) Navigator.pop(context);
  }

  void _show(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final id = _id;
    final models = id == null ? null : ref.watch(_modelsProvider(id)).value;
    return Scaffold(
      appBar: AppBar(
        title: Text(id == null ? _l.addProvider : _l.provider),
        actions: [
          if (id != null)
            IconButton(
              tooltip: _l.delete,
              icon: const Icon(Icons.delete_outline),
              onPressed: _delete,
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _name,
            decoration: InputDecoration(
              labelText: _l.providerName,
              hintText: _l.providerNameHint,
            ),
          ),
          TextField(
            controller: _baseUrl,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(
              labelText: 'Base URL',
              hintText: 'https://api.deepseek.com',
              helperText: _l.baseUrlHelper,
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
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(
              onPressed: () async {
                if (await _save() != null) _show(_l.saved);
              },
              child: Text(_l.save),
            ),
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Text(_l.models, style: Theme.of(context).textTheme.titleMedium),
              const Spacer(),
              TextButton.icon(
                onPressed: _busy ? null : _addModels,
                icon: const Icon(Icons.add),
                label: Text(_l.addModelsFromProvider),
              ),
            ],
          ),
          if (models == null || models.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(_l.noModels),
            ),
          for (final model in models ?? const <ProviderModel>[])
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(model.modelId),
              subtitle: Text(model.vision ? _l.canSeeImages : _l.textOnly),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Switch(
                    value: model.vision,
                    onChanged: (vision) =>
                        _database.setVision(model.id, vision),
                  ),
                  IconButton(
                    tooltip: _l.removeModel,
                    icon: const Icon(Icons.close),
                    onPressed: () => _database.deleteModel(model.id),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _PickModelsDialog extends StatefulWidget {
  const _PickModelsDialog(this.candidates);

  final List<String> candidates;

  @override
  State<_PickModelsDialog> createState() => _PickModelsDialogState();
}

class _PickModelsDialogState extends State<_PickModelsDialog> {
  final _picked = <String>{};

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(AppLocalizations.of(context).chooseModels),
    content: SizedBox(
      width: double.maxFinite,
      child: ListView(
        shrinkWrap: true,
        children: [
          for (final id in widget.candidates)
            CheckboxListTile(
              value: _picked.contains(id),
              title: Text(id),
              onChanged: (checked) => setState(
                () => checked == true ? _picked.add(id) : _picked.remove(id),
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(AppLocalizations.of(context).cancel),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context, _picked.toList()),
        child: Text(AppLocalizations.of(context).add),
      ),
    ],
  );
}
