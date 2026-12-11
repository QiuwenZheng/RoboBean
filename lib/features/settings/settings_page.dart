import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/appearance.dart';
import '../../core/llm/model_catalog.dart';
import '../../core/storage/database.dart';
import '../../core/update/updater.dart';
import '../../l10n/app_localizations.dart';

final _providersProvider = StreamProvider<List<ModelProvider>>(
  (ref) => ref.watch(databaseProvider).watchProviders(),
);

/// 设置页：默认模型、模型服务商、手机操作、外观（主题和语言）。
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final database = ref.read(databaseProvider);
    final providers = ref.watch(_providersProvider).value ?? const [];
    final defaultModel = ref.watch(defaultModelProvider).value;
    final themeMode = ref.watch(themeModeProvider).value ?? ThemeMode.system;
    final language = ref.watch(localeProvider).value?.languageCode;
    return Scaffold(
      appBar: AppBar(title: Text(l.settings)),
      body: ListView(
        children: [
          _SectionTitle(l.defaultModel),
          ListTile(
            leading: const Icon(Icons.star_outline),
            title: Text(defaultModel?.model.modelId ?? l.notSelected),
            subtitle: Text(
              defaultModel?.provider.name ?? l.addProviderAndModelFirst,
            ),
            onTap: () => _pickDefaultModel(context, ref),
          ),
          _SectionTitle(l.modelProviders),
          for (final provider in providers)
            ListTile(
              leading: const Icon(Icons.cloud_outlined),
              title: Text(provider.name),
              subtitle: Text(provider.baseUrl),
              onTap: () => context.push('/settings/provider/${provider.id}'),
            ),
          ListTile(
            leading: const Icon(Icons.add),
            title: Text(l.addProvider),
            onTap: () => context.push('/settings/provider/new'),
          ),
          _SectionTitle(l.phoneControl),
          ListTile(
            leading: const Icon(Icons.smartphone),
            title: Text(l.phoneControlSetup),
            onTap: () => context.push('/settings/phone'),
          ),
          _SectionTitle(l.appearance),
          ListTile(
            title: Text(l.theme),
            subtitle: SegmentedButton<ThemeMode>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: ThemeMode.system,
                  label: Text(l.followSystem),
                ),
                ButtonSegment(
                  value: ThemeMode.light,
                  label: Text(l.themeLight),
                ),
                ButtonSegment(value: ThemeMode.dark, label: Text(l.themeDark)),
              ],
              selected: {themeMode},
              onSelectionChanged: (selected) =>
                  setThemeMode(database, selected.single),
            ),
          ),
          ListTile(
            title: Text(l.language),
            // 语言名用它自己的文字写，不跟着界面语言翻译：看不懂当前语言的人也认得出自己的语言。
            subtitle: SegmentedButton<String?>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: null, label: Text(l.followSystem)),
                const ButtonSegment(value: 'zh', label: Text('中文')),
                const ButtonSegment(value: 'en', label: Text('English')),
              ],
              selected: {language},
              onSelectionChanged: (selected) => setLocale(
                database,
                selected.single == null ? null : Locale(selected.single!),
              ),
            ),
          ),
          _SectionTitle(l.about),
          ListTile(
            leading: const Icon(Icons.system_update_outlined),
            title: Text(l.checkForUpdates),
            subtitle: Text(
              l.currentVersion(ref.watch(appVersionProvider).value ?? ''),
            ),
            onTap: () {
              ref.invalidate(newReleaseProvider);
              context.push('/settings/update');
            },
          ),
        ],
      ),
    );
  }

  Future<void> _pickDefaultModel(BuildContext context, WidgetRef ref) async {
    final l = AppLocalizations.of(context);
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
            if (models.isEmpty)
              ListTile(title: Text(l.noModelsAddProviderFirst)),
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
