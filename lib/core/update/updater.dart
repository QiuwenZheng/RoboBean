import 'dart:ui' show PlatformDispatcher;

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../platform/automation.dart';
import '../storage/database.dart';

/// 一个发布出来的版本。
typedef Release = ({String version, String notes});

/// 一个下载源：查最新版本的接口，和安装包所在的目录。
typedef _Source = ({String latest, String files});

/// 查新版本、下载安装包。Gitee 和 GitHub 发布同样的安装包，接口返回的字段也一样（设计文档第 17 节）。
class Updater {
  Updater(this._dio, {required bool china})
    : _sources = china ? const [_gitee, _github] : const [_github, _gitee];

  static const _gitee = (
    latest: 'https://gitee.com/api/v5/repos/theSHU41/roboBean/releases/latest',
    files: 'https://gitee.com/theSHU41/roboBean/releases/download',
  );
  static const _github = (
    latest: 'https://api.github.com/repos/QiuwenZheng/RoboBean/releases/latest',
    files: 'https://github.com/QiuwenZheng/RoboBean/releases/download',
  );

  final Dio _dio;
  final List<_Source> _sources;

  Future<Release> latest() => _tryEach((source) async {
    final response = await _dio.get<Map<String, dynamic>>(source.latest);
    final {'tag_name': String tag, 'body': String notes} = response.data!;
    return (version: tag.substring(1), notes: notes); // 去掉 v0.1.0 开头的 v
  });

  /// 下载 [version] 的安装包到 [path]。地址按版本号拼（文件名由 release.yml 决定），
  /// 换到另一个源时下载的也是这个版本；哪边缺这个文件就返回 404，同样会换。
  Future<void> download(
    String version,
    String path,
    void Function(int received, int total) onProgress,
  ) => _tryEach(
    (source) => _dio.download(
      '${source.files}/v$version/robobean-$version.apk',
      path,
      onReceiveProgress: onProgress,
    ),
  );

  /// 先用离得近的，不行再换另一个。
  Future<T> _tryEach<T>(Future<T> Function(_Source source) run) async {
    try {
      return await run(_sources.first);
    } on DioException {
      return run(_sources.last);
    }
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

/// [version] 的下载进度和结果：值是下载好的安装包路径，还没下载时是 null。
class UpdateDownload extends Notifier<AsyncValue<String?>> {
  UpdateDownload(this.version);

  final String version;

  @override
  AsyncValue<String?> build() => const AsyncData(null);

  Future<void> start() async {
    state = const AsyncLoading(progress: 0);
    state = await AsyncValue.guard(() async {
      final cache = await getTemporaryDirectory();
      final path = '${cache.path}/robobean.apk';
      await ref
          .read(updaterProvider)
          .download(
            version,
            path,
            (received, total) =>
                state = AsyncLoading(progress: received / total),
          );
      return path;
    });
  }
}

final updateDownloadProvider =
    NotifierProvider.family<UpdateDownload, AsyncValue<String?>, String>(
      UpdateDownload.new,
    );
