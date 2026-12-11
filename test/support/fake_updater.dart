import 'dart:async';

import 'package:robobean/core/update/updater.dart';

/// 不联网的更新源。下载要等测试完成 [downloading] 才结束。
class FakeUpdater implements Updater {
  FakeUpdater(this.version);

  final String version;
  final downloading = Completer<void>();

  @override
  Future<Release> latest() async => (version: version, notes: '- 更新内容');

  @override
  Future<void> download(
    String version,
    String path,
    void Function(int received, int total) onProgress,
  ) {
    onProgress(1, 4);
    return downloading.future;
  }
}
