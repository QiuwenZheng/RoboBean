import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:path_provider/path_provider.dart';

/// 聊天图片存成 App 私有目录里的文件，数据库里只存文件名（设计文档第 10 节）。
class ImageStore {
  ImageStore(this.directory);

  final Directory directory;
  var _saved = 0;

  File file(String name) => File('${directory.path}/$name');

  /// 把选好的图片复制进来，返回文件名。
  Future<String> save(XFile image) async {
    final dot = image.name.lastIndexOf('.');
    final extension = dot < 0 ? '' : image.name.substring(dot);
    final name =
        '${DateTime.now().microsecondsSinceEpoch}_${_saved++}$extension';
    await image.saveTo(file(name).path);
    return name;
  }

  Future<Uint8List> read(String name) => file(name).readAsBytes();

  Future<void> delete(Iterable<String> names) async {
    for (final name in names) {
      final image = file(name);
      if (await image.exists()) await image.delete();
    }
  }
}

final imageStoreProvider = FutureProvider<ImageStore>((ref) async {
  final documents = await getApplicationDocumentsDirectory();
  return ImageStore(
    await Directory('${documents.path}/images').create(recursive: true),
  );
});
