import 'dart:ui' show PlatformDispatcher;

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../platform/automation.dart';
import '../storage/database.dart';

/// 一个发布出来的版本。
typedef Release = ({String version, String notes, String apkUrl});

/// 查新版本、下载安装包。Gitee 和 GitHub 发布同样的安装包，接口返回的字段也一样（设计文档第 17 节）。
class Updater {
  Updater(this._dio, {required bool china})
    : _urls = china ? const [_gitee, _github] : const [_github, _gitee];

  static const _gitee =
      'https://gitee.com/api/v5/repos/theSHU41/roboBean/releases/latest';
  static const _github =
      'https://api.github.com/repos/QiuwenZheng/RoboBean/releases/latest';

  final Dio _dio;
  final List<String> _urls;

  Future<Release> latest() => _tryEach(_fetch);

  /// 下载最新版本的安装包到 [path]。
  Future<void> download(
    String path,
    void Function(int received, int total) onProgress,
  ) => _tryEach((url) async {
    final release = await _fetch(url);
    await _dio.download(release.apkUrl, path, onReceiveProgress: onProgress);
  });

  /// 先用离得近的，连不上再换另一个。
  Future<T> _tryEach<T>(Future<T> Function(String url) run) async {
    try {
      return await run(_urls.first);
    } on DioException {
      return run(_urls.last);
    }
  }

  Future<Release> _fetch(String url) async {
    final response = await _dio.get<Map<String, dynamic>>(url);
    final {
      'tag_name': String tag,
      'body': String notes,
      'assets': List<dynamic> assets,
    } = response.data!;
    final apk = assets.firstWhere(
      (asset) => (asset['name'] as String).endsWith('.apk'),
    );
    return (
      version: tag.substring(1), // 去掉 v0.1.0 开头的 v
      notes: notes,
      apkUrl: apk['browser_download_url'] as String,
    );
  }
}

/// [version] 是否比 [current] 新。按数字逐段比，0.10.0 比 0.9.0 新。
bool isNewer(String version, String current) {
  final a = version.split('.').map(int.parse).toList();
  final b = current.split('.').map(int.parse).toList();
  for (var i = 0; i < 3; i++) {
    if (a[i] != b[i]) return a[i] > b[i];
  }
  return false;
}

final updaterProvider = Provider<Updater>(
  (ref) => Updater(
    Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 30),
      ),
    ),
    // 看系统设置里的地区，不查 IP：不用多连一个服务器，判断错了也能换另一个。
    china: PlatformDispatcher.instance.locale.countryCode == 'CN',
  ),
);

final appVersionProvider = FutureProvider<String>(
  (ref) => ref.watch(automationProvider).host.appVersion(),
);

/// 比当前新的版本；null 表示已经是最新。
final newReleaseProvider = FutureProvider<Release?>((ref) async {
  final current = await ref.watch(appVersionProvider.future);
  final release = await ref.watch(updaterProvider).latest();
  return isNewer(release.version, current) ? release : null;
}, retry: (_, _) => null);

/// 聊天页上的更新提示：每天只查一次，没查成功的不算。
final updatePromptProvider = FutureProvider<Release?>((ref) async {
  const key = 'updateCheckedOn';
  final database = ref.watch(databaseProvider);
  final today = DateTime.now().toIso8601String().substring(0, 10);
  if (await database.readSetting(key) == today) return null;
  final release = await ref.watch(newReleaseProvider.future);
  await database.setSetting(key, today);
  return release;
}, retry: (_, _) => null);

/// 下载进度和结果：值是下载好的安装包路径，还没下载时是 null。
class UpdateDownload extends Notifier<AsyncValue<String?>> {
  @override
  AsyncValue<String?> build() => const AsyncData(null);

  Future<void> start() async {
    state = const AsyncLoading(progress: 0);
    state = await AsyncValue.guard(() async {
      final cache = await getTemporaryDirectory();
      // 只有 update 目录对系统安装器开放（res/xml/update_paths.xml）。
      final path = '${cache.path}/update/robobean.apk';
      await ref
          .read(updaterProvider)
          .download(
            path,
            (received, total) =>
                state = AsyncLoading(progress: received / total),
          );
      return path;
    });
  }
}

final updateDownloadProvider =
    NotifierProvider<UpdateDownload, AsyncValue<String?>>(UpdateDownload.new);
