import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:robobean/core/update/updater.dart';

/// 按主机名决定能不能连上：[down] 里的返回 503。
class _FakeServers implements HttpClientAdapter {
  _FakeServers({this.down = const {}});

  final Set<String> down;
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
      return ResponseBody.fromString('apk from $host', 200);
    }
    return ResponseBody.fromString(
      jsonEncode({
        'tag_name': 'v0.2.0',
        'body': '更新内容',
        'assets': [
          {'name': 'v0.2.0.zip', 'browser_download_url': 'https://$host/a.zip'},
          {
            'name': 'robobean-0.2.0.apk',
            'browser_download_url': 'https://$host/robobean-0.2.0.apk',
          },
        ],
      }),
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
  }) {
    final servers = _FakeServers(down: down);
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
    expect(await gitee.latest(), (
      version: '0.2.0',
      notes: '更新内容',
      apkUrl: 'https://gitee.com/robobean-0.2.0.apk',
    ));
    expect(giteeServers.requested, ['gitee.com']);

    final (github, githubServers) = updater(china: false);
    await github.latest();
    expect(githubServers.requested, ['api.github.com']);
  });

  test('连不上时换另一个，安装包也从能连上的那个下载', () async {
    final directory = Directory.systemTemp.createTempSync('robobean');
    addTearDown(() => directory.deleteSync(recursive: true));
    final path = '${directory.path}/update/robobean.apk';

    final (gitee, _) = updater(china: true, down: {'gitee.com'});
    await gitee.download(path, (_, _) {});

    expect(File(path).readAsStringSync(), 'apk from api.github.com');
  });

  test('两边都连不上时报错', () {
    final (gitee, _) = updater(
      china: true,
      down: {'gitee.com', 'api.github.com'},
    );
    expect(gitee.latest(), throwsA(isA<DioException>()));
  });
}
