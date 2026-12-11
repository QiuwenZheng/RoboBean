import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:robobean/core/update/updater.dart';

/// [down] 里的主机返回 503，[noApk] 里的主机没有安装包，返回 404。
class _FakeServers implements HttpClientAdapter {
  _FakeServers({this.down = const {}, this.noApk = const {}});

  final Set<String> down;
  final Set<String> noApk;
  final requested = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final host = options.uri.host;
    requested.add(host);
    if (down.contains(host)) return ResponseBody.fromString('', 503);
    if (options.path.endsWith('.apk')) {
      if (noApk.contains(host)) return ResponseBody.fromString('', 404);
      return ResponseBody.fromString('${options.uri}', 200);
    }
    return ResponseBody.fromString(
      jsonEncode({'tag_name': 'v0.2.0', 'body': '更新内容'}),
      200,
      headers: {
        'content-type': ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  (Updater, _FakeServers) updater({
    required bool china,
    Set<String> down = const {},
    Set<String> noApk = const {},
  }) {
    final servers = _FakeServers(down: down, noApk: noApk);
    return (Updater(Dio()..httpClientAdapter = servers, china: china), servers);
  }

  test('版本号按数字逐段比较', () {
    expect(isNewer('0.2.0', '0.1.9'), isTrue);
    expect(isNewer('0.10.0', '0.9.0'), isTrue);
    expect(isNewer('1.0.0', '0.9.9'), isTrue);
    expect(isNewer('0.1.0', '0.1.0'), isFalse);
    expect(isNewer('0.1.9', '0.2.0'), isFalse);
  });

  test('中国地区先用 Gitee，其他地区先用 GitHub', () async {
    final (gitee, giteeServers) = updater(china: true);
    expect(await gitee.latest(), (version: '0.2.0', notes: '更新内容'));
    expect(giteeServers.requested, ['gitee.com']);

    final (github, githubServers) = updater(china: false);
    await github.latest();
    expect(githubServers.requested, ['api.github.com']);
  });

  test('查版本时连不上就换另一个', () async {
    final (gitee, servers) = updater(china: true, down: {'gitee.com'});
    expect((await gitee.latest()).version, '0.2.0');
    expect(servers.requested, ['gitee.com', 'api.github.com']);
  });

  test('下载的总是指定的版本，缺安装包时从另一个源下载同一个版本', () async {
    final directory = Directory.systemTemp.createTempSync('robobean');
    addTearDown(() => directory.deleteSync(recursive: true));
    final path = '${directory.path}/update/robobean.apk';

    final (gitee, _) = updater(china: true);
    await gitee.download('0.1.5', path, (_, _) {});
    expect(
      File(path).readAsStringSync(),
      'https://gitee.com/theSHU41/roboBean/releases/download/v0.1.5/robobean-0.1.5.apk',
    );

    final (incomplete, _) = updater(china: true, noApk: {'gitee.com'});
    await incomplete.download('0.1.5', path, (_, _) {});
    expect(
      File(path).readAsStringSync(),
      'https://github.com/QiuwenZheng/RoboBean/releases/download/v0.1.5/robobean-0.1.5.apk',
    );
  });

  test('两边都连不上时报错', () {
    final (gitee, _) = updater(
      china: true,
      down: {'gitee.com', 'api.github.com'},
    );
    expect(gitee.latest(), throwsA(isA<DioException>()));
  });
}
