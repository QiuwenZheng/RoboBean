import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gpt_markdown/gpt_markdown.dart';

import '../../core/platform/automation.dart';
import '../../core/update/updater.dart';
import '../../l10n/app_localizations.dart';

/// 检查更新：显示新版本的更新内容，下载后由用户点安装。
class UpdatePage extends ConsumerWidget {
  const UpdatePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l.checkForUpdates)),
      body: switch (ref.watch(newReleaseProvider)) {
        AsyncValue(isLoading: true) => const Center(
          child: CircularProgressIndicator(),
        ),
        AsyncData(:final value?) => _NewRelease(value),
        AsyncData() => Center(child: Text(l.upToDate)),
        _ => Center(child: Text(l.updateFailed)),
      },
    );
  }
}

class _NewRelease extends ConsumerWidget {
  const _NewRelease(this.release);

  final Release release;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final provider = updateDownloadProvider(release.version);
    final download = ref.watch(provider);
    final path = download.value;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          l.newVersion(release.version),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        GptMarkdown(release.notes),
        const SizedBox(height: 24),
        if (download.isLoading)
          LinearProgressIndicator(value: download.progress?.toDouble())
        else ...[
          if (download.hasError) Text(l.updateFailed),
          FilledButton(
            onPressed: path == null
                ? ref.read(provider.notifier).start
                : () => ref.read(automationProvider).host.installApk(path),
            child: Text(path == null ? l.download : l.install),
          ),
        ],
      ],
    );
  }
}
