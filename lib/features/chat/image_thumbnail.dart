import 'dart:io';

import 'package:flutter/material.dart';

/// 聊天里的图片，点开全屏看，可以双指缩放，点一下关掉。
class ImageThumbnail extends StatelessWidget {
  const ImageThumbnail(
    this.file, {
    super.key,
    this.width = 120,
    this.height = 120,
  });

  final File file;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () => showDialog<void>(
      context: context,
      builder: (context) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: GestureDetector(
          onTap: () => Navigator.pop(context),
          child: InteractiveViewer(child: Center(child: Image.file(file))),
        ),
      ),
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(8),
      // cacheWidth：按显示大小解码，几千像素的照片不用整张放进内存。
      child: Image.file(
        file,
        width: width,
        height: height,
        fit: BoxFit.cover,
        cacheWidth: (width * 3).toInt(),
      ),
    ),
  );
}
