import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/llm/model_catalog.dart';
import '../../core/storage/database.dart';

final _providersProvider = StreamProvider<List<ModelProvider>>(
  (ref) => ref.watch(databaseProvider).watchProviders(),
);

/// 设置页：默认模型和模型服务商。主题、语言在 M2 第三部分加。
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final providers = ref.watch(_providersProvider).value ?? const [];
    final defaultModel = ref.watch(defaultModelProvider).value;
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        children: [
          const _SectionTitle('默认模型'),
          ListTile(
            leading: const Icon(Icons.star_outline),
            title: Text(defaultModel?.model.modelId ?? '未选择'),
            subtitle: Text(defaultModel?.provider.name ?? '先添加服务商和模型'),
            onTap: () => _pickDefaultModel(context, ref),
          ),
          const _SectionTitle('模型服务商'),
          for (final provider in providers)
            ListTile(
              leading: const Icon(Icons.cloud_outlined),
              title: Text(provider.name),
              subtitle: Text(provider.baseUrl),
              onTap: () => context.push('/settings/provider/${provider.id}'),
            ),
          ListTile(
            leading: const Icon(Icons.add),
            title: const Text('添加服务商'),
            onTap: () => context.push('/settings/provider/new'),
          ),
        ],
      ),
    );
  }

  Future<void> _pickDefaultModel(BuildContext context, WidgetRef ref) async {
    final database = ref.read(databaseProvider);
    final models = await database.watchAllModels().first;
    final current = ref.read(defaultModelProvider).value?.model.id;
    if (!context.mounted) return;
    final picked = await showModalBottomSheet<int>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            if (models.isEmpty) const ListTile(title: Text('还没有模型，先添加服务商')),
            for (final m in models)
              ListTile(
                title: Text(m.model.modelId),
                subtitle: Text(m.provider.name),
                trailing: m.model.id == current
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.pop(context, m.model.id),
              ),
          ],
        ),
      ),
    );
    if (picked != null) await database.setDefaultModel(picked);
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Text(
      text,
      style: Theme.of(context).textTheme.labelLarge
          ?.copyWith(color: Theme.of(context).colorScheme.primary),
    ),
  );
}
